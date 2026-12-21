import Foundation
import AVFoundation
import CoreImage
import Photos
import UIKit
import Combine

/// Represents a physical or virtual focal-length lens option on the current iPhone.
struct LensOption: Identifiable, Equatable {
    let id: String
    let label: String
    let focalLengthMM: Int
    let deviceType: AVCaptureDevice.DeviceType
    let zoomFactor: CGFloat
    let position: AVCaptureDevice.Position
}

/// Unified AVFoundation camera controller powering BOTH:
/// - Leica Camera system (Authentic/Vibrant dual look, 12.5M/50M, native Smart FOV & Portrait 46/75mm stops,
///   Leica Instant M9, Sticker/Photo Booth, Rear-Card ESP mode, Magic-Wand Beauty + Filter, Device Identity EXIF)
/// - Hasselblad system (Fusion edition: XPAN 65:24 / X2D II, LUNA.4I AI HDR, LUNA.FR framing, Starburst,
///   9 shooting modes, 3D `.cube` LUTs, Live Art 3s, Double Exposure, Night ART, XPAN Panorama)
final class CameraEngine: NSObject, ObservableObject {
    // MARK: - Brand & Edition State

    @Published var brandSystem: CameraBrandSystem = AppEdition.current.defaultBrandSystem {
        didSet {
            if !AppEdition.current.supportsHasselblad && brandSystem != .leica {
                brandSystem = .leica
                return
            }
            UserDefaults.standard.set(brandSystem.rawValue, forKey: "lh_brandSystem")
            syncModesAndPresetForBrandSwitch()
            pushWidgetState()
        }
    }

    @Published var bodyMode: CameraBodyMode = AppEdition.current == .leicaOnly ? .leicaMain : .leicaMain {
        didSet {
            UserDefaults.standard.set(bodyMode.rawValue, forKey: "lh_bodyMode")
            isRearScreenMode = (bodyMode == .leicaRearCard)
            pushWidgetState()
        }
    }

    // Leica-specific state
    @Published var leicaAspect: LeicaAspectRatio = .ratio4x3 {
        didSet { UserDefaults.standard.set(leicaAspect.rawValue, forKey: "lh_leicaAspect") }
    }
    @Published var leicaResolution: LeicaResolutionMode = .mp12_5 {
        didSet { UserDefaults.standard.set(leicaResolution.rawValue, forKey: "lh_leicaRes") }
    }
    @Published var leicaColorLook: LeicaColorLook = .authentic {
        didSet { UserDefaults.standard.set(leicaColorLook.rawValue, forKey: "lh_leicaLook") }
    }
    @Published var leicaPortraitLens: LeicaPortraitLens = .none {
        didSet { UserDefaults.standard.set(leicaPortraitLens.rawValue, forKey: "lh_leicaPortraitLens") }
    }
    @Published var leicaStickerTemplate: LeicaStickerTemplate = .leicaStrip {
        didSet { UserDefaults.standard.set(leicaStickerTemplate.rawValue, forKey: "lh_leicaSticker") }
    }
    @Published var leicaShutterSound: LeicaShutterSoundStyle = .rangefinderM {
        didSet { UserDefaults.standard.set(leicaShutterSound.rawValue, forKey: "lh_leicaSound") }
    }
    @Published var deviceIdentity: LeicaDeviceIdentity = .xiaomi17UltraLeica {
        didSet {
            UserDefaults.standard.set(deviceIdentity.rawValue, forKey: "lh_deviceIdentity")
            pushWidgetState()
        }
    }
    @Published var customDeviceName: String = "LEICA Q3" {
        didSet {
            UserDefaults.standard.set(customDeviceName, forKey: "lh_customDeviceName")
            pushWidgetState()
        }
    }
    @Published var beautySettings: BeautySettings = .off
    @Published var isRearScreenMode: Bool = false
    @Published var rearFillLightHalo: Bool = false {
        didSet { UserDefaults.standard.set(rearFillLightHalo, forKey: "lh_rearFillLight") }
    }
    @Published var rearTapToShoot: Bool = true {
        didSet { UserDefaults.standard.set(rearTapToShoot, forKey: "lh_rearTapToShoot") }
    }

    // Native Leica Smart FOV stop memory (23/28/35mm, Portrait 2x 46/75mm, Tele 10x/20x)
    @Published var activeLeicaZoomStop: String = "1x"
    @Published var leicaMainFocalStep: Int = 23      // cycles 23 -> 28 -> 35
    @Published var leicaPortrait2xFocalMM: Int = 46  // toggles 46 <-> 75
    @Published var leicaTeleFocalStep: Int = 10      // toggles 10 <-> 20
    @Published var focalToastText: String? = nil
    private var focalToastWorkItem: DispatchWorkItem?

    // Hasselblad-specific state
    @Published var x2dAspect: X2DAspectRatio = .ratio4x3 {
        didSet { UserDefaults.standard.set(x2dAspect.rawValue, forKey: "lh_x2dAspect") }
    }
    @Published var x2dTheme: X2DBodyTheme = .mossGreen {
        didSet { UserDefaults.standard.set(x2dTheme.rawValue, forKey: "lh_x2dTheme") }
    }

    // Shared shooting state
    @Published var shootingMode: ShootingMode = .leicaPhoto
    @Published var selectedPreset: FilmPreset = .leicaAuthentic {
        didSet { pushWidgetState() }
    }
    @Published var presetIntensity: Double = 1.0
    @Published var watermarkStyle: WatermarkStyle = .leicaClassicWhite {
        didSet { UserDefaults.standard.set(watermarkStyle.rawValue, forKey: "lh_watermark") }
    }
    @Published var customPresets: [FilmPreset] = []

    @Published var aiHDREnabled: Bool = true {
        didSet { UserDefaults.standard.set(aiHDREnabled, forKey: "lh_aiHDR") }
    }
    @Published var apertureStop: ApertureStop = .off
    @Published var gridStyle: GridStyle = .ruleOfThirds {
        didSet { UserDefaults.standard.set(gridStyle.rawValue, forKey: "lh_grid") }
    }
    @Published var showLevel: Bool = true {
        didSet { UserDefaults.standard.set(showLevel, forKey: "lh_level") }
    }
    @Published var selfTimer: SelfTimerOption = .off
    @Published var flashMode: AVCaptureDevice.FlashMode = .off
    @Published var doubleExposureBlend: DoubleExposureBlend = .screen {
        didSet { UserDefaults.standard.set(doubleExposureBlend.rawValue, forKey: "lh_deBlend") }
    }
    @Published var nightArtLightTrails: Bool = true
    @Published var soundEnabled: Bool = true {
        didSet {
            SoundAndHapticsManager.shared.soundEnabled = soundEnabled
            UserDefaults.standard.set(soundEnabled, forKey: "lh_sound")
        }
    }
    @Published var hapticsEnabled: Bool = true {
        didSet {
            SoundAndHapticsManager.shared.hapticsEnabled = hapticsEnabled
            UserDefaults.standard.set(hapticsEnabled, forKey: "lh_haptics")
        }
    }
    @Published var aiKeysEnabled: Bool = true {
        didSet {
            volumeController.isEnabled = aiKeysEnabled
            UserDefaults.standard.set(aiKeysEnabled, forKey: "lh_aiKeys")
        }
    }
    @Published var hasCompletedInitialIconSetup: Bool = false {
        didSet { UserDefaults.standard.set(hasCompletedInitialIconSetup, forKey: "lh_hasCompletedOnboarding") }
    }
    @Published var photoStorageLocation: PhotoStorageLocation = .inApp {
        didSet {
            UserDefaults.standard.set(photoStorageLocation.rawValue, forKey: "lh_photoStorageLocation")
            refreshLatestThumbnailForCurrentStorage()
        }
    }
    @Published var inAppPhotos: [StoredPhotoRecord] = []
    @Published var activeIcon: AppIconOption = .defaultIcon

    // Orientation state (supports auto rotation + one-tap forced landscape/portrait)
    @Published var orientationMode: ShootingOrientationMode = .auto {
        didSet {
            UserDefaults.standard.set(orientationMode.rawValue, forKey: "lh_orientationMode")
            applyOrientationPolicy()
        }
    }
    @Published var interfaceOrientation: UIInterfaceOrientation = .portrait
    @Published var physicalOrientation: AVCaptureVideoOrientation = .portrait
    var isLandscapeUI: Bool {
        interfaceOrientation == .landscapeLeft || interfaceOrientation == .landscapeRight
    }

    // Lenses
    @Published var availableLenses: [LensOption] = []
    @Published var activeLens: LensOption?
    @Published var isUsingFrontCamera: Bool = false
    @Published var isSwitchingLens: Bool = false

    // Manual parameters
    @Published var evBias: Float = 0.0
    @Published var isoValue: Float = 100.0
    @Published var shutterSeconds: Double = 1.0 / 120.0
    @Published var kelvinWB: Float = 5500.0
    @Published var focusPosition: Float = 0.5
    @Published var isAutoExposure: Bool = true
    @Published var isAutoWB: Bool = true
    @Published var isAutoFocus: Bool = true

    @Published var minISO: Float = 50.0
    @Published var maxISO: Float = 1600.0
    @Published var minShutter: Double = 1.0 / 4000.0
    @Published var maxShutter: Double = 1.0 / 2.0

