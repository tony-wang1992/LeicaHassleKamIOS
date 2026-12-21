import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import Metal
import UIKit
import UniformTypeIdentifiers
import Vision

/// Metal-backed Core Image, Vision & CoreGraphics pipeline powering:
/// - Leica Color Science (Authentic / Vibrant / M9 CCD / BW-Nat / BW-HC / Bleach / Blue / Sepia)
/// - Native Rear Beauty/Filters (Cream / Fresh / Real-time Skin Smooth + Brighten + Warmth)
/// - Leica Portrait Master Lens & Post-Capture Refocus Bokeh (Vision person segmentation)
/// - Leica Instant M9 CCD post-capture enhancement
/// - 50M Super-Resolution Enhancement & LUNA UP Zoom SR
/// - LUNA.4I AI HDR, 60 FPS Optical Aperture Starburst, 19 Hassle Presets + Custom 3D `.cube` LUTs
/// - Multi-frame HQ Blending, Night ART Accumulation, Double Exposure, XPAN Panorama Stitching
/// - 6 Leica Watermark & Sticker Templates + 9 Hassle/Noel Holiday Frames
/// - Real EXIF JPEG Metadata Injection (`Make`, `Model`, `Software`, `FNumber`, `ExposureTime`, `ISO`, `FocalLengthIn35mmFilm`)
final class ImageProcessingPipeline {
    let device: MTLDevice?
    let ciContext: CIContext

    private var lutCache: [String: ParsedCubeLUT] = [:]
    private let cacheLock = NSLock()