    // Live telemetry readout
    @Published var currentISO: Int = 100
    @Published var currentShutter: Double = 1.0 / 120.0
    @Published var currentAperture: Double = 1.8

    // Special mode live states
    @Published var firstExposureImage: CIImage?
    @Published var isAwaitingSecondExposure: Bool = false
    @Published var countdownRemaining: Int = 0
    @Published var isRecordingNightArt: Bool = false
    @Published var nightArtProgress: Double = 0.0
    @Published var isRecordingPano: Bool = false
    @Published var panoFrameCount: Int = 0
    @Published var isRecordingLiveClip: Bool = false
    @Published var showNegativeFlash: Bool = false

    // Capture results & feedback
    @Published var lastCapturedImage: UIImage?
    @Published var lastCapturedBaseImage: UIImage?
    @Published var lastCapturedVideoURL: URL?
    @Published var lastCapturedMeta: CapturedPhotoMeta?
    @Published var statusBanner: String?
    @Published var isCapturing: Bool = false
    @Published var permissionDenied: Bool = false

    // Sub-engines
    let pipeline = ImageProcessingPipeline()
    let framingAssistant = FramingAssistantEngine()
    let volumeController = VolumeButtonController()
    let systemPhotoLibrary = SystemPhotoLibraryManager()
    var onPreviewFrame: ((CIImage) -> Void)?

    // MARK: - Private AVFoundation properties

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.tony.leicahassle.sessionQueue", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "com.tony.leicahassle.videoQueue", qos: .userInteractive)
    private let workQueue = DispatchQueue(label: "com.tony.leicahassle.workQueue", qos: .userInitiated)
    private var currentDevice: AVCaptureDevice?
    private var currentInput: AVCaptureDeviceInput?
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()

    // Photo capture buffers
    private var rawTempData: Data?
    private var processedTempData: Data?
    private var pendingMeta: CapturedPhotoMeta?
    private var hqFramesBuffer: [CIImage] = []
    private var isCollectingHQ: Bool = false

    // Night ART accumulation
    private var nightArtAccum: CIImage?
    private var nightArtFrameCount: Int = 0
    private let nightArtTargetFrames: Int = 22

    // XPAN Pano sweep frames
    private var panoFrames: [CIImage] = []
    private var lastPanoCaptureTime: CFAbsoluteTime = 0

    // Live Art 3-second clip writer
    private var assetWriter: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?
    private var writerAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var liveClipURL: URL?
    private var liveClipStartTime: CMTime?
    private var liveClipTargetFinish: CFAbsoluteTime = 0
    private var liveClipSize: CGSize = CGSize(width: 720, height: 960)
    private var pendingLiveBaseImage: UIImage?
    private var pendingLiveMeta: CapturedPhotoMeta?

    // Queue-owned orientation state
    private var activeVideoOrientation: AVCaptureVideoOrientation = .portrait
    private var isLandscapePreview: Bool = false
    private var pendingCaptureIsLandscape: Bool = false

    private var timerTask: DispatchWorkItem?
    private var pinchBaseZoom: CGFloat = 1.0

    var resolvedDeviceName: String {
        deviceIdentity.resolvedModelName(customText: customDeviceName)
    }

    var resolvedDeviceMake: String {
        deviceIdentity.resolvedMake(customText: customDeviceName)
    }

    var allPresetsForActiveBrand: [FilmPreset] {
        FilmPreset.presets(for: brandSystem) + customPresets
    }

    var effectiveFocalLengthMM: Int {
        if brandSystem == .leica {
            switch activeLeicaZoomStop {
            case "0.6x": return 14
            case "0.7x": return 16
            case "1x": return leicaMainFocalStep
            case "2x": return shootingMode == .leicaPortrait ? leicaPortrait2xFocalMM : 46
            case "5x": return 115
            case "10x": return 230
            case "20x": return 460
            default: return activeLens?.focalLengthMM ?? 23
            }
        }
        return activeLens?.focalLengthMM ?? 24
    }

    override init() {
        super.init()
        loadPreferences()
        if !AppEdition.current.supportsHasselblad {
            brandSystem = .leica
            if !bodyMode.isLeica { bodyMode = .leicaMain }
            if !watermarkStyle.isLeica && watermarkStyle != .none {
                watermarkStyle = .leicaClassicWhite
            }
        }
        reloadInAppPhotos()
        refreshLatestThumbnailForCurrentStorage()
        customPresets = CubeLUTParser.loadPersistedPresets()
        syncActiveIconFromSystem()

        volumeController.isEnabled = aiKeysEnabled
        volumeController.onVolumeUp = { [weak self] in
            self?.cycleApertureStop()
        }
        volumeController.onVolumeDown = { [weak self] in
            self?.triggerShutter()
        }
    }

    private func loadPreferences() {
        let ud = UserDefaults.standard
        if let raw = ud.string(forKey: "lh_brandSystem"), let v = CameraBrandSystem(rawValue: raw) {
            brandSystem = AppEdition.current.supportsHasselblad ? v : .leica
        }
        if let raw = ud.string(forKey: "lh_bodyMode"), let v = CameraBodyMode(rawValue: raw) { bodyMode = v }
        if let raw = ud.string(forKey: "lh_leicaAspect"), let v = LeicaAspectRatio(rawValue: raw) { leicaAspect = v }
        if let raw = ud.string(forKey: "lh_leicaRes"), let v = LeicaResolutionMode(rawValue: raw) { leicaResolution = v }
        if let raw = ud.string(forKey: "lh_leicaLook"), let v = LeicaColorLook(rawValue: raw) { leicaColorLook = v }
        if let raw = ud.string(forKey: "lh_leicaPortraitLens"), let v = LeicaPortraitLens(rawValue: raw) { leicaPortraitLens = v }
        if let raw = ud.string(forKey: "lh_leicaSticker"), let v = LeicaStickerTemplate(rawValue: raw) { leicaStickerTemplate = v }
        if let raw = ud.string(forKey: "lh_leicaSound"), let v = LeicaShutterSoundStyle(rawValue: raw) { leicaShutterSound = v }
        if let raw = ud.string(forKey: "lh_deviceIdentity"), let v = LeicaDeviceIdentity(rawValue: raw) { deviceIdentity = v }
        if let txt = ud.string(forKey: "lh_customDeviceName") { customDeviceName = txt }
        if ud.object(forKey: "lh_rearFillLight") != nil { rearFillLightHalo = ud.bool(forKey: "lh_rearFillLight") }
        if ud.object(forKey: "lh_rearTapToShoot") != nil { rearTapToShoot = ud.bool(forKey: "lh_rearTapToShoot") }
        if let raw = ud.string(forKey: "lh_x2dAspect"), let v = X2DAspectRatio(rawValue: raw) { x2dAspect = v }
        if let raw = ud.string(forKey: "lh_x2dTheme"), let v = X2DBodyTheme(rawValue: raw) { x2dTheme = v }
        if let raw = ud.string(forKey: "lh_watermark"), let v = WatermarkStyle(rawValue: raw) { watermarkStyle = v }
        if let raw = ud.string(forKey: "lh_grid"), let v = GridStyle(rawValue: raw) { gridStyle = v }
        if let raw = ud.string(forKey: "lh_deBlend"), let v = DoubleExposureBlend(rawValue: raw) { doubleExposureBlend = v }
        if ud.object(forKey: "lh_aiHDR") != nil { aiHDREnabled = ud.bool(forKey: "lh_aiHDR") }
        if ud.object(forKey: "lh_level") != nil { showLevel = ud.bool(forKey: "lh_level") }
        if ud.object(forKey: "lh_sound") != nil { soundEnabled = ud.bool(forKey: "lh_sound") }
        if ud.object(forKey: "lh_haptics") != nil { hapticsEnabled = ud.bool(forKey: "lh_haptics") }
        if ud.object(forKey: "lh_aiKeys") != nil { aiKeysEnabled = ud.bool(forKey: "lh_aiKeys") }
        if ud.object(forKey: "lh_hasCompletedOnboarding") != nil {
            hasCompletedInitialIconSetup = ud.bool(forKey: "lh_hasCompletedOnboarding")
        }
        if let raw = ud.string(forKey: "lh_photoStorageLocation"),
           let loc = PhotoStorageLocation(rawValue: raw) {
            photoStorageLocation = loc
        }
        if let raw = ud.string(forKey: "lh_orientationMode"),
           let mode = ShootingOrientationMode(rawValue: raw) {
            orientationMode = mode
        }
        SoundAndHapticsManager.shared.soundEnabled = soundEnabled
        SoundAndHapticsManager.shared.hapticsEnabled = hapticsEnabled
        selectedPreset = brandSystem == .leica ? leicaColorLook.linkedPreset : .hassleCinema
    }

    private func syncModesAndPresetForBrandSwitch() {
        if brandSystem == .leica {
            if !bodyMode.isLeica { bodyMode = .leicaMain }
            if !shootingMode.isLeicaMode && shootingMode != .nightArt && shootingMode != .liveArt {
                shootingMode = .leicaPhoto
            }
            if !FilmPreset.leicaPresets.contains(selectedPreset) {
                selectedPreset = leicaColorLook.linkedPreset
            }
            if !watermarkStyle.isLeica && watermarkStyle != .none {
                watermarkStyle = .leicaClassicWhite
            }
        } else {
            if bodyMode.isLeica { bodyMode = .xpan }
            if shootingMode.isLeicaMode { shootingMode = .normal }
            if !FilmPreset.hasslePresets.contains(selectedPreset) {
                selectedPreset = .hassleCinema
            }
            if watermarkStyle.isLeica {
                watermarkStyle = .hasslebladClassic
            }
        }
    }

    private func pushWidgetState() {
        SharedStore.shared.updateState(
            brand: brandSystem,
            preset: selectedPreset,
            bodyMode: bodyMode,
            deviceIdentity: resolvedDeviceName
        )
    }

    private func syncActiveIconFromSystem() {
        let currentName = UIApplication.shared.alternateIconName
        if let match = AppIconOption.allCases.first(where: { $0.alternateIconName == currentName }) {
            activeIcon = match
        } else {
            activeIcon = .defaultIcon
        }
    }

    // MARK: - Lifecycle