    init() {
        let mtl = MTLCreateSystemDefaultDevice()
        self.device = mtl
        if let mtl = mtl {
            self.ciContext = CIContext(
                mtlDevice: mtl,
                options: [
                    .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedSRGB) as Any,
                    .cacheIntermediates: false
                ]
            )
        } else {
            self.ciContext = CIContext(options: [.useSoftwareRenderer: false])
        }
    }

    func preloadLUT(filename: String) throws -> ParsedCubeLUT {
        let url = CubeLUTParser.fileURL(for: filename)
        let parsed = try CubeLUTParser.parse(url: url)
        cacheLock.lock()
        lutCache[filename] = parsed
        cacheLock.unlock()
        return parsed
    }

    func evictLUT(filename: String) {
        cacheLock.lock()
        lutCache.removeValue(forKey: filename)
        cacheLock.unlock()
    }

    // MARK: - Cropping

    func crop(
        _ image: CIImage,
        bodyMode: CameraBodyMode,
        x2dAspect: X2DAspectRatio,
        leicaAspect: LeicaAspectRatio,
        isLandscape: Bool = false
    ) -> CIImage {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return image }

        let targetRatio: CGFloat
        switch bodyMode {
        case .xpan: targetRatio = 65.0 / 24.0
        case .x2d: targetRatio = x2dAspect.aspectRatio(isLandscape: isLandscape)
        case .leicaRearCard: targetRatio = isLandscape ? (16.0 / 10.0) : (10.0 / 16.0)
        case .leicaMain: targetRatio = leicaAspect.outputAspectRatio(isLandscape: isLandscape)
        }

        let currentRatio = extent.width / extent.height
        var cropRect = extent
        if currentRatio > targetRatio {
            let newWidth = extent.height * targetRatio
            cropRect = CGRect(
                x: extent.midX - newWidth / 2.0,
                y: extent.minY,
                width: newWidth,
                height: extent.height
            )
        } else {
            let newHeight = extent.width / targetRatio
            cropRect = CGRect(
                x: extent.minX,
                y: extent.midY - newHeight / 2.0,
                width: extent.width,
                height: newHeight
            )
        }

        let integral = cropRect.integral
        return image
            .cropped(to: integral)
            .transformed(by: CGAffineTransform(translationX: -integral.origin.x, y: -integral.origin.y))
    }

    // MARK: - Beauty Filter (Native Rear Magic-Wand Beauty Tab)

    func applyBeauty(_ beauty: BeautySettings, to input: CIImage, isPreview: Bool) -> CIImage {
        guard beauty.isActive else { return input }
        var output = input
        let extent = input.extent

        if beauty.smooth > 0.01 {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = output.clampedToExtent()
            let baseRadius: Double = isPreview ? 2.6 : 4.8
            blur.radius = Float(baseRadius * beauty.smooth)
            if let smoothed = blur.outputImage?.cropped(to: extent) {
                let blendAlpha = CGFloat(min(0.46, beauty.smooth * 0.44))
                let alpha = CIFilter.colorMatrix()
                alpha.inputImage = smoothed
                alpha.aVector = CIVector(x: 0, y: 0, z: 0, w: blendAlpha)
                let comp = CIFilter.sourceOverCompositing()
                comp.inputImage = alpha.outputImage ?? smoothed
                comp.backgroundImage = output
                output = comp.outputImage?.cropped(to: extent) ?? output
            }
        }

        if beauty.brighten > 0.01 {
            output = colorControls(
                output,
                contrast: Float(1.0 - beauty.brighten * 0.03),
                saturation: 1.0,
                brightness: Float(beauty.brighten * 0.075)
            )
        }

        if beauty.warmth > 0.01 {
            let targetTemp = CGFloat(6500.0 - beauty.warmth * 650.0)
            let targetTint = CGFloat(beauty.warmth * 8.0)
            output = tempTint(output, targetTemp: targetTemp, targetTint: targetTint)
        }

        return output.cropped(to: extent)
    }

    // MARK: - Portrait Master Lens & Bokeh Refocus (Vision Person Segmentation)

    func applyPortraitBokeh(
        to uiImage: UIImage,
        apertureFStop: Double,
        lens: LeicaPortraitLens
    ) -> UIImage {
        guard let cg = uiImage.cgImage else { return uiImage }
        let ciInput = CIImage(cgImage: cg)
        let outCI = applyPortraitBokehCI(to: ciInput, apertureFStop: apertureFStop, lens: lens, isPreview: false)
        return renderUIImage(from: outCI) ?? uiImage
    }

    func applyPortraitBokehCI(
        to input: CIImage,
        apertureFStop: Double,
        lens: LeicaPortraitLens,
        isPreview: Bool
    ) -> CIImage {
        let extent = input.extent
        let clampedF = max(1.4, min(16.0, apertureFStop))
        // Blur strength decreases smoothly from f/1.4 (max) to f/16 (sharp)
        let normStrength = max(0.0, (16.0 - clampedF) / (16.0 - 1.4))
        let blurBase: Double = isPreview ? 10.0 : 28.0
        let blurRadius = Float(blurBase * pow(normStrength, 1.85))

        var styled = input
        if blurRadius > 0.4 {
            let disc = CIFilter.discBlur()
            disc.inputImage = input.clampedToExtent()
            disc.radius = blurRadius
            let bgBlurred = disc.outputImage?.cropped(to: extent) ?? input

            if let maskCI = generatePersonMask(for: input, isPreview: isPreview) {
                let blend = CIFilter.blendWithMask()
                blend.inputImage = input
                blend.backgroundImage = bgBlurred
                blend.maskImage = maskCI
                styled = blend.outputImage?.cropped(to: extent) ?? bgBlurred
            } else {
                // Soft center-weighted radial optical falloff fallback when no person is detected
                let radial = CIFilter.radialGradient()
                radial.center = CGPoint(x: extent.midX, y: extent.midY)
                let minDim = min(extent.width, extent.height)
                radial.radius0 = Float(minDim * 0.24)
                radial.radius1 = Float(minDim * 0.62)
                radial.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
                radial.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 1)
                if let mask = radial.outputImage?.cropped(to: extent) {
                    let blend = CIFilter.blendWithMask()
                    blend.inputImage = input
                    blend.backgroundImage = bgBlurred
                    blend.maskImage = mask
                    styled = blend.outputImage?.cropped(to: extent) ?? input
                }
            }
        }

        // Apply subtle Master Lens optical signature
        switch lens {
        case .none:
            break
        case .mm35BW:
            let noir = CIFilter.photoEffectMono()
            noir.inputImage = styled
            styled = colorControls(noir.outputImage ?? styled, contrast: 1.24, saturation: 0.0, brightness: -0.01)
            let vig = CIFilter.vignette()
            vig.inputImage = styled
            vig.intensity = 0.50
            vig.radius = 1.5
            styled = vig.outputImage?.cropped(to: extent) ?? styled
        case .mm50Swirl:
            styled = colorControls(styled, contrast: 1.09, saturation: 1.04, brightness: 0.01)
            let vig = CIFilter.vignette()
            vig.inputImage = styled
            vig.intensity = 0.55
            vig.radius = 1.35
            styled = vig.outputImage?.cropped(to: extent) ?? styled
        case .mm75Portrait:
            styled = tempTint(styled, targetTemp: 6250, targetTint: 5)
            styled = colorControls(styled, contrast: 1.06, saturation: 0.96, brightness: 0.02)
        case .mm90Soft:
            let bloom = CIFilter.bloom()
            bloom.inputImage = styled
            bloom.intensity = 0.22
            bloom.radius = isPreview ? 6.0 : 12.0
            styled = tempTint(bloom.outputImage?.cropped(to: extent) ?? styled, targetTemp: 6050, targetTint: 4)
        }

        return styled.cropped(to: extent)
    }

    private func generatePersonMask(for image: CIImage, isPreview: Bool) -> CIImage? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = isPreview ? .fast : .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first else { return nil }
            let rawMask = CIImage(cvPixelBuffer: observation.pixelBuffer)
            let sx = image.extent.width / max(rawMask.extent.width, 1)
            let sy = image.extent.height / max(rawMask.extent.height, 1)
            let scaled = rawMask
                .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                .cropped(to: image.extent)
            // Feather mask edge slightly for natural hair/shoulder transition
            let feather = CIFilter.gaussianBlur()
            feather.inputImage = scaled.clampedToExtent()
            feather.radius = isPreview ? 2.5 : 5.0
            return feather.outputImage?.cropped(to: image.extent) ?? scaled
        } catch {
            return nil
        }
    }

    // MARK: - Leica Instant M9 CCD Enhancement

    func applyLeicaM9InstantEnhance(to uiImage: UIImage) -> UIImage {
        guard let cg = uiImage.cgImage else { return uiImage }
        let input = CIImage(cgImage: cg)
        let enhanced = applyLeicaM9InstantEnhanceCI(to: input)
        return renderUIImage(from: enhanced) ?? uiImage
    }

    func applyLeicaM9InstantEnhanceCI(to input: CIImage) -> CIImage {
        let extent = input.extent
        var o = applyLeicaM9(input)

        // Authentic CCD-style highlight roll-off and rich shadow depth
        let hs = CIFilter.highlightShadowAdjust()
        hs.inputImage = o
        hs.highlightAmount = 0.80
        hs.shadowAmount = 0.14
        o = hs.outputImage ?? o

        // Micro-contrast sharpening
        let sharpen = CIFilter.unsharpMask()
        sharpen.inputImage = o
        sharpen.radius = 1.6
        sharpen.intensity = 0.48
        o = sharpen.outputImage ?? o

        // Very subtle organic film/CCD grain
        let noise = CIFilter.randomGenerator()
        if let grainRaw = noise.outputImage?.cropped(to: extent) {
            let monoGrain = CIFilter.colorMatrix()
            monoGrain.inputImage = grainRaw
            let g: CGFloat = 0.032
            monoGrain.rVector = CIVector(x: g, y: 0, z: 0, w: 0)
            monoGrain.gVector = CIVector(x: 0, y: g, z: 0, w: 0)
            monoGrain.bVector = CIVector(x: 0, y: 0, z: g, w: 0)
            monoGrain.aVector = CIVector(x: 0, y: 0, z: 0, w: 0.25)
            monoGrain.biasVector = CIVector(x: 0.5 - g * 0.5, y: 0.5 - g * 0.5, z: 0.5 - g * 0.5, w: 0)
            if let grain = monoGrain.outputImage?.cropped(to: extent) {
                let soft = CIFilter.softLightBlendMode()
                soft.inputImage = grain
                soft.backgroundImage = o
                o = soft.outputImage?.cropped(to: extent) ?? o
            }
        }
        return o.cropped(to: extent)
    }

    // MARK: - LUNA.4I AI HDR

    func applyLunaAIHDR(to input: CIImage, enabled: Bool, isPreview: Bool) -> CIImage {
        guard enabled else { return input }

        let hs = CIFilter.highlightShadowAdjust()
        hs.inputImage = input
        hs.highlightAmount = 0.78
        hs.shadowAmount = 0.24
        hs.radius = isPreview ? 1.5 : 3.0

        var output = hs.outputImage ?? input

        let curve = CIFilter.toneCurve()
        curve.inputImage = output
        curve.point0 = CGPoint(x: 0.0, y: 0.0)
        curve.point1 = CGPoint(x: 0.22, y: 0.25)
        curve.point2 = CGPoint(x: 0.50, y: 0.51)
        curve.point3 = CGPoint(x: 0.78, y: 0.78)
        curve.point4 = CGPoint(x: 1.0, y: 0.99)
        output = curve.outputImage ?? output

        if !isPreview {
            let nr = CIFilter.noiseReduction()
            nr.inputImage = output
            nr.noiseLevel = 0.015
            nr.sharpness = 0.45
            output = nr.outputImage ?? output
        }

        return output.cropped(to: input.extent)
    }

    // MARK: - Optical Aperture Starburst (f/1.48–f/4.0, 6–12 rays)

    func applyApertureStarburst(to input: CIImage, stop: ApertureStop, isPreview: Bool) -> CIImage {
        guard stop != .off, stop.rays > 0 else { return input }
        let extent = input.extent
        guard extent.width > 16, extent.height > 16 else { return input }

        let passScale: CGFloat = isPreview ? 0.35 : 0.55
        let small = input.transformed(by: CGAffineTransform(scaleX: passScale, y: passScale))

        let threshold = CIFilter.colorMatrix()
        threshold.inputImage = small
        let gain: CGFloat = 3.2
        let bias: CGFloat = -2.45
        threshold.rVector = CIVector(x: gain, y: 0, z: 0, w: 0)
        threshold.gVector = CIVector(x: 0, y: gain, z: 0, w: 0)
        threshold.bVector = CIVector(x: 0, y: 0, z: gain, w: 0)
        threshold.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        threshold.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)

        let clamp = CIFilter.colorClamp()
        clamp.inputImage = threshold.outputImage ?? small
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        guard let highlights = clamp.outputImage?.cropped(to: small.extent) else { return input }

        let axisCount = max(3, stop.rays / 2)
        let rayRadius = Float((isPreview ? 18.0 : 42.0) * (0.75 + 0.35 * stop.starburstIntensity))

        var starAccum: CIImage?
        for i in 0..<axisCount {
            let angle = Float(i) * Float.pi / Float(axisCount)
            let blur = CIFilter.motionBlur()
            blur.inputImage = highlights
            blur.radius = rayRadius
            blur.angle = angle
            if let blurred = blur.outputImage?.cropped(to: small.extent) {
                if let existing = starAccum {
                    let add = CIFilter.additionCompositing()
                    add.inputImage = blurred
                    add.backgroundImage = existing
                    starAccum = add.outputImage?.cropped(to: small.extent)
                } else {
                    starAccum = blurred
                }
            }
        }

        if stop == .f148 || stop == .f20 {
            let bloom = CIFilter.bloom()
            bloom.inputImage = highlights
            bloom.intensity = stop == .f148 ? 0.55 : 0.35
            bloom.radius = isPreview ? 8.0 : 18.0
            if let bloomed = bloom.outputImage?.cropped(to: small.extent) {
                let add = CIFilter.additionCompositing()
                add.inputImage = bloomed
                add.backgroundImage = starAccum ?? highlights
                starAccum = add.outputImage?.cropped(to: small.extent)
            }
        }

        guard let starSmall = starAccum else { return input }

        let atten = CIFilter.colorMatrix()
        atten.inputImage = starSmall
        let mult = CGFloat(stop.starburstIntensity * (0.72 / Double(axisCount) * 2.2))
        atten.rVector = CIVector(x: mult, y: 0, z: 0, w: 0)
        atten.gVector = CIVector(x: 0, y: mult * 0.96, z: 0, w: 0)
        atten.bVector = CIVector(x: 0, y: 0, z: mult * 0.88, w: 0)
        atten.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)

        guard let weighted = atten.outputImage else { return input }
        let upscaled = weighted
            .transformed(by: CGAffineTransform(scaleX: 1.0 / passScale, y: 1.0 / passScale))
            .cropped(to: extent)

        let screen = CIFilter.screenBlendMode()
        screen.inputImage = upscaled
        screen.backgroundImage = input
        return screen.outputImage?.cropped(to: extent) ?? input
    }

    // MARK: - Film & Color Presets (Leica + Rear Native + HassleKam + 3D LUT)

    func applyPreset(_ preset: FilmPreset, intensity: Double, to input: CIImage) -> CIImage {
        let clamped = max(0.0, min(1.0, intensity))
        guard clamped > 0.001, preset != .original else { return input }

        let styled: CIImage
        switch preset {
        // Leica & Native Rear
        case .leicaAuthentic: styled = applyLeicaAuthentic(input)
        case .leicaVibrant: styled = applyLeicaVibrant(input)
        case .leicaM9: styled = applyLeicaM9(input)
        case .leicaBWNat: styled = applyLeicaBWNat(input)
        case .leicaBWHC: styled = applyLeicaBWHC(input)
        case .leicaBleach: styled = applyLeicaBleach(input)
        case .leicaBlue: styled = applyLeicaBlue(input)
        case .leicaSepia: styled = applyLeicaSepia(input)
        case .rearCream: styled = applyRearCream(input)
        case .rearFresh: styled = applyRearFresh(input)
        case .original: styled = input

        // HassleKam
        case .hassleCinema: styled = applyHassleCinema(input)
        case .vibrant: styled = applyVibrant(input)
        case .realColor: styled = applyRealColor(input)
        case .natural: styled = applyNatural(input)
        case .portrait: styled = applyPortrait(input)
        case .landscape: styled = applyLandscape(input)
        case .xpanChrome: styled = applyXPANChrome(input)
        case .goldenHour: styled = applyGoldenHour(input)
        case .mono: styled = applyMono(input)
        case .fujiFilm: styled = applyFujiFilm(input)
        case .vivoZeiss: styled = applyVivoZeiss(input)
        case .vivoFilm: styled = applyVivoFilm(input)
        case .portra400: styled = applyPortra400(input)
        case .ektar100: styled = applyEktar100(input)
        case .velvia50: styled = applyVelvia50(input)
        case .triX400: styled = applyTriX400(input)
        case .cinestill800T: styled = applyCinestill800T(input)
        case .customLUT(_, let filename): styled = applyCustomLUT(filename: filename, to: input)
        }

        if clamped >= 0.999 {
            return styled.cropped(to: input.extent)
        }

        let alpha = CIFilter.colorMatrix()
        alpha.inputImage = styled
        alpha.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(clamped))

        let composite = CIFilter.sourceOverCompositing()
        composite.inputImage = alpha.outputImage ?? styled
        composite.backgroundImage = input
        return composite.outputImage?.cropped(to: input.extent) ?? styled
    }

    // MARK: - 50M / LUNA UP Super-Resolution

    func apply50MResolution(_ input: CIImage) -> CIImage {
        let extent = input.extent
        let ramGB = Double(ProcessInfo.processInfo.physicalMemory) / (1024 * 1024 * 1024)
        let targetLong: CGFloat = ramGB >= 5.5 ? 8192 : 6144
        let currentLong = max(extent.width, extent.height, 1)
        let scale = min(max(1.25, targetLong / currentLong), 2.1)

        let lanczos = CIFilter.lanczosScaleTransform()
        lanczos.inputImage = input
        lanczos.scale = Float(scale)
        lanczos.aspectRatio = 1.0
        guard var out = lanczos.outputImage else { return input }

        let sharp = CIFilter.unsharpMask()
        sharp.inputImage = out
        sharp.radius = 1.25
        sharp.intensity = 0.36
        out = sharp.outputImage ?? out
        return out.cropped(to: out.extent)
    }

    func applySuperResolution(_ input: CIImage, bodyMode: CameraBodyMode, x2dAspect: X2DAspectRatio) -> CIImage {
        let extent = input.extent
        let ramGB = Double(ProcessInfo.processInfo.physicalMemory) / (1024 * 1024 * 1024)
        let maxLongEdge: CGFloat
        if bodyMode == .x2d && x2dAspect == .ratio4x3 {
            maxLongEdge = ramGB >= 5.5 ? 7680 : 6000
        } else {
            maxLongEdge = ramGB >= 5.5 ? 7200 : 5400
        }
        let currentLong = max(extent.width, extent.height, 1)
        let scale = min(max(1.5, maxLongEdge / currentLong), 2.2)

        let lanczos = CIFilter.lanczosScaleTransform()
        lanczos.inputImage = input
        lanczos.scale = Float(scale)
        lanczos.aspectRatio = 1.0

        guard var out = lanczos.outputImage else { return input }

        let nr = CIFilter.noiseReduction()
        nr.inputImage = out
        nr.noiseLevel = 0.014
        nr.sharpness = 0.52
        out = nr.outputImage ?? out

        let sharpen = CIFilter.unsharpMask()
        sharpen.inputImage = out
        sharpen.radius = 1.35
        sharpen.intensity = 0.42
        return (sharpen.outputImage ?? out).cropped(to: out.extent)
    }

    // MARK: - Multi-Frame HQ, Night ART, Double Exposure, XPAN Panorama

    func blendMultiFrameHQ(_ frames: [CIImage]) -> CIImage? {
        guard let first = frames.first else { return nil }
        guard frames.count > 1 else { return first }

        var accum = first
        for (idx, frame) in frames.dropFirst().enumerated() {
            let weight = CGFloat(1.0 / Double(idx + 2))
            let align = frame.transformed(by: CGAffineTransform(
                translationX: first.extent.minX - frame.extent.minX,
                y: first.extent.minY - frame.extent.minY
            )).cropped(to: first.extent)

            let alpha = CIFilter.colorMatrix()
            alpha.inputImage = align
            alpha.aVector = CIVector(x: 0, y: 0, z: 0, w: weight)

            let comp = CIFilter.sourceOverCompositing()
            comp.inputImage = alpha.outputImage ?? align
            comp.backgroundImage = accum
            accum = comp.outputImage?.cropped(to: first.extent) ?? accum
        }

        let sharpen = CIFilter.sharpenLuminance()
        sharpen.inputImage = accum
        sharpen.sharpness = 0.35
        return sharpen.outputImage?.cropped(to: first.extent) ?? accum
    }

    func accumulateNightArt(base: CIImage?, newFrame: CIImage, frameIndex: Int, lightTrailMode: Bool) -> CIImage {
        guard let base else { return newFrame }
        let target = base.extent
        let aligned = newFrame
            .transformed(by: CGAffineTransform(translationX: target.minX - newFrame.extent.minX, y: target.minY - newFrame.extent.minY))
            .cropped(to: target)

        if lightTrailMode {
            let lighten = CIFilter.lightenBlendMode()
            lighten.inputImage = aligned
            lighten.backgroundImage = base
            return lighten.outputImage?.cropped(to: target) ?? base
        } else {
            let weight = CGFloat(1.0 / Double(max(2, frameIndex + 1)))
            let alpha = CIFilter.colorMatrix()
            alpha.inputImage = aligned
            alpha.aVector = CIVector(x: 0, y: 0, z: 0, w: weight)
            let comp = CIFilter.sourceOverCompositing()
            comp.inputImage = alpha.outputImage ?? aligned
            comp.backgroundImage = base
            return comp.outputImage?.cropped(to: target) ?? base
        }
    }

    func blendDoubleExposure(base: CIImage, overlay: CIImage, blend: DoubleExposureBlend) -> CIImage {
        let targetExtent = base.extent
        let scaleX = targetExtent.width / max(overlay.extent.width, 1)
        let scaleY = targetExtent.height / max(overlay.extent.height, 1)
        let aligned = overlay
            .transformed(by: CGAffineTransform(translationX: -overlay.extent.minX, y: -overlay.extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .transformed(by: CGAffineTransform(translationX: targetExtent.minX, y: targetExtent.minY))

        let blended: CIImage
        switch blend {
        case .screen:
            let f = CIFilter.screenBlendMode()
            f.inputImage = aligned
            f.backgroundImage = base
            blended = f.outputImage?.cropped(to: targetExtent) ?? base
        case .softLight:
            let f = CIFilter.softLightBlendMode()
            f.inputImage = aligned
            f.backgroundImage = base
            blended = f.outputImage?.cropped(to: targetExtent) ?? base
        case .multiply:
            let f = CIFilter.multiplyBlendMode()
            f.inputImage = aligned
            f.backgroundImage = base
            blended = f.outputImage?.cropped(to: targetExtent) ?? base
        }

        let tone = CIFilter.colorControls()
        tone.inputImage = blended
        tone.contrast = blend == .multiply ? 1.15 : 1.07
        tone.brightness = blend == .screen ? -0.03 : 0.02
        return tone.outputImage?.cropped(to: targetExtent) ?? blended
    }

    func stitchXPANPanorama(frames: [CIImage]) -> UIImage? {
        guard !frames.isEmpty else { return nil }
        let uiFrames = frames.compactMap { renderUIImage(from: $0) }
        guard !uiFrames.isEmpty else { return nil }
        if uiFrames.count == 1 { return uiFrames[0] }

        let targetHeight = min(1400, uiFrames[0].size.height)
        let sliceFrac: CGFloat = max(0.28, min(0.65, 2.2 / CGFloat(uiFrames.count)))
        let overlapFrac: CGFloat = 0.08

        var scaledFrames: [UIImage] = []
        for img in uiFrames {
            let s = targetHeight / max(img.size.height, 1)
            let sz = CGSize(width: round(img.size.width * s), height: targetHeight)
            let r = UIGraphicsImageRenderer(size: sz)
            scaledFrames.append(r.image { _ in img.draw(in: CGRect(origin: .zero, size: sz)) })
        }

        let firstW = scaledFrames[0].size.width
        let stepW = round(firstW * sliceFrac)
        let totalW = round(firstW * 0.5 + stepW * CGFloat(scaledFrames.count - 1) + firstW * 0.5)
        let canvasSize = CGSize(width: min(totalW, 8200), height: targetHeight)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: canvasSize, format: format).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvasSize))
            var cursorX: CGFloat = 0
            for (idx, frame) in scaledFrames.enumerated() {
                if idx == 0 {
                    frame.draw(at: CGPoint(x: 0, y: 0))
                    cursorX = firstW * (0.5 + sliceFrac * 0.5)
                } else {
                    let srcW = frame.size.width
                    let isLast = (idx == scaledFrames.count - 1)
                    let cropW = isLast ? srcW * 0.55 : stepW + srcW * overlapFrac
                    let cropX = max(0, (srcW - cropW) / 2.0)
                    let drawX = max(0, cursorX - srcW * overlapFrac * 0.5)
                    if let cg = frame.cgImage?.cropping(to: CGRect(x: cropX, y: 0, width: cropW, height: targetHeight)) {
                        UIImage(cgImage: cg).draw(in: CGRect(x: drawX, y: 0, width: cropW, height: targetHeight), blendMode: .normal, alpha: 0.96)
                    }
                    cursorX += stepW
                }
            }
        }
    }

    // MARK: - Rendering & Real EXIF JPEG Writer

    func renderUIImage(from ciImage: CIImage) -> UIImage? {
        autoreleasepool {
            guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
                return nil
            }
            return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
        }
    }

    /// Writes JPEG bytes with real `Make`, `Model`, `Software`, `FocalLengthIn35mmFilm`,
    /// `FNumber`, `ExposureTime`, `ISOSpeedRatings`, and `DateTimeOriginal` EXIF metadata.
    func jpegDataWithEXIF(image: UIImage, meta: CapturedPhotoMeta, compressionQuality: CGFloat = 0.95) -> Data? {
        guard let cgImage = image.cgImage else {
            return image.jpegData(compressionQuality: compressionQuality)
        }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return image.jpegData(compressionQuality: compressionQuality)
        }

        let df = DateFormatter()
        df.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let dateStr = df.string(from: meta.timestamp)

        let modelName = meta.brandSystem == .leica
            ? meta.deviceIdentityName
            : "Hassle Kam \(meta.bodyMode.rawValue)"
        let makeName = meta.brandSystem == .leica ? meta.deviceMake : "Hasselblad"

        let tiff: [String: Any] = [
            kCGImagePropertyTIFFMake as String: makeName,
            kCGImagePropertyTIFFModel as String: modelName,
            kCGImagePropertyTIFFSoftware as String: "\(AppEdition.current.appDisplayName) v\(AppEdition.current.versionTag)",
            kCGImagePropertyTIFFDateTime as String: dateStr
        ]

        let exif: [String: Any] = [
            kCGImagePropertyExifDateTimeOriginal as String: dateStr,
            kCGImagePropertyExifDateTimeDigitized as String: dateStr,
            kCGImagePropertyExifFNumber as String: meta.aperture,
            kCGImagePropertyExifExposureTime as String: max(0.0001, meta.shutterSeconds),
            kCGImagePropertyExifISOSpeedRatings as String: [meta.iso],
            kCGImagePropertyExifFocalLenIn35mmFilm as String: meta.focalLengthMM,
            kCGImagePropertyExifLensModel as String: meta.brandSystem == .leica
                ? "Leica Summilux-M \(meta.focalLengthMM)mm f/\(String(format: "%.1f", meta.aperture))"
                : "Hasselblad XCD \(meta.focalLengthMM)mm f/\(String(format: "%.1f", meta.aperture))"
        ]

        let properties: [String: Any] = [
            kCGImageDestinationLossyCompressionQuality as String: compressionQuality,
            kCGImagePropertyTIFFDictionary as String: tiff,
            kCGImagePropertyExifDictionary as String: exif
        ]

        CGImageDestinationAddImage(dest, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            return image.jpegData(compressionQuality: compressionQuality)
        }
        return mutableData as Data
    }

    // MARK: - Watermarks & Frames (6 Leica + 9 Hassle/Noel)

    func applyWatermark(to image: UIImage, style: WatermarkStyle, meta: CapturedPhotoMeta) -> UIImage {
        switch style {
        case .none:
            return image
        case .leicaClassicWhite:
            return drawLeicaClassicFrame(image: image, meta: meta, isDark: false)
        case .leicaClassicBlack:
            return drawLeicaClassicFrame(image: image, meta: meta, isDark: true)
        case .leicaFilmFrame:
            return drawLeicaFilmFrame(image: image, meta: meta)
        case .leicaInstantM9:
            return drawLeicaInstantM9Frame(image: image, meta: meta)
        case .leicaLeitzBadge:
            return drawLeicaLeitzBadgeFrame(image: image, meta: meta)
        case .leicaStickerFrame:
            return drawLeicaStickerFrame(image: image, meta: meta, template: meta.stickerTemplate)
        case .hasslebladClassic:
            return drawClassicFrame(image: image, meta: meta, isDark: false, showBadge: "HASSELBLAD")
        case .xpanCinema:
            return drawXPANCinemaFrame(image: image, meta: meta)
        case .exifBar:
            return drawExifBarFrame(image: image, meta: meta)
        case .lunaBadge:
            return drawLunaBadgeFrame(image: image, meta: meta)
        case .noelBokeh:
            return drawNoelFrame(image: image, meta: meta, theme: .bokeh)
        case .noelSnow:
            return drawNoelFrame(image: image, meta: meta, theme: .snow)
        case .noelPine:
            return drawNoelFrame(image: image, meta: meta, theme: .pine)
        case .noelNordicRed:
            return drawNoelFrame(image: image, meta: meta, theme: .nordicRed)
        case .noelStarlight:
            return drawNoelFrame(image: image, meta: meta, theme: .starlight)
        }
    }

    private func drawLeicaRedDot(cg: CGContext, center: CGPoint, radius: CGFloat, label: String = "Leica") {
        let red = UIColor(red: 0.886, green: 0.024, blue: 0.075, alpha: 1.0)
        red.setFill()
        cg.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))

        let font = UIFont(name: "Georgia-BoldItalic", size: radius * 0.56)
            ?? UIFont.italicSystemFont(ofSize: radius * 0.54)
        let attr = NSAttributedString(
            string: label,
            attributes: [.font: font, .foregroundColor: UIColor.white]
        )
        let sz = attr.size()
        attr.draw(at: CGPoint(x: center.x - sz.width / 2.0, y: center.y - sz.height / 2.0))
    }

    private func frameScaleRef(width w: CGFloat, height h: CGFloat) -> CGFloat {
        w > h ? min(w, h * 1.32) : w
    }

    private func drawLeicaClassicFrame(image: UIImage, meta: CapturedPhotoMeta, isDark: Bool) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let ref = frameScaleRef(width: w, height: h)
        let barH = round(max(ref * 0.115, 92))
        let canvas = CGSize(width: w, height: h + barH)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            let cg = ctx.cgContext
            (isDark ? UIColor(red: 0.05, green: 0.05, blue: 0.055, alpha: 1) : UIColor.white).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))

            let pad = round(ref * 0.04)
            let primary = isDark ? UIColor(white: 0.95, alpha: 1) : UIColor(white: 0.09, alpha: 1)
            let secondary = isDark ? UIColor(white: 0.58, alpha: 1) : UIColor(white: 0.45, alpha: 1)
            let titleFont = UIFont.systemFont(ofSize: max(18, ref * 0.025), weight: .bold)
            let subFont = UIFont.systemFont(ofSize: max(12, ref * 0.015), weight: .regular)
            let exifFont = UIFont.monospacedDigitSystemFont(ofSize: max(15, ref * 0.020), weight: .semibold)

            let titleAttr = NSAttributedString(string: meta.deviceIdentityName, attributes: [.font: titleFont, .foregroundColor: primary])
            let subAttr = NSAttributedString(string: "\(meta.leicaColorLookLabel)  ·  \(meta.resolutionModeLabel)", attributes: [.font: subFont, .foregroundColor: secondary])
            titleAttr.draw(at: CGPoint(x: pad, y: h + barH * 0.24))
            subAttr.draw(at: CGPoint(x: pad, y: h + barH * 0.58))

            let df = DateFormatter()
            df.dateFormat = "yyyy.MM.dd  HH:mm"
            let exifAttr = NSAttributedString(string: meta.exifLine, attributes: [.font: exifFont, .foregroundColor: primary])
            let dateAttr = NSAttributedString(string: "\(df.string(from: meta.timestamp))  ·  \(meta.presetName)", attributes: [.font: subFont, .foregroundColor: secondary])

            let rightX = w - pad - max(exifAttr.size().width, dateAttr.size().width)
            exifAttr.draw(at: CGPoint(x: rightX, y: h + barH * 0.25))
            dateAttr.draw(at: CGPoint(x: rightX, y: h + barH * 0.58))

            let leftMaxRight = pad + max(titleAttr.size().width, subAttr.size().width)
            let dotR = min(barH * 0.29, max(20, ref * 0.028))
            let preferredDivX = rightX - pad * 0.55
            let divX = max(leftMaxRight + pad * 0.4, preferredDivX)
            if divX < rightX - 6 {
                (isDark ? UIColor(white: 0.28, alpha: 1) : UIColor(white: 0.80, alpha: 1)).setFill()
                cg.fill(CGRect(x: divX, y: h + barH * 0.26, width: max(1.8, ref * 0.002), height: barH * 0.48))
            }

            let dotCenterX = divX - pad * 0.55 - dotR
            if dotCenterX - dotR > leftMaxRight + 8 {
                drawLeicaRedDot(cg: cg, center: CGPoint(x: dotCenterX, y: h + barH * 0.5), radius: dotR)
            }
        }
    }

    private func drawLeicaFilmFrame(image: UIImage, meta: CapturedPhotoMeta) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let ref = frameScaleRef(width: w, height: h)
        let side = round(ref * 0.045)
        let top = round(ref * 0.045)
        let bot = round(max(ref * 0.145, h * 0.115))
        let canvas = CGSize(width: w + side * 2, height: h + top + bot)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.975, green: 0.972, blue: 0.962, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            image.draw(in: CGRect(x: side, y: top, width: w, height: h))

            let dotR = min(bot * 0.21, max(18, ref * 0.024))
            let dotCenter = CGPoint(x: canvas.width / 2.0, y: top + h + bot * 0.34)
            drawLeicaRedDot(cg: cg, center: dotCenter, radius: dotR)

            let titleFont = UIFont.systemFont(ofSize: max(16, ref * 0.021), weight: .semibold)
            let exifFont = UIFont.monospacedDigitSystemFont(ofSize: max(12, ref * 0.0145), weight: .regular)
            let title = NSAttributedString(string: meta.deviceIdentityName, attributes: [.font: titleFont, .foregroundColor: UIColor(white: 0.11, alpha: 1)])
            let exif = NSAttributedString(string: "\(meta.exifLine)  ·  \(meta.presetName)", attributes: [.font: exifFont, .foregroundColor: UIColor(white: 0.42, alpha: 1)])

            title.draw(at: CGPoint(x: (canvas.width - title.size().width) / 2.0, y: dotCenter.y + dotR + bot * 0.08))
            exif.draw(at: CGPoint(x: (canvas.width - exif.size().width) / 2.0, y: dotCenter.y + dotR + bot * 0.08 + title.size().height + 6))
        }
    }

    private func drawLeicaInstantM9Frame(image: UIImage, meta: CapturedPhotoMeta) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let ref = frameScaleRef(width: w, height: h)
        let side = round(ref * 0.055)
        let top = round(ref * 0.055)
        let bot = round(max(ref * 0.175, h * 0.135))
        let canvas = CGSize(width: w + side * 2, height: h + top + bot)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            let cg = ctx.cgContext
            // Warm gallery matte paper
            UIColor(red: 0.96, green: 0.945, blue: 0.915, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            image.draw(in: CGRect(x: side, y: top, width: w, height: h))

            // Subtle inner film edge hairline
            UIColor(white: 0.16, alpha: 0.25).setStroke()
            cg.setLineWidth(max(1.2, ref * 0.0015))
            cg.stroke(CGRect(x: side, y: top, width: w, height: h))

            let barTop = top + h
            let dotR = min(bot * 0.20, max(20, ref * 0.025))
            drawLeicaRedDot(cg: cg, center: CGPoint(x: side + dotR, y: barTop + bot * 0.50), radius: dotR)

            let titleFont = UIFont(name: "Georgia-Bold", size: max(20, ref * 0.028)) ?? UIFont.boldSystemFont(ofSize: max(20, ref * 0.028))
            let subFont = UIFont.monospacedDigitSystemFont(ofSize: max(13, ref * 0.0155), weight: .medium)
            let df = DateFormatter()
            df.dateFormat = "yy / MM / dd"

            let heading = NSAttributedString(string: "LEICA M9  ·  INSTANT CCD", attributes: [.font: titleFont, .foregroundColor: UIColor(white: 0.12, alpha: 1)])
            let sub = NSAttributedString(string: "\(meta.deviceIdentityName)  ·  \(meta.exifLine)", attributes: [.font: subFont, .foregroundColor: UIColor(white: 0.40, alpha: 1)])
            let stamp = NSAttributedString(string: df.string(from: meta.timestamp), attributes: [.font: subFont, .foregroundColor: UIColor(red: 0.85, green: 0.26, blue: 0.10, alpha: 0.92)])

            let textX = side + dotR * 2 + ref * 0.026
            heading.draw(at: CGPoint(x: textX, y: barTop + bot * 0.28))
            sub.draw(at: CGPoint(x: textX, y: barTop + bot * 0.58))
            stamp.draw(at: CGPoint(x: canvas.width - side - stamp.size().width, y: barTop + bot * 0.34))
        }
    }

    private func drawLeicaLeitzBadgeFrame(image: UIImage, meta: CapturedPhotoMeta) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let ref = frameScaleRef(width: w, height: h)
        let side = round(ref * 0.042)
        let bot = round(max(ref * 0.145, h * 0.115))
        let canvas = CGSize(width: w + side * 2, height: h + side + bot)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.055, green: 0.055, blue: 0.06, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            image.draw(in: CGRect(x: side, y: side, width: w, height: h))

            let gold = UIColor(red: 0.92, green: 0.78, blue: 0.50, alpha: 1)
            gold.withAlphaComponent(0.45).setStroke()
            cg.setLineWidth(max(1.5, ref * 0.002))
            cg.stroke(CGRect(x: side * 0.5, y: side * 0.5, width: canvas.width - side, height: canvas.height - side))

            let barTop = side + h
            let titleFont = UIFont.systemFont(ofSize: max(18, ref * 0.025), weight: .bold)
            let subFont = UIFont.monospacedDigitSystemFont(ofSize: max(12, ref * 0.0145), weight: .regular)
            let mark = NSAttributedString(string: "LEITZ  WETZLAR  ·  \(meta.deviceIdentityName.uppercased())", attributes: [.font: titleFont, .foregroundColor: gold])
            let sub = NSAttributedString(string: "\(meta.exifLine)  ·  \(meta.presetName)", attributes: [.font: subFont, .foregroundColor: UIColor(white: 0.75, alpha: 1)])
            mark.draw(at: CGPoint(x: (canvas.width - mark.size().width) / 2.0, y: barTop + bot * 0.28))
            sub.draw(at: CGPoint(x: (canvas.width - sub.size().width) / 2.0, y: barTop + bot * 0.58))
        }
    }

    private func drawLeicaStickerFrame(image: UIImage, meta: CapturedPhotoMeta, template: LeicaStickerTemplate) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let ref = frameScaleRef(width: w, height: h)
        let side = round(ref * 0.06)
        let top = round(ref * 0.08)
        let bot = round(max(ref * 0.19, h * 0.15))
        let canvas = CGSize(width: w + side * 2, height: h + top + bot)

        let bg: UIColor
        let primary: UIColor
        let accent: UIColor
        let header: String
        switch template {
        case .leicaStrip:
            bg = UIColor(red: 0.07, green: 0.07, blue: 0.075, alpha: 1)
            primary = .white
            accent = UIColor(red: 0.886, green: 0.024, blue: 0.075, alpha: 1)
            header = "LEICA BOOTH  ·  FILM STRIP"
        case .leitzEditorial:
            bg = UIColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1)
            primary = UIColor(white: 0.10, alpha: 1)
            accent = UIColor(red: 0.886, green: 0.024, blue: 0.075, alpha: 1)
            header = "LEITZ EDITORIAL  ·  ISSUE 01"
        case .duoPolaroid:
            bg = UIColor.white
            primary = UIColor(white: 0.14, alpha: 1)
            accent = UIColor(red: 0.90, green: 0.30, blue: 0.14, alpha: 1)
            header = "REAR STUDIO  ·  INSTANT"
        case .redDotJournal:
            bg = UIColor(red: 0.42, green: 0.06, blue: 0.08, alpha: 1)
            primary = UIColor(red: 0.99, green: 0.95, blue: 0.88, alpha: 1)
            accent = UIColor(red: 0.96, green: 0.81, blue: 0.55, alpha: 1)
            header = "RED DOT JOURNAL  ·  大头贴"
        }

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            let cg = ctx.cgContext
            bg.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))

            if template == .leicaStrip {
                // Film sprockets along top/bottom
                UIColor(white: 0.22, alpha: 1).setFill()
                let tw = max(12, ref * 0.022)
                let th = max(8, top * 0.34)
                var sx = side
                while sx + tw < canvas.width - side {
                    UIBezierPath(roundedRect: CGRect(x: sx, y: top * 0.30, width: tw, height: th), cornerRadius: 3).fill()
                    UIBezierPath(roundedRect: CGRect(x: sx, y: canvas.height - th - bot * 0.12, width: tw, height: th), cornerRadius: 3).fill()
                    sx += tw * 2.1
                }
            }

            image.draw(in: CGRect(x: side, y: top, width: w, height: h))
            accent.withAlphaComponent(0.6).setStroke()
            cg.setLineWidth(max(2.0, ref * 0.0028))
            cg.stroke(CGRect(x: side, y: top, width: w, height: h))

            let barTop = top + h
            let headerFont = UIFont.systemFont(ofSize: max(18, ref * 0.025), weight: .bold)
            let subFont = UIFont.monospacedDigitSystemFont(ofSize: max(13, ref * 0.015), weight: .medium)
            let df = DateFormatter()
            df.dateFormat = "yyyy.MM.dd HH:mm"

            let hAttr = NSAttributedString(string: header, attributes: [.font: headerFont, .foregroundColor: primary])
            let sAttr = NSAttributedString(string: "\(meta.deviceIdentityName)  ·  \(df.string(from: meta.timestamp))", attributes: [.font: subFont, .foregroundColor: accent])
            hAttr.draw(at: CGPoint(x: (canvas.width - hAttr.size().width) / 2.0, y: barTop + bot * 0.26))
            sAttr.draw(at: CGPoint(x: (canvas.width - sAttr.size().width) / 2.0, y: barTop + bot * 0.54))
        }
    }

    // MARK: - Hassle / Noel Frame Renderers

    private func drawClassicFrame(image: UIImage, meta: CapturedPhotoMeta, isDark: Bool, showBadge: String) -> UIImage {
        let imgSize = image.size
        let ref = frameScaleRef(width: imgSize.width, height: imgSize.height)
        let sidePad = round(ref * 0.045)
        let topPad = round(ref * 0.045)
        let bottomH = round(max(ref * 0.145, imgSize.height * 0.115))
        let canvas = CGSize(width: imgSize.width + sidePad * 2, height: imgSize.height + topPad + bottomH)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            let bg = isDark ? UIColor(white: 0.05, alpha: 1) : UIColor.white
            bg.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            image.draw(in: CGRect(x: sidePad, y: topPad, width: imgSize.width, height: imgSize.height))

            let barTop = topPad + imgSize.height
            let primary = isDark ? UIColor(white: 0.94, alpha: 1) : UIColor(white: 0.10, alpha: 1)
            let secondary = isDark ? UIColor(white: 0.62, alpha: 1) : UIColor(white: 0.44, alpha: 1)
            let orange = UIColor(red: 1.0, green: 0.416, blue: 0.0, alpha: 1.0)

            let titleFont = UIFont.systemFont(ofSize: max(18, ref * 0.025), weight: .semibold)
            let exifFont = UIFont.monospacedDigitSystemFont(ofSize: max(13, ref * 0.016), weight: .regular)
            let bodyWord = meta.bodyMode == .xpan ? "X P A N" : "X 2 D  II"
            let title = NSAttributedString(string: "\(showBadge)   \(bodyWord)", attributes: [.font: titleFont, .foregroundColor: primary])
            let sub = NSAttributedString(string: "\(meta.exifLine)  ·  \(meta.presetName)", attributes: [.font: exifFont, .foregroundColor: secondary])

            let ts = title.size()
            let ss = sub.size()
            let totalH = ts.height + ss.height + titleFont.pointSize * 0.4
            let sy = barTop + (bottomH - totalH) / 2.0

            let aw = max(24, ref * 0.032)
            let ah = max(2.5, ref * 0.0028)
            orange.setFill()
            ctx.fill(CGRect(x: (canvas.width - aw) / 2.0, y: sy - ah * 2.4, width: aw, height: ah))
            title.draw(at: CGPoint(x: (canvas.width - ts.width) / 2.0, y: sy))
            sub.draw(at: CGPoint(x: (canvas.width - ss.width) / 2.0, y: sy + ts.height + titleFont.pointSize * 0.4))
        }
    }

    private func drawXPANCinemaFrame(image: UIImage, meta: CapturedPhotoMeta) -> UIImage {
        let imgSize = image.size
        let ref = frameScaleRef(width: imgSize.width, height: imgSize.height)
        let sidePad = round(ref * 0.035)
        let topPad = round(ref * 0.068)
        let bottomH = round(max(ref * 0.125, imgSize.height * 0.16))
        let canvas = CGSize(width: imgSize.width + sidePad * 2, height: imgSize.height + topPad + bottomH)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            UIColor(red: 0.035, green: 0.035, blue: 0.038, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))

            let tickW = max(10, ref * 0.013)
            let tickH = max(6, topPad * 0.28)
            let step = tickW * 2.4
            UIColor(white: 0.16, alpha: 1).setFill()
            var x = sidePad
            while x + tickW < canvas.width - sidePad {
                UIBezierPath(roundedRect: CGRect(x: x, y: topPad * 0.34, width: tickW, height: tickH), cornerRadius: tickH * 0.25).fill()
                UIBezierPath(roundedRect: CGRect(x: x, y: canvas.height - tickH - topPad * 0.28, width: tickW, height: tickH), cornerRadius: tickH * 0.25).fill()
                x += step
            }

            image.draw(in: CGRect(x: sidePad, y: topPad, width: imgSize.width, height: imgSize.height))

            let barTop = topPad + imgSize.height
            let orange = UIColor(red: 1.0, green: 0.416, blue: 0.0, alpha: 1.0)
            let titleFont = UIFont.systemFont(ofSize: max(18, ref * 0.024), weight: .bold)
            let monoFont = UIFont.monospacedDigitSystemFont(ofSize: max(13, ref * 0.015), weight: .medium)

            let left = NSAttributedString(string: "XPAN 65:24  ·  \(meta.presetName)", attributes: [.font: titleFont, .foregroundColor: UIColor(white: 0.94, alpha: 1)])
            let right = NSAttributedString(string: meta.exifLine, attributes: [.font: monoFont, .foregroundColor: orange])

            left.draw(at: CGPoint(x: sidePad + 4, y: barTop + (bottomH - left.size().height) / 2.0 - tickH * 0.5))
            right.draw(at: CGPoint(x: canvas.width - sidePad - right.size().width - 4, y: barTop + (bottomH - right.size().height) / 2.0 - tickH * 0.5))
        }
    }

    private func drawExifBarFrame(image: UIImage, meta: CapturedPhotoMeta) -> UIImage {
        let imgSize = image.size
        let ref = frameScaleRef(width: imgSize.width, height: imgSize.height)
        let barH = round(max(ref * 0.095, 76))
        let canvas = CGSize(width: imgSize.width, height: imgSize.height + barH)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            image.draw(in: CGRect(x: 0, y: 0, width: imgSize.width, height: imgSize.height))

            let barTop = imgSize.height
            let pad = round(ref * 0.036)
            let mainFont = UIFont.systemFont(ofSize: max(18, ref * 0.022), weight: .bold)
            let subFont = UIFont.monospacedDigitSystemFont(ofSize: max(13, ref * 0.0145), weight: .medium)
            let tinyFont = UIFont.systemFont(ofSize: max(11, ref * 0.0125), weight: .regular)

            let brand = NSAttributedString(string: "H  \(meta.bodyMode.rawValue)", attributes: [.font: mainFont, .foregroundColor: UIColor(white: 0.08, alpha: 1)])
            let subtitle = NSAttributedString(string: "HASSLE×LEICA  ·  \(meta.presetName)", attributes: [.font: tinyFont, .foregroundColor: UIColor(white: 0.45, alpha: 1)])
            brand.draw(at: CGPoint(x: pad, y: barTop + barH * 0.20))
            subtitle.draw(at: CGPoint(x: pad, y: barTop + barH * 0.56))

            let divX = canvas.width - round(ref * 0.38)
            UIColor(red: 1.0, green: 0.416, blue: 0.0, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: divX, y: barTop + barH * 0.24, width: max(2.5, ref * 0.0025), height: barH * 0.52))

            let exif = NSAttributedString(string: meta.exifLine, attributes: [.font: subFont, .foregroundColor: UIColor(white: 0.12, alpha: 1)])
            let df = DateFormatter()
            df.dateFormat = "yyyy.MM.dd  HH:mm"
            let dateStr = NSAttributedString(string: "\(df.string(from: meta.timestamp))  ·  \(meta.resolutionLabel)", attributes: [.font: tinyFont, .foregroundColor: UIColor(white: 0.50, alpha: 1)])
            exif.draw(at: CGPoint(x: divX + pad * 0.55, y: barTop + barH * 0.24))
            dateStr.draw(at: CGPoint(x: divX + pad * 0.55, y: barTop + barH * 0.56))
        }
    }

    private func drawLunaBadgeFrame(image: UIImage, meta: CapturedPhotoMeta) -> UIImage {
        let imgSize = image.size
        let ref = frameScaleRef(width: imgSize.width, height: imgSize.height)
        let side = round(ref * 0.04)
        let bot = round(max(ref * 0.135, imgSize.height * 0.11))
        let canvas = CGSize(width: imgSize.width + side * 2, height: imgSize.height + side + bot)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            UIColor(red: 0.09, green: 0.115, blue: 0.10, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            image.draw(in: CGRect(x: side, y: side, width: imgSize.width, height: imgSize.height))

            let barTop = side + imgSize.height
            let gold = UIColor(red: 0.95, green: 0.81, blue: 0.55, alpha: 1.0)
            let titleFont = UIFont.systemFont(ofSize: max(18, ref * 0.025), weight: .bold)
            let subFont = UIFont.monospacedDigitSystemFont(ofSize: max(12, ref * 0.014), weight: .regular)

            let mark = NSAttributedString(string: "✦  L U N A . 4 I", attributes: [.font: titleFont, .foregroundColor: gold])
            let sub = NSAttributedString(string: "\(meta.isAIHDR ? "AI HDR  ·  " : "")\(meta.bodyMode.rawValue)  ·  \(meta.exifLine)  ·  \(meta.presetName)", attributes: [.font: subFont, .foregroundColor: UIColor(white: 0.78, alpha: 1)])
            let total = mark.size().height + sub.size().height + titleFont.pointSize * 0.35
            let sy = barTop + (bot - total) / 2.0
            mark.draw(at: CGPoint(x: (canvas.width - mark.size().width) / 2.0, y: sy))
            sub.draw(at: CGPoint(x: (canvas.width - sub.size().width) / 2.0, y: sy + mark.size().height + titleFont.pointSize * 0.35))
        }
    }

    private enum NoelFrameTheme {
        case bokeh, snow, pine, nordicRed, starlight
    }

    private func drawNoelFrame(image: UIImage, meta: CapturedPhotoMeta, theme: NoelFrameTheme) -> UIImage {
        let imgSize = image.size
        let ref = frameScaleRef(width: imgSize.width, height: imgSize.height)
        let side = round(ref * 0.05)
        let top = round(ref * 0.05)
        let bot = round(max(ref * 0.16, imgSize.height * 0.13))
        let canvas = CGSize(width: imgSize.width + side * 2, height: imgSize.height + top + bot)

        let bgColor: UIColor
        let textPrimary: UIColor
        let textSecondary: UIColor
        let accent: UIColor
        let badgeTitle: String

        switch theme {
        case .bokeh:
            bgColor = UIColor(red: 0.07, green: 0.10, blue: 0.15, alpha: 1)
            textPrimary = UIColor(red: 0.99, green: 0.94, blue: 0.84, alpha: 1)
            textSecondary = UIColor(red: 0.86, green: 0.78, blue: 0.65, alpha: 0.85)
            accent = UIColor(red: 0.97, green: 0.76, blue: 0.38, alpha: 1)
            badgeTitle = "NOEL BOKEH  ·  圣诞彩晕"
        case .snow:
            bgColor = UIColor(red: 0.93, green: 0.96, blue: 0.98, alpha: 1)
            textPrimary = UIColor(red: 0.13, green: 0.19, blue: 0.26, alpha: 1)
            textSecondary = UIColor(red: 0.38, green: 0.46, blue: 0.55, alpha: 1)
            accent = UIColor(red: 0.40, green: 0.62, blue: 0.78, alpha: 1)
            badgeTitle = "WINTER SNOW  ·  冬日落雪"
        case .pine:
            bgColor = UIColor(red: 0.10, green: 0.21, blue: 0.15, alpha: 1)
            textPrimary = UIColor(red: 0.96, green: 0.93, blue: 0.86, alpha: 1)
            textSecondary = UIColor(red: 0.78, green: 0.84, blue: 0.76, alpha: 0.85)
            accent = UIColor(red: 0.85, green: 0.28, blue: 0.27, alpha: 1)
            badgeTitle = "PINE & BERRY  ·  松枝红果"
        case .nordicRed:
            bgColor = UIColor(red: 0.50, green: 0.11, blue: 0.13, alpha: 1)
            textPrimary = UIColor(red: 0.99, green: 0.94, blue: 0.85, alpha: 1)
            textSecondary = UIColor(red: 0.95, green: 0.84, blue: 0.68, alpha: 0.85)
            accent = UIColor(red: 0.96, green: 0.80, blue: 0.47, alpha: 1)
            badgeTitle = "NORDIC NOEL  ·  北欧红韵"
        case .starlight:
            bgColor = UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1)
            textPrimary = UIColor(red: 0.95, green: 0.83, blue: 0.55, alpha: 1)
            textSecondary = UIColor(white: 0.72, alpha: 1)
            accent = UIColor(red: 0.95, green: 0.83, blue: 0.55, alpha: 1)
            badgeTitle = "STARLIGHT  ·  星芒金夜"
        }

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            let cg = ctx.cgContext
            bgColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))

            srand48(42 + theme.hashValue)
            if theme == .bokeh {
                let cols = [
                    UIColor(red: 0.98, green: 0.80, blue: 0.40, alpha: 0.22),
                    UIColor(red: 0.88, green: 0.30, blue: 0.32, alpha: 0.18),
                    UIColor(red: 0.42, green: 0.82, blue: 0.60, alpha: 0.16)
                ]
                for i in 0..<20 {
                    let r = CGFloat(24 + drand48() * Double(ref * 0.05))
                    let cx = CGFloat(drand48()) * canvas.width
                    let cy = i < 7 ? CGFloat(drand48()) * top : (top + imgSize.height + CGFloat(drand48()) * bot)
                    cols[i % cols.count].setFill()
                    cg.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                }
            } else {
                accent.withAlphaComponent(0.55).setStroke()
                cg.setLineWidth(max(1.5, ref * 0.002))
                cg.stroke(CGRect(x: side * 0.45, y: top * 0.45, width: canvas.width - side * 0.9, height: canvas.height - top * 0.9))
            }

            let photoRect = CGRect(x: side, y: top, width: imgSize.width, height: imgSize.height)
            image.draw(in: photoRect)

            let barTop = top + imgSize.height
            let titleFont = UIFont.systemFont(ofSize: max(18, ref * 0.025), weight: .semibold)
            let exifFont = UIFont.monospacedDigitSystemFont(ofSize: max(13, ref * 0.015), weight: .regular)
            let titleStr = NSAttributedString(string: "✦  \(badgeTitle)  ✦", attributes: [.font: titleFont, .foregroundColor: textPrimary])
            let subStr = NSAttributedString(string: "\(meta.exifLine)  ·  \(meta.presetName)", attributes: [.font: exifFont, .foregroundColor: textSecondary])
            let totalH = titleStr.size().height + subStr.size().height + titleFont.pointSize * 0.4
            let sy = barTop + (bot - totalH) / 2.0
            titleStr.draw(at: CGPoint(x: (canvas.width - titleStr.size().width) / 2.0, y: sy))
            subStr.draw(at: CGPoint(x: (canvas.width - subStr.size().width) / 2.0, y: sy + titleStr.size().height + titleFont.pointSize * 0.4))
        }
    }

    // MARK: - Color Recipes (Leica + Rear Native + HassleKam)

    private func colorControls(_ input: CIImage, contrast: Float = 1, saturation: Float = 1, brightness: Float = 0) -> CIImage {
        let f = CIFilter.colorControls()
        f.inputImage = input
        f.contrast = contrast
        f.saturation = saturation
        f.brightness = brightness
        return f.outputImage ?? input
    }

    private func tempTint(_ input: CIImage, targetTemp: CGFloat, targetTint: CGFloat = 0) -> CIImage {
        let f = CIFilter.temperatureAndTint()
        f.inputImage = input
        f.neutral = CIVector(x: 6500, y: 0)
        f.targetNeutral = CIVector(x: targetTemp, y: targetTint)
        return f.outputImage ?? input
    }

    private func applyLeicaAuthentic(_ input: CIImage) -> CIImage {
        var o = colorControls(input, contrast: 1.15, saturation: 0.90, brightness: -0.025)
        o = tempTint(o, targetTemp: 6650, targetTint: -2)
        let curve = CIFilter.toneCurve()
        curve.inputImage = o
        curve.point0 = CGPoint(x: 0.0, y: 0.01)
        curve.point1 = CGPoint(x: 0.25, y: 0.21)
        curve.point2 = CGPoint(x: 0.50, y: 0.48)
        curve.point3 = CGPoint(x: 0.78, y: 0.79)
        curve.point4 = CGPoint(x: 1.0, y: 0.97)
        let vig = CIFilter.vignette()
        vig.inputImage = curve.outputImage ?? o
        vig.intensity = 0.52
        vig.radius = 1.48
        return vig.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyLeicaVibrant(_ input: CIImage) -> CIImage {
        var o = colorControls(input, contrast: 1.10, saturation: 1.18, brightness: 0.01)
        let vib = CIFilter.vibrance()
        vib.inputImage = o
        vib.amount = 0.28
        o = vib.outputImage ?? o
        let vig = CIFilter.vignette()
        vig.inputImage = o
        vig.intensity = 0.26
        vig.radius = 1.65
        return vig.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyLeicaBWNat(_ input: CIImage) -> CIImage {
        let m = CIFilter.photoEffectMono()
        m.inputImage = input
        return colorControls(m.outputImage ?? input, contrast: 1.08, saturation: 0.0, brightness: 0.01).cropped(to: input.extent)
    }

    private func applyLeicaBWHC(_ input: CIImage) -> CIImage {
        let noir = CIFilter.photoEffectNoir()
        noir.inputImage = input
        let o = colorControls(noir.outputImage ?? input, contrast: 1.34, saturation: 0.0, brightness: -0.02)
        let vig = CIFilter.vignette()
        vig.inputImage = o
        vig.intensity = 0.55
        vig.radius = 1.45
        return vig.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyLeicaBleach(_ input: CIImage) -> CIImage {
        var o = colorControls(input, contrast: 1.26, saturation: 0.52, brightness: -0.02)
        o = tempTint(o, targetTemp: 7050, targetTint: -4)
        return o.cropped(to: input.extent)
    }

    private func applyLeicaBlue(_ input: CIImage) -> CIImage {
        var o = colorControls(input, contrast: 1.12, saturation: 0.94, brightness: -0.01)
        o = tempTint(o, targetTemp: 7750, targetTint: -6)
        return o.cropped(to: input.extent)
    }

    private func applyLeicaSepia(_ input: CIImage) -> CIImage {
        let sepia = CIFilter.sepiaTone()
        sepia.inputImage = input
        sepia.intensity = 0.58
        return colorControls(sepia.outputImage ?? input, contrast: 1.12, saturation: 0.90, brightness: -0.01).cropped(to: input.extent)
    }

    private func applyRearCream(_ input: CIImage) -> CIImage {
        var o = tempTint(input, targetTemp: 6050, targetTint: 5)
        o = colorControls(o, contrast: 0.94, saturation: 0.92, brightness: 0.045)
        let curve = CIFilter.toneCurve()
        curve.inputImage = o
        curve.point0 = CGPoint(x: 0.0, y: 0.05)
        curve.point1 = CGPoint(x: 0.25, y: 0.28)
        curve.point2 = CGPoint(x: 0.50, y: 0.54)
        curve.point3 = CGPoint(x: 0.75, y: 0.79)
        curve.point4 = CGPoint(x: 1.0, y: 0.98)
        return curve.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyRearFresh(_ input: CIImage) -> CIImage {
        var o = tempTint(input, targetTemp: 6850, targetTint: -4)
        o = colorControls(o, contrast: 1.03, saturation: 1.08, brightness: 0.03)
        let hs = CIFilter.highlightShadowAdjust()
        hs.inputImage = o
        hs.highlightAmount = 0.90
        hs.shadowAmount = 0.16
        return hs.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyHassleCinema(_ input: CIImage) -> CIImage {
        var o = colorControls(input, contrast: 1.16, saturation: 0.96, brightness: -0.04)
        o = tempTint(o, targetTemp: 6950, targetTint: -4)
        let curve = CIFilter.toneCurve()
        curve.inputImage = o
        curve.point0 = CGPoint(x: 0.0, y: 0.02)
        curve.point1 = CGPoint(x: 0.25, y: 0.22)
        curve.point2 = CGPoint(x: 0.50, y: 0.49)
        curve.point3 = CGPoint(x: 0.78, y: 0.79)
        curve.point4 = CGPoint(x: 1.0, y: 0.96)
        let vig = CIFilter.vignette()
        vig.inputImage = curve.outputImage ?? o
        vig.intensity = 0.42
        vig.radius = 1.6
        return vig.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyVibrant(_ input: CIImage) -> CIImage {
        let vib = CIFilter.vibrance()
        vib.inputImage = colorControls(input, contrast: 1.08, saturation: 1.24, brightness: 0.01)
        vib.amount = 0.35
        return vib.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyRealColor(_ input: CIImage) -> CIImage {
        let hs = CIFilter.highlightShadowAdjust()
        hs.inputImage = colorControls(input, contrast: 1.04, saturation: 1.02, brightness: 0.0)
        hs.highlightAmount = 0.90
        hs.shadowAmount = 0.08
        return hs.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyNatural(_ input: CIImage) -> CIImage {
        tempTint(colorControls(input, contrast: 1.06, saturation: 0.94, brightness: 0.01), targetTemp: 6350, targetTint: 2).cropped(to: input.extent)
    }

    private func applyPortrait(_ input: CIImage) -> CIImage {
        var o = tempTint(input, targetTemp: 6050, targetTint: 5)
        o = colorControls(o, contrast: 1.02, saturation: 0.92, brightness: 0.025)
        let hs = CIFilter.highlightShadowAdjust()
        hs.inputImage = o
        hs.highlightAmount = 0.93
        hs.shadowAmount = 0.14
        return hs.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyLandscape(_ input: CIImage) -> CIImage {
        tempTint(colorControls(input, contrast: 1.12, saturation: 1.10, brightness: 0.0), targetTemp: 6600, targetTint: -2).cropped(to: input.extent)
    }

    private func applyXPANChrome(_ input: CIImage) -> CIImage {
        var o = colorControls(input, contrast: 1.14, saturation: 0.84, brightness: -0.01)
        o = tempTint(o, targetTemp: 6750, targetTint: 2)
        let curve = CIFilter.toneCurve()
        curve.inputImage = o
        curve.point0 = CGPoint(x: 0.0, y: 0.03)
        curve.point1 = CGPoint(x: 0.25, y: 0.24)
        curve.point2 = CGPoint(x: 0.50, y: 0.50)
        curve.point3 = CGPoint(x: 0.75, y: 0.77)
        curve.point4 = CGPoint(x: 1.0, y: 0.97)
        return curve.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyGoldenHour(_ input: CIImage) -> CIImage {
        tempTint(colorControls(input, contrast: 1.06, saturation: 1.08, brightness: 0.01), targetTemp: 5250, targetTint: 8).cropped(to: input.extent)
    }

    private func applyMono(_ input: CIImage) -> CIImage {
        let m = CIFilter.photoEffectMono()
        m.inputImage = input
        let o = colorControls(m.outputImage ?? input, contrast: 1.20, saturation: 0, brightness: -0.01)
        let vig = CIFilter.vignette()
        vig.inputImage = o
        vig.intensity = 0.35
        vig.radius = 1.6
        return vig.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyFujiFilm(_ input: CIImage) -> CIImage {
        let o = colorControls(input, contrast: 1.09, saturation: 1.04, brightness: 0.01)
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = o
        matrix.rVector = CIVector(x: 0.98, y: 0.01, z: 0.0, w: 0)
        matrix.gVector = CIVector(x: 0.0, y: 1.03, z: 0.02, w: 0)
        matrix.bVector = CIVector(x: 0.0, y: 0.02, z: 1.02, w: 0)
        return (matrix.outputImage ?? o).cropped(to: input.extent)
    }

    private func applyLeicaM9(_ input: CIImage) -> CIImage {
        var o = colorControls(input, contrast: 1.19, saturation: 1.08, brightness: -0.025)
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = o
        matrix.rVector = CIVector(x: 1.05, y: 0.0, z: 0.0, w: 0)
        matrix.gVector = CIVector(x: 0.0, y: 1.0, z: 0.0, w: 0)
        matrix.bVector = CIVector(x: 0.0, y: 0.0, z: 0.93, w: 0)
        o = matrix.outputImage ?? o
        let vig = CIFilter.vignette()
        vig.inputImage = o
        vig.intensity = 0.48
        vig.radius = 1.48
        return vig.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyVivoZeiss(_ input: CIImage) -> CIImage {
        var o = tempTint(input, targetTemp: 6420, targetTint: 2)
        o = colorControls(o, contrast: 1.05, saturation: 0.96, brightness: 0.02)
        let hs = CIFilter.highlightShadowAdjust()
        hs.inputImage = o
        hs.highlightAmount = 0.90
        hs.shadowAmount = 0.12
        let sharp = CIFilter.sharpenLuminance()
        sharp.inputImage = hs.outputImage ?? o
        sharp.sharpness = 0.30
        return sharp.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyVivoFilm(_ input: CIImage) -> CIImage {
        var o = tempTint(input, targetTemp: 5950, targetTint: -3)
        o = colorControls(o, contrast: 1.10, saturation: 0.88, brightness: 0.01)
        let curve = CIFilter.toneCurve()
        curve.inputImage = o
        curve.point0 = CGPoint(x: 0.0, y: 0.05)
        curve.point1 = CGPoint(x: 0.25, y: 0.25)
        curve.point2 = CGPoint(x: 0.50, y: 0.51)
        curve.point3 = CGPoint(x: 0.78, y: 0.79)
        curve.point4 = CGPoint(x: 1.0, y: 0.96)
        return curve.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyPortra400(_ input: CIImage) -> CIImage {
        var o = tempTint(input, targetTemp: 5850, targetTint: 6)
        o = colorControls(o, contrast: 0.96, saturation: 1.08, brightness: 0.02)
        let curve = CIFilter.toneCurve()
        curve.inputImage = o
        curve.point0 = CGPoint(x: 0.0, y: 0.04)
        curve.point1 = CGPoint(x: 0.25, y: 0.26)
        curve.point2 = CGPoint(x: 0.50, y: 0.52)
        curve.point3 = CGPoint(x: 0.75, y: 0.77)
        curve.point4 = CGPoint(x: 1.0, y: 0.97)
        return curve.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyEktar100(_ input: CIImage) -> CIImage {
        tempTint(colorControls(input, contrast: 1.16, saturation: 1.24, brightness: -0.01), targetTemp: 6150, targetTint: 4).cropped(to: input.extent)
    }

    private func applyVelvia50(_ input: CIImage) -> CIImage {
        let vib = CIFilter.vibrance()
        vib.inputImage = colorControls(input, contrast: 1.22, saturation: 1.32, brightness: -0.02)
        vib.amount = 0.28
        return vib.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyTriX400(_ input: CIImage) -> CIImage {
        let noir = CIFilter.photoEffectNoir()
        noir.inputImage = input
        return colorControls(noir.outputImage ?? input, contrast: 1.24, saturation: 0, brightness: 0.01).cropped(to: input.extent)
    }

    private func applyCinestill800T(_ input: CIImage) -> CIImage {
        var o = tempTint(input, targetTemp: 7600, targetTint: -8)
        o = colorControls(o, contrast: 1.14, saturation: 1.12, brightness: -0.02)
        let bloom = CIFilter.bloom()
        bloom.inputImage = o
        bloom.intensity = 0.24
        bloom.radius = 9.0
        return bloom.outputImage?.cropped(to: input.extent) ?? input
    }

    private func applyCustomLUT(filename: String, to input: CIImage) -> CIImage {
        cacheLock.lock()
        var parsed = lutCache[filename]
        cacheLock.unlock()

        if parsed == nil {
            parsed = try? preloadLUT(filename: filename)
        }
        guard let lut = parsed else { return input }

        let cube = CIFilter.colorCubeWithColorSpace()
        cube.inputImage = input
        cube.cubeDimension = Float(lut.dimension)
        cube.cubeData = lut.cubeData
        cube.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        return cube.outputImage?.cropped(to: input.extent) ?? input
    }
}