    func start() {
        if aiKeysEnabled { volumeController.start() }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStartSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.configureAndStartSession() }
                    else { self?.permissionDenied = true }
                }
            }
        default:
            DispatchQueue.main.async { self.permissionDenied = true }
        }
    }

    func stop() {
        volumeController.stop()
        cancelTimer()
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    private func configureAndStartSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.inputs.isEmpty {
                self.discoverLenses()
                self.setupSession()
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    private func discoverLenses() {
        var lenses: [LensOption] = []
        if AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) != nil {
            lenses.append(LensOption(id: "0.5x", label: "13mm", focalLengthMM: 13, deviceType: .builtInUltraWideCamera, zoomFactor: 1.0, position: .back))
        }
        if AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil {
            lenses.append(LensOption(id: "1x", label: "24mm", focalLengthMM: 24, deviceType: .builtInWideAngleCamera, zoomFactor: 1.0, position: .back))
            lenses.append(LensOption(id: "2x", label: "48mm", focalLengthMM: 48, deviceType: .builtInWideAngleCamera, zoomFactor: 2.0, position: .back))
        }
        if AVCaptureDevice.default(.builtInTelephotoCamera, for: .video, position: .back) != nil {
            lenses.append(LensOption(id: "3x", label: "77mm", focalLengthMM: 77, deviceType: .builtInTelephotoCamera, zoomFactor: 1.0, position: .back))
        }
        let defaultLens = lenses.first(where: { $0.id == "1x" }) ?? lenses.first
        DispatchQueue.main.async {
            self.availableLenses = lenses
            self.activeLens = defaultLens
        }
    }

    private func setupSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(for: .video)

        guard let captureDevice = device,
              let input = try? AVCaptureDeviceInput(device: captureDevice),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }

        session.addInput(input)
        self.currentDevice = captureDevice
        self.currentInput = input

        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.isHighResolutionCaptureEnabled = true
            photoOutput.maxPhotoQualityPrioritization = .quality
            if photoOutput.isAppleProRAWSupported {
                photoOutput.isAppleProRAWEnabled = true
            }
        }

        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)

        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
            if let connection = videoOutput.connection(with: .video), connection.isVideoOrientationSupported {
                connection.videoOrientation = activeVideoOrientation
                if connection.isVideoMirroringSupported {
                    connection.isVideoMirrored = isUsingFrontCamera
                }
            }
        }
        if let photoConn = photoOutput.connection(with: .video), photoConn.isVideoOrientationSupported {
            photoConn.videoOrientation = activeVideoOrientation
            if photoConn.isVideoMirroringSupported {
                photoConn.isVideoMirrored = isUsingFrontCamera
            }
        }

        session.commitConfiguration()
        syncDeviceCapabilities(captureDevice)
    }

    private func syncDeviceCapabilities(_ device: AVCaptureDevice) {
        let format = device.activeFormat
        let minI = format.minISO
        let maxI = min(format.maxISO, 6400)
        let minS = max(CMTimeGetSeconds(format.minExposureDuration), 1.0 / 8000.0)
        let maxS = min(CMTimeGetSeconds(format.maxExposureDuration), 1.0)
        let aperture = Double(device.lensAperture)

        DispatchQueue.main.async {
            self.minISO = minI
            self.maxISO = maxI
            self.minShutter = minS
            self.maxShutter = maxS
            self.currentAperture = aperture
            self.isoValue = max(minI, min(device.iso, maxI))
            self.shutterSeconds = max(minS, min(CMTimeGetSeconds(device.exposureDuration), maxS))
        }
    }

    // MARK: - Leica Smart FOV / Native Focal Cycling

    func showTransientFocalBadge(_ text: String) {
        focalToastWorkItem?.cancel()
        focalToastText = text
        let item = DispatchWorkItem { [weak self] in
            self?.focalToastText = nil
        }
        focalToastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: item)
    }

    func selectLeicaZoomStop(_ stop: String) {
        SoundAndHapticsManager.shared.tick()
        let wasSame = (activeLeicaZoomStop == stop)
        activeLeicaZoomStop = stop

        var targetZoom: CGFloat = 1.0
        var focalMM = 23
        var useUltraWide = false

        switch stop {
        case "0.6x":
            useUltraWide = true
            targetZoom = 1.0
            focalMM = 14
        case "0.7x":
            useUltraWide = true
            targetZoom = 1.2
            focalMM = 16
        case "1x":
            if wasSame {
                if leicaMainFocalStep == 23 { leicaMainFocalStep = 28 }
                else if leicaMainFocalStep == 28 { leicaMainFocalStep = 35 }
                else { leicaMainFocalStep = 23 }
            }
            focalMM = leicaMainFocalStep
            targetZoom = CGFloat(focalMM) / 23.0
        case "2x":
            if shootingMode == .leicaPortrait {
                if wasSame {
                    leicaPortrait2xFocalMM = (leicaPortrait2xFocalMM == 46) ? 75 : 46
                }
                focalMM = leicaPortrait2xFocalMM
                targetZoom = CGFloat(focalMM) / 23.0
            } else {
                focalMM = 46
                targetZoom = 2.0
            }
        case "5x":
            focalMM = 115
            targetZoom = 5.0
        case "10x", "20x":
            if wasSame {
                leicaTeleFocalStep = (leicaTeleFocalStep == 10) ? 20 : 10
            } else {
                leicaTeleFocalStep = (stop == "20x") ? 20 : 10
            }
            activeLeicaZoomStop = "\(leicaTeleFocalStep)x"
            focalMM = leicaTeleFocalStep * 23
            targetZoom = CGFloat(leicaTeleFocalStep)
        default:
            break
        }

        showTransientFocalBadge("\(focalMM)mm")

        let preferredType: AVCaptureDevice.DeviceType =
            useUltraWide && AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) != nil
            ? .builtInUltraWideCamera
            : .builtInWideAngleCamera

        let lens = LensOption(
            id: stop,
            label: "\(focalMM)mm",
            focalLengthMM: focalMM,
            deviceType: preferredType,
            zoomFactor: targetZoom,
            position: .back
        )
        selectLens(lens)
    }

    func toggleRearScreenMode() {
        SoundAndHapticsManager.shared.tick()
        if brandSystem != .leica {
            brandSystem = .leica
        }
        isRearScreenMode.toggle()
        bodyMode = isRearScreenMode ? .leicaRearCard : .leicaMain
        showBanner(isRearScreenMode ? "已进入背屏紧凑取景（ESP）" : "已返回主屏取景")
    }

    func toggleLeicaLook() {
        SoundAndHapticsManager.shared.tick()
        leicaColorLook = leicaColorLook.toggled()
        selectedPreset = leicaColorLook.linkedPreset
        showBanner("徕卡画质：\(leicaColorLook.title)")
    }

    func toggleLeicaResolution() {
        SoundAndHapticsManager.shared.tick()
        leicaResolution = leicaResolution.next()
        showBanner("分辨率已切换：\(leicaResolution.rawValue)")
    }

    // MARK: - Orientation Policy & Landscape Shooting

    static func currentWindowInterfaceOrientation() -> UIInterfaceOrientation {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        return activeScene?.interfaceOrientation ?? .portrait
    }

    private static func avOrientation(from uiOrientation: UIInterfaceOrientation) -> AVCaptureVideoOrientation {
        switch uiOrientation {
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        case .portraitUpsideDown: return .portraitUpsideDown
        default: return .portrait
        }
    }

    func applyOrientationPolicy(preferredRequest: UIInterfaceOrientationMask? = nil) {
        let mask: UIInterfaceOrientationMask
        switch orientationMode {
        case .auto: mask = .allButUpsideDown
        case .landscape: mask = .landscape
        case .portrait: mask = .portrait
        }
        AppOrientationDelegate.orientationLock = mask

        let applyOnMain = { [weak self] in
            guard let self else { return }
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            for scene in scenes {
                for window in scene.windows {
                    window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                }
                let requestMask: UIInterfaceOrientationMask?
                if let preferredRequest {
                    requestMask = preferredRequest
                } else {
                    switch self.orientationMode {
                    case .landscape:
                        requestMask = (self.physicalOrientation == .landscapeLeft) ? .landscapeLeft : .landscapeRight
                    case .portrait:
                        requestMask = .portrait
                    case .auto:
                        requestMask = nil
                    }
                }
                if let requestMask {
                    scene.requestGeometryUpdate(UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: requestMask)) { _ in }
                }
            }
        }
        if Thread.isMainThread {
            applyOnMain()
        } else {
            DispatchQueue.main.async(execute: applyOnMain)
        }
    }

    func toggleLandscapeShooting() {
        SoundAndHapticsManager.shared.tick()
        if !isLandscapeUI {
            orientationMode = .landscape
            let target: UIInterfaceOrientationMask = (physicalOrientation == .landscapeLeft) ? .landscapeLeft : .landscapeRight
            applyOrientationPolicy(preferredRequest: target)
            showBanner("已切换横屏拍摄")
        } else if physicalOrientation == .landscapeLeft || physicalOrientation == .landscapeRight {
            orientationMode = .portrait
            showBanner("已切换竖屏锁定")
        } else {
            orientationMode = .auto
            applyOrientationPolicy(preferredRequest: .portrait)
            showBanner("已返回竖屏拍摄")
        }
    }

    func updateInterfaceOrientation(_ orientation: UIInterfaceOrientation) {
        guard orientation == .portrait || orientation == .landscapeLeft || orientation == .landscapeRight else {
            return
        }
        if Thread.isMainThread {
            if self.interfaceOrientation != orientation {
                self.interfaceOrientation = orientation
            }
        } else {
            DispatchQueue.main.async {
                if self.interfaceOrientation != orientation {
                    self.interfaceOrientation = orientation
                }
            }
        }

        let av = Self.avOrientation(from: orientation)
        let landscape = (av == .landscapeLeft || av == .landscapeRight)
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard !(self.isRecordingNightArt || self.isRecordingLiveClip || self.isRecordingPano) else { return }
            self.activeVideoOrientation = av
            self.isLandscapePreview = landscape
            if let videoConn = self.videoOutput.connection(with: .video), videoConn.isVideoOrientationSupported {
                videoConn.videoOrientation = av
                if videoConn.isVideoMirroringSupported {
                    videoConn.isVideoMirrored = self.isUsingFrontCamera
                }
            }
            if let photoConn = self.photoOutput.connection(with: .video), photoConn.isVideoOrientationSupported {
                photoConn.videoOrientation = av
                if photoConn.isVideoMirroringSupported {
                    photoConn.isVideoMirrored = self.isUsingFrontCamera
                }
            }
        }
    }

    func updatePhysicalOrientation(_ orientation: AVCaptureVideoOrientation) {
        if Thread.isMainThread {
            if self.physicalOrientation != orientation {
                self.physicalOrientation = orientation
            }
        } else {
            DispatchQueue.main.async {
                if self.physicalOrientation != orientation {
                    self.physicalOrientation = orientation
                }
            }
        }
        updateInterfaceOrientation(Self.currentWindowInterfaceOrientation())
    }

    // MARK: - Deep Link from Widgets

    func handleDeepLink(_ url: URL) {
        guard url.scheme == "hassleleica" || url.scheme == "leicakam" || url.scheme == "hasslekam" else { return }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item -> (String, String)? in
            guard let v = item.value else { return nil }
            return (item.name, v)
        })

        if let brandRaw = items["brand"] {
            if brandRaw == "leica" { brandSystem = .leica }
            else if brandRaw == "hasselblad", AppEdition.current.supportsHasselblad { brandSystem = .hasselblad }
        }
        if let bodyRaw = items["body"] {
            if bodyRaw == "xpan", AppEdition.current.supportsHasselblad {
                brandSystem = .hasselblad
                bodyMode = .xpan
            } else if bodyRaw == "x2d", AppEdition.current.supportsHasselblad {
                brandSystem = .hasselblad
                bodyMode = .x2d
            } else if bodyRaw == "rear" {
                brandSystem = .leica
                bodyMode = .leicaRearCard
            } else if bodyRaw == "leica" {
                brandSystem = .leica
                bodyMode = .leicaMain
            }
        }
        if let modeRaw = items["mode"], let m = ShootingMode(rawValue: modeRaw) {
            if m == .leicaInstantM9 {
                selectedPreset = .leicaM9
                watermarkStyle = .leicaInstantM9
            } else if m == .leicaSticker {
                watermarkStyle = .leicaStickerFrame
            }
            shootingMode = m
        }
        if let presetKey = items["preset"], let p = FilmPreset.fromKey(presetKey) {
            selectedPreset = p
            showBanner("已切换色彩：\(p.title)")
        } else if let modeRaw = items["mode"], let m = ShootingMode(rawValue: modeRaw) {
            showBanner("已切换：\(m.displayTitle)")
        }
        if let orientRaw = items["orientation"], let o = ShootingOrientationMode(rawValue: orientRaw) {
            orientationMode = o
        }
    }

    // MARK: - First-Launch Icon Setup & App Icons

    func completeInitialIconSetup() {
        hasCompletedInitialIconSetup = true
    }

    func setAppIcon(_ option: AppIconOption) {
        guard UIApplication.shared.supportsAlternateIcons else {
            showBanner("当前设备不支持更换应用图标")
            return
        }
        UIApplication.shared.setAlternateIconName(option.alternateIconName) { [weak self] error in
            DispatchQueue.main.async {
                if let error = error {
                    self?.showBanner("图标切换失败：\(error.localizedDescription)")
                } else {
                    self?.activeIcon = option
                    SoundAndHapticsManager.shared.notifySuccess()
                    self?.showBanner("已切换图标：\(option.title)")
                }
            }
        }
    }

    // MARK: - Quick Toggles

    func cycleApertureStop() {
        SoundAndHapticsManager.shared.tick()
        apertureStop = apertureStop.next()
        showBanner("光圈星芒：\(apertureStop.label)" + (apertureStop.rays > 0 ? "（\(apertureStop.rays) 道）" : ""))
    }

    func cycleFlashMode() {
        SoundAndHapticsManager.shared.tick()
        switch flashMode {
        case .off: flashMode = .auto; showBanner("闪光灯：自动")
        case .auto: flashMode = .on; showBanner("闪光灯：开启")
        default: flashMode = .off; showBanner("闪光灯：关闭")
        }
    }

    func cycleTimer() {
        SoundAndHapticsManager.shared.tick()
        selfTimer = selfTimer.next()
        showBanner("倒计时快门：\(selfTimer.label)")
    }

    // MARK: - Lens Switching & Front Toggle

    func selectLens(_ lens: LensOption) {
        SoundAndHapticsManager.shared.tick()
        DispatchQueue.main.async {
            self.isSwitchingLens = true
            self.activeLens = lens
            self.isUsingFrontCamera = (lens.position == .front)
        }

        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard let newDevice = AVCaptureDevice.default(lens.deviceType, for: .video, position: lens.position) else {
                DispatchQueue.main.async { self.isSwitchingLens = false }
                return
            }

            if self.currentDevice?.uniqueID != newDevice.uniqueID {
                self.session.beginConfiguration()
                if let oldInput = self.currentInput { self.session.removeInput(oldInput) }
                if let newInput = try? AVCaptureDeviceInput(device: newDevice), self.session.canAddInput(newInput) {
                    self.session.addInput(newInput)
                    self.currentInput = newInput
                    self.currentDevice = newDevice
                }
                if let conn = self.videoOutput.connection(with: .video), conn.isVideoOrientationSupported {
                    conn.videoOrientation = self.activeVideoOrientation
                    if conn.isVideoMirroringSupported { conn.isVideoMirrored = (lens.position == .front) }
                }
                if let photoConn = self.photoOutput.connection(with: .video), photoConn.isVideoOrientationSupported {
                    photoConn.videoOrientation = self.activeVideoOrientation
                    if photoConn.isVideoMirroringSupported { photoConn.isVideoMirrored = (lens.position == .front) }
                }
                self.session.commitConfiguration()
                self.syncDeviceCapabilities(newDevice)
            }

            do {
                try newDevice.lockForConfiguration()
                let maxZoom = min(newDevice.maxAvailableVideoZoomFactor, 20.0)
                let clamped = min(max(lens.zoomFactor, newDevice.minAvailableVideoZoomFactor), maxZoom)
                newDevice.videoZoomFactor = clamped
                newDevice.unlockForConfiguration()
            } catch {}

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                self.isSwitchingLens = false
            }
        }
    }

    func toggleFrontBackCamera() {
        if isUsingFrontCamera {
            if let wide = availableLenses.first(where: { $0.id == "1x" }) ?? availableLenses.first {
                selectLens(wide)
            }
        } else {
            let front = LensOption(id: "front", label: "前置", focalLengthMM: 23, deviceType: .builtInWideAngleCamera, zoomFactor: 1.0, position: .front)
            selectLens(front)
        }
    }

    func handlePinchZoom(scale: CGFloat, began: Bool) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            if began {
                self.pinchBaseZoom = device.videoZoomFactor
                return
            }
            let target = min(max(self.pinchBaseZoom * scale, device.minAvailableVideoZoomFactor), min(device.maxAvailableVideoZoomFactor, 10.0))
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = target
                device.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - Manual Controls

    func setExposureBias(_ bias: Float) {
        evBias = bias
        sessionQueue.async { [weak self] in
            guard let device = self?.currentDevice else { return }
            let clamped = min(max(bias, device.minExposureTargetBias), device.maxExposureTargetBias)
            do {
                try device.lockForConfiguration()
                if device.exposureMode != .continuousAutoExposure { device.exposureMode = .continuousAutoExposure }
                device.setExposureTargetBias(clamped, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func setManualISOAndShutter(iso: Float, shutter: Double) {
        isAutoExposure = false
        isoValue = iso
        shutterSeconds = shutter
        sessionQueue.async { [weak self] in
            guard let device = self?.currentDevice else { return }
            let clampedISO = min(max(iso, device.activeFormat.minISO), device.activeFormat.maxISO)
            let clampedDur = min(max(shutter, CMTimeGetSeconds(device.activeFormat.minExposureDuration)), CMTimeGetSeconds(device.activeFormat.maxExposureDuration))
            do {
                try device.lockForConfiguration()
                device.setExposureModeCustom(duration: CMTimeMakeWithSeconds(clampedDur, preferredTimescale: 1_000_000), iso: clampedISO, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func resetAutoExposure() {
        isAutoExposure = true
        evBias = 0.0
        sessionQueue.async { [weak self] in
            guard let device = self?.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
                device.setExposureTargetBias(0.0, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func setManualWhiteBalance(kelvin: Float) {
        isAutoWB = false
        kelvinWB = kelvin
        sessionQueue.async { [weak self] in
            guard let device = self?.currentDevice else { return }
            var gains = device.deviceWhiteBalanceGains(for: .init(temperature: kelvin, tint: 0.0))
            let maxG = device.maxWhiteBalanceGain
            gains.redGain = min(max(gains.redGain, 1.0), maxG)
            gains.greenGain = min(max(gains.greenGain, 1.0), maxG)
            gains.blueGain = min(max(gains.blueGain, 1.0), maxG)
            do {
                try device.lockForConfiguration()
                device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func resetAutoWB() {
        isAutoWB = true
        sessionQueue.async { [weak self] in
            guard let device = self?.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func setManualFocus(_ position: Float) {
        isAutoFocus = false
        focusPosition = position
        sessionQueue.async { [weak self] in
            guard let device = self?.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.locked) { device.setFocusModeLocked(lensPosition: min(max(position, 0.0), 1.0), completionHandler: nil) }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func resetAutoFocus() {
        isAutoFocus = true
        sessionQueue.async { [weak self] in
            guard let device = self?.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func focusAt(normalizedPoint: CGPoint) {
        isAutoFocus = true
        SoundAndHapticsManager.shared.playFocusLock()
        let nx = min(max(normalizedPoint.x, 0.0), 1.0)
        let ny = min(max(normalizedPoint.y, 0.0), 1.0)
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            let sensorPoint: CGPoint
            if self.isUsingFrontCamera {
                switch self.activeVideoOrientation {
                case .landscapeRight: sensorPoint = CGPoint(x: 1.0 - nx, y: ny)
                case .landscapeLeft: sensorPoint = CGPoint(x: nx, y: 1.0 - ny)
                case .portraitUpsideDown: sensorPoint = CGPoint(x: 1.0 - ny, y: 1.0 - nx)
                default: sensorPoint = CGPoint(x: ny, y: nx)
                }
            } else {
                switch self.activeVideoOrientation {
                case .landscapeRight: sensorPoint = CGPoint(x: nx, y: ny)
                case .landscapeLeft: sensorPoint = CGPoint(x: 1.0 - nx, y: 1.0 - ny)
                case .portraitUpsideDown: sensorPoint = CGPoint(x: 1.0 - ny, y: nx)
                default: sensorPoint = CGPoint(x: ny, y: 1.0 - nx)
                }
            }
            let clampedPoint = CGPoint(
                x: min(max(sensorPoint.x, 0.0), 1.0),
                y: min(max(sensorPoint.y, 0.0), 1.0)
            )
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = clampedPoint
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported, self.isAutoExposure {
                    device.exposurePointOfInterest = clampedPoint
                    device.exposureMode = .autoExpose
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - 3D LUT Management

    func importCubeLUTs(urls: [URL]) {
        let limited = Array(urls.prefix(CubeLUTParser.maxBatchImport))
        var loadedCount = 0
        var lastPreset: FilmPreset?

        for url in limited {
            do {
                let (filename, parsed) = try CubeLUTParser.importAndPersist(from: url)
                let _ = try? pipeline.preloadLUT(filename: filename)
                let preset = FilmPreset.customLUT(name: parsed.name, filename: filename)
                if !customPresets.contains(preset) {
                    customPresets.append(preset)
                }
                lastPreset = preset
                loadedCount += 1
            } catch {
                showBanner("LUT 导入失败：\(error.localizedDescription)")
            }
        }
        if loadedCount > 0 {
            if let lastPreset { selectedPreset = lastPreset }
            SoundAndHapticsManager.shared.notifySuccess()
            showBanner("已导入 \(loadedCount) 个 3D LUT")
        }
    }

    func deleteCustomLUT(_ preset: FilmPreset) {
        if case .customLUT(_, let filename) = preset {
            CubeLUTParser.deletePersisted(filename: filename)
            pipeline.evictLUT(filename: filename)
            customPresets.removeAll { $0 == preset }
            if selectedPreset == preset {
                selectedPreset = brandSystem == .leica ? leicaColorLook.linkedPreset : .hassleCinema
            }
            showBanner("已删除自定义 LUT")
        }
    }

    // MARK: - Shutter Trigger & Countdown

    func triggerShutter() {
        if isRecordingPano {
            finishXPANPanorama()
            return
        }
        if isRecordingNightArt {
            finishNightArtEarly()
            return
        }
        guard !isCapturing, !isRecordingLiveClip else { return }

        if selfTimer != .off && countdownRemaining == 0 {
            startCountdown(seconds: selfTimer.rawValue)
            return
        }
        executeCapture()
    }

    private func startCountdown(seconds: Int) {
        countdownRemaining = seconds
        SoundAndHapticsManager.shared.playTimerTick()
        scheduleCountdownStep(remaining: seconds - 1)
    }

    private func scheduleCountdownStep(remaining: Int) {
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if remaining > 0 {
                self.countdownRemaining = remaining
                SoundAndHapticsManager.shared.playTimerTick()
                self.scheduleCountdownStep(remaining: remaining - 1)
            } else {
                self.countdownRemaining = 0
                self.executeCapture()
            }
        }
        timerTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: task)
    }

    private func cancelTimer() {
        timerTask?.cancel()
        timerTask = nil
        countdownRemaining = 0
    }

    func cancelDoubleExposure() {
        firstExposureImage = nil
        isAwaitingSecondExposure = false
        showBanner("已取消双重曝光")
    }

    private func executeCapture() {
        SoundAndHapticsManager.shared.playShutter(
            brand: brandSystem,
            bodyMode: bodyMode,
            leicaStyle: leicaShutterSound
        )

        if bodyMode == .xpan {
            showNegativeFlash = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.085) { [weak self] in
                self?.showNegativeFlash = false
            }
        }

        switch shootingMode {
        case .nightArt:
            beginNightArtCapture()
        case .xpanPano:
            beginXPANPanorama()
        case .liveArt:
            beginLiveArtCapture()
        default:
            captureStillPhoto()
        }
    }

    private func makeMeta(width: Int = 0, height: Int = 0, isM9Enhanced: Bool = false) -> CapturedPhotoMeta {
        CapturedPhotoMeta(
            brandSystem: brandSystem,
            bodyMode: bodyMode,
            x2dAspect: x2dAspect,
            leicaAspect: leicaAspect,
            shootingMode: shootingMode,
            focalLengthMM: effectiveFocalLengthMM,
            aperture: shootingMode == .leicaPortrait ? leicaPortraitLens.recommendedFStop : currentAperture,
            simulatedApertureLabel: apertureStop.shortLabel,
            shutterSeconds: currentShutter,
            iso: currentISO,
            presetName: selectedPreset.title,
            presetKey: selectedPreset.id,
            isAIHDR: aiHDREnabled,
            deviceIdentityName: resolvedDeviceName,
            deviceMake: resolvedDeviceMake,
            resolutionModeLabel: leicaResolution.rawValue,
            leicaColorLookLabel: leicaColorLook.title,
            portraitLensLabel: leicaPortraitLens.title,
            isPortraitBokehEligible: shootingMode == .leicaPortrait,
            isM9Enhanced: isM9Enhanced || shootingMode == .leicaInstantM9,
            stickerTemplate: leicaStickerTemplate,
            timestamp: Date(),
            width: width,
            height: height
        )
    }

    private func captureStillPhoto() {
        isCapturing = true
        rawTempData = nil
        processedTempData = nil
        pendingMeta = makeMeta(isM9Enhanced: shootingMode == .leicaInstantM9)

        if shootingMode == .hq || shootingMode == .hqRaw {
            hqFramesBuffer.removeAll()
            isCollectingHQ = true
        }

        sessionQueue.async { [weak self] in
            guard let self else { return }
            let captureOrientation: AVCaptureVideoOrientation
            if self.isLandscapePreview {
                captureOrientation = self.activeVideoOrientation
            } else if self.orientationMode == .portrait {
                captureOrientation = .portrait
            } else {
                captureOrientation = self.physicalOrientation
            }
            if let photoConn = self.photoOutput.connection(with: .video), photoConn.isVideoOrientationSupported {
                photoConn.videoOrientation = captureOrientation
                if photoConn.isVideoMirroringSupported {
                    photoConn.isVideoMirrored = self.isUsingFrontCamera
                }
            }
            self.pendingCaptureIsLandscape = (captureOrientation == .landscapeLeft || captureOrientation == .landscapeRight)

            let settings: AVCapturePhotoSettings
            if self.shootingMode == .hqRaw,
               self.photoOutput.isAppleProRAWSupported,
               let rawFormat = self.photoOutput.availableRawPhotoPixelFormatTypes.first {
                settings = AVCapturePhotoSettings(
                    rawPixelFormatType: rawFormat,
                    processedFormat: [AVVideoCodecKey: AVVideoCodecType.jpeg]
                )
            } else if self.photoOutput.availablePhotoCodecTypes.contains(.jpeg) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            } else {
                settings = AVCapturePhotoSettings()
            }

            if self.currentDevice?.hasFlash == true {
                settings.flashMode = self.flashMode
            }
            settings.isHighResolutionPhotoEnabled = (self.shootingMode != .fast)
            if self.shootingMode == .fast {
                settings.photoQualityPrioritization = .speed
            } else {
                settings.photoQualityPrioritization = .quality
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    // MARK: - Night ART

    private func beginNightArtCapture() {
        nightArtAccum = nil
        nightArtFrameCount = 0
        nightArtProgress = 0.0
        isRecordingNightArt = true
        isCapturing = true
        showBanner("夜景 ART 采集中… 再次点击快门提前成片")
    }

    private func finishNightArtEarly() {
        guard isRecordingNightArt else { return }
        isRecordingNightArt = false
        let captured = nightArtAccum
        nightArtAccum = nil
        let meta = makeMeta()

        guard let rawAccum = captured else {
            isCapturing = false
            return
        }
        workQueue.async { [weak self] in
            guard let self else { return }
            let hdr = self.pipeline.applyLunaAIHDR(to: rawAccum, enabled: self.aiHDREnabled, isPreview: false)
            let styled = self.pipeline.applyPreset(self.selectedPreset, intensity: self.presetIntensity, to: hdr)
            self.finalizeAndSave(ciImage: styled, meta: meta, rawData: nil, videoURL: nil)
            DispatchQueue.main.async {
                self.isCapturing = false
                self.nightArtProgress = 0
            }
        }
    }

    // MARK: - XPAN Panorama

    private func beginXPANPanorama() {
        panoFrames.removeAll()
        lastPanoCaptureTime = 0
        panoFrameCount = 0
        isRecordingPano = true
        showBanner("XPAN 扫拍中：缓慢水平移动，再按快门合成")
    }

    private func finishXPANPanorama() {
        guard isRecordingPano else { return }
        isRecordingPano = false
        let frames = panoFrames
        panoFrames.removeAll()
        isCapturing = true
        let meta = makeMeta()

        workQueue.async { [weak self] in
            guard let self else { return }
            defer { DispatchQueue.main.async { self.isCapturing = false; self.panoFrameCount = 0 } }
            guard let stitched = self.pipeline.stitchXPANPanorama(frames: frames) else {
                self.showBanner("全景合成失败，请重试")
                return
            }
            let updatedMeta = CapturedPhotoMeta(
                brandSystem: meta.brandSystem, bodyMode: .xpan, x2dAspect: meta.x2dAspect, leicaAspect: meta.leicaAspect,
                shootingMode: .xpanPano, focalLengthMM: meta.focalLengthMM, aperture: meta.aperture,
                simulatedApertureLabel: meta.simulatedApertureLabel, shutterSeconds: meta.shutterSeconds,
                iso: meta.iso, presetName: meta.presetName, presetKey: meta.presetKey, isAIHDR: meta.isAIHDR,
                deviceIdentityName: meta.deviceIdentityName, deviceMake: meta.deviceMake,
                resolutionModeLabel: meta.resolutionModeLabel, leicaColorLookLabel: meta.leicaColorLookLabel,
                portraitLensLabel: meta.portraitLensLabel, isPortraitBokehEligible: false, isM9Enhanced: false,
                stickerTemplate: meta.stickerTemplate, timestamp: meta.timestamp,
                width: Int(stitched.size.width), height: Int(stitched.size.height)
            )
            let framed = self.pipeline.applyWatermark(to: stitched, style: self.watermarkStyle, meta: updatedMeta)
            let jpegData = self.pipeline.jpegDataWithEXIF(image: framed, meta: updatedMeta)
            DispatchQueue.main.async {
                self.lastCapturedBaseImage = stitched
                self.lastCapturedImage = framed
                self.lastCapturedMeta = updatedMeta
            }
            SharedStore.shared.saveLastCapture(image: stitched, meta: updatedMeta)
            self.persistCapturedMedia(
                finalJPEGData: jpegData, finalImage: framed, baseImage: stitched,
                meta: updatedMeta, watermarkStyle: self.watermarkStyle, rawData: nil, videoURL: nil
            )
        }
    }

    // MARK: - Live Art 3-Second Video

    private func beginLiveArtCapture() {
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("live_art_\(UUID().uuidString).mov")
        try? FileManager.default.removeItem(at: outURL)

        let targetRatio: CGFloat
        switch bodyMode {
        case .xpan: targetRatio = 65.0 / 24.0
        case .x2d: targetRatio = x2dAspect.aspectRatio(isLandscape: isLandscapePreview)
        case .leicaRearCard: targetRatio = isLandscapePreview ? (16.0 / 10.0) : (10.0 / 16.0)
        case .leicaMain: targetRatio = leicaAspect.outputAspectRatio(isLandscape: isLandscapePreview)
        }

        let width: Int
        let height: Int
        if isLandscapePreview {
            let computedH = max(360, min(1280, Int(round(1280.0 / max(targetRatio, 0.25) / 2.0)) * 2))
            if abs(targetRatio - 1.0) < 0.01 {
                width = 960
                height = 960
            } else {
                width = 1280
                height = computedH
            }
        } else {
            width = 720
            height = max(280, min(1280, Int(round(720.0 / max(targetRatio, 0.25) / 2.0)) * 2))
        }
        liveClipSize = CGSize(width: width, height: height)

        guard let writer = try? AVAssetWriter(outputURL: outURL, fileType: .mov) else {
            captureStillPhoto()
            return
        }
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        if writer.canAdd(input) { writer.add(input) }
        writer.startWriting()

        assetWriter = writer
        writerInput = input
        writerAdaptor = adaptor
        liveClipURL = outURL
        liveClipStartTime = nil
        liveClipTargetFinish = CFAbsoluteTimeGetCurrent() + 3.0
        pendingLiveBaseImage = nil
        pendingLiveMeta = makeMeta()
        isRecordingLiveClip = true
        isCapturing = true
        showBanner("Live Art 3s 录制中…")
    }

    private func appendLiveArtFrame(_ ciFrame: CIImage, pts: CMTime) {
        guard isRecordingLiveClip,
              let writer = assetWriter,
              let input = writerInput,
              let adaptor = writerAdaptor,
              let pool = adaptor.pixelBufferPool else { return }

        if liveClipStartTime == nil {
            liveClipStartTime = pts
            writer.startSession(atSourceTime: pts)
            pendingLiveBaseImage = pipeline.renderUIImage(from: ciFrame)
        }
        if input.isReadyForMoreMediaData {
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            if let pixelBuffer = pb {
                let targetSize = liveClipSize
                let sx = targetSize.width / max(ciFrame.extent.width, 1)
                let sy = targetSize.height / max(ciFrame.extent.height, 1)
                let fit = min(sx, sy)
                let scaledW = ciFrame.extent.width * fit
                let scaledH = ciFrame.extent.height * fit
                let offsetX = (targetSize.width - scaledW) / 2.0
                let offsetY = (targetSize.height - scaledH) / 2.0
                let scaled = ciFrame
                    .transformed(by: CGAffineTransform(translationX: -ciFrame.extent.minX, y: -ciFrame.extent.minY))
                    .transformed(by: CGAffineTransform(scaleX: fit, y: fit))
                    .transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY))
                pipeline.ciContext.render(scaled, to: pixelBuffer)
                adaptor.append(pixelBuffer, withPresentationTime: pts)
            }
        }
        if CFAbsoluteTimeGetCurrent() >= liveClipTargetFinish {
            finishLiveArtCapture()
        }
    }

    private func finishLiveArtCapture() {
        guard isRecordingLiveClip else { return }
        isRecordingLiveClip = false
        let writer = assetWriter
        let input = writerInput
        let outURL = liveClipURL
        let baseImg = pendingLiveBaseImage
        let meta = pendingLiveMeta ?? makeMeta()
        assetWriter = nil; writerInput = nil; writerAdaptor = nil

        input?.markAsFinished()
        writer?.finishWriting { [weak self] in
            guard let self else { return }
            if let base = baseImg, let outURL = outURL {
                let updatedMeta = CapturedPhotoMeta(
                    brandSystem: meta.brandSystem, bodyMode: meta.bodyMode, x2dAspect: meta.x2dAspect, leicaAspect: meta.leicaAspect,
                    shootingMode: .liveArt, focalLengthMM: meta.focalLengthMM, aperture: meta.aperture,
                    simulatedApertureLabel: meta.simulatedApertureLabel, shutterSeconds: meta.shutterSeconds,
                    iso: meta.iso, presetName: meta.presetName, presetKey: meta.presetKey, isAIHDR: meta.isAIHDR,
                    deviceIdentityName: meta.deviceIdentityName, deviceMake: meta.deviceMake,
                    resolutionModeLabel: meta.resolutionModeLabel, leicaColorLookLabel: meta.leicaColorLookLabel,
                    portraitLensLabel: meta.portraitLensLabel, isPortraitBokehEligible: false, isM9Enhanced: false,
                    stickerTemplate: meta.stickerTemplate, timestamp: meta.timestamp,
                    width: Int(base.size.width), height: Int(base.size.height)
                )
                let framed = self.pipeline.applyWatermark(to: base, style: self.watermarkStyle, meta: updatedMeta)
                let jpegData = self.pipeline.jpegDataWithEXIF(image: framed, meta: updatedMeta)
                DispatchQueue.main.async {
                    self.lastCapturedBaseImage = base
                    self.lastCapturedImage = framed
                    self.lastCapturedVideoURL = outURL
                    self.lastCapturedMeta = updatedMeta
                    self.isCapturing = false
                }
                SharedStore.shared.saveLastCapture(image: base, meta: updatedMeta)
                self.persistCapturedMedia(
                    finalJPEGData: jpegData, finalImage: framed, baseImage: base,
                    meta: updatedMeta, watermarkStyle: self.watermarkStyle, rawData: nil, videoURL: outURL
                )
            } else {
                DispatchQueue.main.async { self.isCapturing = false }
            }
        }
    }

    // MARK: - Finalize & Save

    private func finalizeAndSave(ciImage: CIImage, meta: CapturedPhotoMeta, rawData: Data?, videoURL: URL?) {
        guard let baseImage = pipeline.renderUIImage(from: ciImage) else { return }
        let updatedMeta = CapturedPhotoMeta(
            brandSystem: meta.brandSystem, bodyMode: meta.bodyMode, x2dAspect: meta.x2dAspect, leicaAspect: meta.leicaAspect,
            shootingMode: meta.shootingMode, focalLengthMM: meta.focalLengthMM, aperture: meta.aperture,
            simulatedApertureLabel: meta.simulatedApertureLabel, shutterSeconds: meta.shutterSeconds,
            iso: meta.iso, presetName: meta.presetName, presetKey: meta.presetKey, isAIHDR: meta.isAIHDR,
            deviceIdentityName: meta.deviceIdentityName, deviceMake: meta.deviceMake,
            resolutionModeLabel: meta.resolutionModeLabel, leicaColorLookLabel: meta.leicaColorLookLabel,
            portraitLensLabel: meta.portraitLensLabel, isPortraitBokehEligible: meta.isPortraitBokehEligible,
            isM9Enhanced: meta.isM9Enhanced, stickerTemplate: meta.stickerTemplate,
            timestamp: meta.timestamp, width: Int(baseImage.size.width), height: Int(baseImage.size.height)
        )
        let activeFrame: WatermarkStyle
        if meta.shootingMode == .leicaSticker && watermarkStyle == .none {
            activeFrame = .leicaStickerFrame
        } else if meta.shootingMode == .leicaInstantM9 && watermarkStyle == .none {
            activeFrame = .leicaInstantM9
        } else {
            activeFrame = watermarkStyle
        }

        let finalImage = pipeline.applyWatermark(to: baseImage, style: activeFrame, meta: updatedMeta)
        let jpegData = pipeline.jpegDataWithEXIF(image: finalImage, meta: updatedMeta)

        DispatchQueue.main.async {
            self.lastCapturedBaseImage = baseImage
            self.lastCapturedImage = finalImage
            self.lastCapturedVideoURL = videoURL
            self.lastCapturedMeta = updatedMeta
        }
        SharedStore.shared.saveLastCapture(image: baseImage, meta: updatedMeta)
        persistCapturedMedia(
            finalJPEGData: jpegData, finalImage: finalImage, baseImage: baseImage,
            meta: updatedMeta, watermarkStyle: activeFrame, rawData: rawData, videoURL: videoURL
        )
    }

    func reloadInAppPhotos() {
        let records = AppPhotoStore.shared.loadRecords()
        if Thread.isMainThread { inAppPhotos = records }
        else { DispatchQueue.main.async { self.inAppPhotos = records } }
    }

    func refreshLatestThumbnailForCurrentStorage() {
        if photoStorageLocation == .inApp {
            let thumb = inAppPhotos.first.flatMap { AppPhotoStore.shared.loadThumbnail(for: $0) }
            if Thread.isMainThread { lastCapturedImage = thumb }
            else { DispatchQueue.main.async { self.lastCapturedImage = thumb } }
        } else {
            systemPhotoLibrary.fetchLatestThumbnail { [weak self] image in
                guard let self, self.photoStorageLocation == .systemAlbum else { return }
                if let image = image { self.lastCapturedImage = image }
            }
        }
    }

    func deleteInAppPhotos(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let updated = AppPhotoStore.shared.delete(ids: ids)
        DispatchQueue.main.async {
            self.inAppPhotos = updated
            if let first = updated.first {
                self.lastCapturedImage = AppPhotoStore.shared.loadThumbnail(for: first)
                self.lastCapturedBaseImage = AppPhotoStore.shared.loadBaseImage(for: first)
                self.lastCapturedMeta = first.meta
                self.lastCapturedVideoURL = AppPhotoStore.shared.videoURL(for: first)
            } else {
                self.lastCapturedImage = nil
                self.lastCapturedBaseImage = nil
                self.lastCapturedMeta = nil
                self.lastCapturedVideoURL = nil
            }
            SoundAndHapticsManager.shared.tick()
            self.showBanner("已删除 \(ids.count) 张照片")
        }
    }

    func exportInAppPhotoToSystemAlbum(_ record: StoredPhotoRecord) {
        workQueue.async { [weak self] in
            guard let self else { return }
            guard let fullImage = AppPhotoStore.shared.loadFullImage(for: record) else {
                DispatchQueue.main.async { self.showBanner("读取 App 内照片失败") }
                return
            }
            let rawData = AppPhotoStore.shared.rawData(for: record)
            let videoURL = AppPhotoStore.shared.videoURL(for: record)
            let jpeg = self.pipeline.jpegDataWithEXIF(image: fullImage, meta: record.meta)
            self.saveToPhotoLibrary(jpegData: jpeg, image: fullImage, rawData: rawData, videoURL: videoURL)
        }
    }

    private func persistCapturedMedia(
        finalJPEGData: Data?,
        finalImage: UIImage,
        baseImage: UIImage,
        meta: CapturedPhotoMeta,
        watermarkStyle: WatermarkStyle,
        rawData: Data?,
        videoURL: URL?
    ) {
        if photoStorageLocation == .inApp {
            let saved = AppPhotoStore.shared.savePhoto(
                finalJPEGData: finalJPEGData,
                finalImage: finalImage,
                baseImage: baseImage,
                meta: meta,
                watermarkStyle: watermarkStyle,
                rawData: rawData,
                videoURL: videoURL
            )
            let updatedRecords = AppPhotoStore.shared.loadRecords()
            DispatchQueue.main.async {
                self.inAppPhotos = updatedRecords
                if let saved = saved {
                    if let persistentVideo = AppPhotoStore.shared.videoURL(for: saved) {
                        self.lastCapturedVideoURL = persistentVideo
                    }
                    SoundAndHapticsManager.shared.notifySuccess()
                    if rawData != nil { self.showBanner("已保存 RAW + 成品图至 App 内") }
                    else if videoURL != nil { self.showBanner("已保存 Live Art 至 App 内") }
                    else { self.showBanner("已保存至 App 内相册") }
                } else {
                    self.showBanner("保存至 App 内失败")
                }
            }
        } else {
            saveToPhotoLibrary(jpegData: finalJPEGData, image: finalImage, rawData: rawData, videoURL: videoURL)
        }
    }

    func saveReFramedCopy(
        _ image: UIImage,
        baseImage: UIImage? = nil,
        meta: CapturedPhotoMeta? = nil,
        watermarkStyle: WatermarkStyle? = nil
    ) {
        let resolvedMeta = meta ?? makeMeta(width: Int(image.size.width), height: Int(image.size.height))
        let resolvedBase = baseImage ?? image
        let resolvedStyle = watermarkStyle ?? self.watermarkStyle
        workQueue.async { [weak self] in
            guard let self else { return }
            let jpeg = self.pipeline.jpegDataWithEXIF(image: image, meta: resolvedMeta)
            self.persistCapturedMedia(
                finalJPEGData: jpeg,
                finalImage: image,
                baseImage: resolvedBase,
                meta: resolvedMeta,
                watermarkStyle: resolvedStyle,
                rawData: nil,
                videoURL: nil
            )
        }
    }

    private func saveToPhotoLibrary(jpegData: Data?, image: UIImage, rawData: Data?, videoURL: URL?) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { self?.showBanner("未授予相册权限，无法保存至本机相册") }
                return
            }
            guard let data = jpegData ?? image.jpegData(compressionQuality: 0.96) else { return }
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
                if let rawData = rawData {
                    let opts = PHAssetResourceCreationOptions()
                    opts.shouldMoveFile = false
                    request.addResource(with: .alternatePhoto, data: rawData, options: opts)
                }
                if let videoURL = videoURL {
                    let opts = PHAssetResourceCreationOptions()
                    opts.shouldMoveFile = false
                    request.addResource(with: .pairedVideo, fileURL: videoURL, options: opts)
                }
            }) { [weak self] success, error in
                DispatchQueue.main.async {
                    if success {
                        SoundAndHapticsManager.shared.notifySuccess()
                        self?.systemPhotoLibrary.reloadAssets()
                        if rawData != nil { self?.showBanner("已保存 RAW + 成品图至本机相册") }
                        else if videoURL != nil { self?.showBanner("已保存 Live Art 至本机相册") }
                        else { self?.showBanner("已保存至本机相册") }
                    } else {
                        if let videoURL = videoURL {
                            self?.saveImageAndStandaloneVideo(jpegData: data, videoURL: videoURL)
                        } else {
                            self?.showBanner("保存失败：\(error?.localizedDescription ?? "未知错误")")
                        }
                    }
                }
            }
        }
    }

    private func saveImageAndStandaloneVideo(jpegData: Data, videoURL: URL) {
        PHPhotoLibrary.shared().performChanges({
            let imgReq = PHAssetCreationRequest.forAsset()
            imgReq.addResource(with: .photo, data: jpegData, options: nil)
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: videoURL)
        }) { [weak self] ok, _ in
            DispatchQueue.main.async {
                self?.showBanner(ok ? "已保存成品图 + 3s 动态视频" : "相册保存失败")
            }
        }
    }

    func showBanner(_ text: String) {
        DispatchQueue.main.async {
            self.statusBanner = text
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
                if self?.statusBanner == text { self?.statusBanner = nil }
            }
        }
    }
}

// MARK: - Live Video Frame Delegate

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        if let device = currentDevice {
            let isoNow = Int(round(device.iso))
            let shutterNow = CMTimeGetSeconds(device.exposureDuration)
            if abs(isoNow - currentISO) > 6 || abs(shutterNow - currentShutter) > 0.0025 {
                DispatchQueue.main.async {
                    self.currentISO = isoNow
                    self.currentShutter = shutterNow
                }
            }
        }

        let rawCI = CIImage(cvPixelBuffer: pixelBuffer)
        let cropped = pipeline.crop(
            rawCI,
            bodyMode: bodyMode,
            x2dAspect: x2dAspect,
            leicaAspect: leicaAspect,
            isLandscape: isLandscapePreview
        )

        if framingAssistant.isEnabled && brandSystem == .hasselblad {
            let approxBrightness = max(0.05, min(0.95, 1.0 / (1.0 + Double(currentISO) * currentShutter * 6.0)))
            framingAssistant.analyze(ciImage: cropped, brightnessHint: approxBrightness)
        }

        if isCollectingHQ && hqFramesBuffer.count < 4 {
            hqFramesBuffer.append(cropped)
        }

        if isRecordingNightArt {
            nightArtAccum = pipeline.accumulateNightArt(
                base: nightArtAccum,
                newFrame: cropped,
                frameIndex: nightArtFrameCount,
                lightTrailMode: nightArtLightTrails
            )
            nightArtFrameCount += 1
            let progress = min(1.0, Double(nightArtFrameCount) / Double(nightArtTargetFrames))
            DispatchQueue.main.async { self.nightArtProgress = progress }
            if nightArtFrameCount >= nightArtTargetFrames {
                DispatchQueue.main.async { self.finishNightArtEarly() }
            }
        }

        if isRecordingPano {
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastPanoCaptureTime >= 0.28 && panoFrames.count < 14 {
                lastPanoCaptureTime = now
                let hdr = pipeline.applyLunaAIHDR(to: cropped, enabled: aiHDREnabled, isPreview: true)
                let styled = pipeline.applyPreset(selectedPreset, intensity: presetIntensity, to: hdr)
                panoFrames.append(styled)
                let count = panoFrames.count
                DispatchQueue.main.async { self.panoFrameCount = count }
                if count >= 14 {
                    DispatchQueue.main.async { self.finishXPANPanorama() }
                }
            }
        }

        var processed: CIImage
        if isRecordingNightArt, let accum = nightArtAccum {
            processed = pipeline.applyPreset(selectedPreset, intensity: presetIntensity, to: accum)
        } else {
            let hdr = pipeline.applyLunaAIHDR(to: cropped, enabled: aiHDREnabled, isPreview: true)
            let beautified = pipeline.applyBeauty(beautySettings, to: hdr, isPreview: true)
            let star = (brandSystem == .hasselblad)
                ? pipeline.applyApertureStarburst(to: beautified, stop: apertureStop, isPreview: true)
                : beautified
            processed = pipeline.applyPreset(selectedPreset, intensity: presetIntensity, to: star)
        }

        if isRecordingLiveClip {
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            appendLiveArtFrame(processed, pts: pts)
        }

        if isAwaitingSecondExposure, let first = firstExposureImage {
            processed = pipeline.blendDoubleExposure(base: first, overlay: processed, blend: doubleExposureBlend)
        }

        onPreviewFrame?(processed)
    }
}

// MARK: - Photo Capture Delegate

extension CameraEngine: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error = error {
            DispatchQueue.main.async {
                self.isCapturing = false
                self.showBanner("拍摄失败：\(error.localizedDescription)")
            }
            return
        }
        guard let data = photo.fileDataRepresentation() else { return }
        if photo.isRawPhoto {
            self.rawTempData = data
        } else {
            self.processedTempData = data
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        let collectedHQ = hqFramesBuffer
        hqFramesBuffer.removeAll()
        isCollectingHQ = false

        guard error == nil,
              let jpegData = processedTempData,
              let ciRaw = CIImage(data: jpegData, options: [.applyOrientationProperty: true]),
              let meta = pendingMeta else {
            DispatchQueue.main.async { self.isCapturing = false }
            return
        }

        let captureIsLandscape = pendingCaptureIsLandscape
        workQueue.async { [weak self] in
            guard let self else { return }
            defer { DispatchQueue.main.async { self.isCapturing = false } }

            var working = self.pipeline.crop(
                ciRaw,
                bodyMode: meta.bodyMode,
                x2dAspect: meta.x2dAspect,
                leicaAspect: meta.leicaAspect,
                isLandscape: captureIsLandscape
            )
            if (meta.shootingMode == .hq || meta.shootingMode == .hqRaw),
               collectedHQ.count > 1,
               let firstHQ = collectedHQ.first,
               (firstHQ.extent.width >= firstHQ.extent.height) == (working.extent.width >= working.extent.height),
               let blended = self.pipeline.blendMultiFrameHQ([working] + collectedHQ) {
                working = blended
            }

            let hdr = self.pipeline.applyLunaAIHDR(to: working, enabled: meta.isAIHDR, isPreview: false)
            let beautified = self.pipeline.applyBeauty(self.beautySettings, to: hdr, isPreview: false)
            let star = (meta.brandSystem == .hasselblad)
                ? self.pipeline.applyApertureStarburst(to: beautified, stop: self.apertureStop, isPreview: false)
                : beautified

            var styled: CIImage
            if meta.shootingMode == .leicaInstantM9 {
                styled = self.pipeline.applyLeicaM9InstantEnhanceCI(to: star)
            } else {
                styled = self.pipeline.applyPreset(self.selectedPreset, intensity: self.presetIntensity, to: star)
            }

            if meta.shootingMode == .leicaPortrait && self.leicaPortraitLens != .none {
                styled = self.pipeline.applyPortraitBokehCI(
                    to: styled,
                    apertureFStop: self.leicaPortraitLens.recommendedFStop,
                    lens: self.leicaPortraitLens,
                    isPreview: false
                )
            }

            if meta.brandSystem == .leica && self.leicaResolution == .mp50 {
                styled = self.pipeline.apply50MResolution(styled)
            } else if meta.shootingMode == .up {
                styled = self.pipeline.applySuperResolution(styled, bodyMode: meta.bodyMode, x2dAspect: meta.x2dAspect)
            }

            if meta.shootingMode == .doubleExposure {
                if self.firstExposureImage == nil {
                    DispatchQueue.main.async {
                        self.firstExposureImage = styled
                        self.isAwaitingSecondExposure = true
                        self.showBanner("第 1 张已锁定，请拍摄第 2 张合成")
                    }
                    return
                } else if let first = self.firstExposureImage {
                    let blended = self.pipeline.blendDoubleExposure(base: first, overlay: styled, blend: self.doubleExposureBlend)
                    DispatchQueue.main.async {
                        self.firstExposureImage = nil
                        self.isAwaitingSecondExposure = false
                    }
                    self.finalizeAndSave(ciImage: blended, meta: meta, rawData: nil, videoURL: nil)
                    return
                }
            }

            self.finalizeAndSave(ciImage: styled, meta: meta, rawData: self.rawTempData, videoURL: nil)
        }
    }
}
