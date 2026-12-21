import SwiftUI
import AVKit

/// Full-resolution photo editor & preview featuring:
/// - Live watermark switcher across all available Leica & Hassle/Noel frames
/// - Portrait Bokeh Refocus editor (f/1.4 - f/16 + Master Lens selector via Vision person segmentation)
/// - One-tap Leica Instant M9 CCD enhancement toggle
/// - Live Art 3s playback, full EXIF metadata card (displaying configured Device Identity & Make),
///   Save Copy, Export to System Album, ShareLink, and Delete.
struct PhotoPreviewSheet: View {
    @ObservedObject var engine: CameraEngine
    let initialImage: UIImage
    let baseImage: UIImage
    let videoURL: URL?
    let meta: CapturedPhotoMeta?
    let record: StoredPhotoRecord?
    let onDelete: (() -> Void)?
    let onExportToSystemAlbum: (() -> Void)?

    @State private var workingBaseImage: UIImage
    @State private var displayedImage: UIImage
    @State private var selectedFrame: WatermarkStyle
    @State private var showingVideo: Bool = false
    @State private var showDeleteConfirm: Bool = false

    // Post-capture Leica Instant M9 & Portrait Bokeh editors
    @State private var m9Enhanced: Bool = false
    @State private var showBokehEditor: Bool = false
    @State private var bokehFStop: Double = 2.0
    @State private var bokehLens: LeicaPortraitLens = .none
    @State private var isProcessingEdit: Bool = false

    @Environment(\.dismiss) private var dismiss

    private let leicaRed = Color(red: 0.886, green: 0.024, blue: 0.075)
    private let hassleOrange = Color(red: 1.0, green: 0.416, blue: 0.0)
    private let gold = Color(red: 0.96, green: 0.81, blue: 0.55)

    private var accent: Color {
        (meta?.brandSystem ?? engine.brandSystem) == .leica ? leicaRed : hassleOrange
    }

    init(
        engine: CameraEngine,
        initialImage: UIImage,
        baseImage: UIImage,
        videoURL: URL?,
        meta: CapturedPhotoMeta?,
        record: StoredPhotoRecord? = nil,
        onDelete: (() -> Void)? = nil,
        onExportToSystemAlbum: (() -> Void)? = nil
    ) {
        self.engine = engine
        self.initialImage = initialImage
        self.baseImage = baseImage
        self.videoURL = videoURL
        self.meta = meta
        self.record = record
        self.onDelete = onDelete
        self.onExportToSystemAlbum = onExportToSystemAlbum
        self._workingBaseImage = State(initialValue: baseImage)
        self._displayedImage = State(initialValue: initialImage)
        self._selectedFrame = State(initialValue: record?.watermarkStyle ?? engine.watermarkStyle)
        self._m9Enhanced = State(initialValue: meta?.isM9Enhanced ?? false)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                // Media canvas
                ZStack {
                    Color.black
                    if showingVideo, let url = videoURL {
                        VideoPlayer(player: AVPlayer(url: url))
                    } else {
                        Image(uiImage: displayedImage)
                            .resizable()
                            .scaledToFit()
                            .padding(6)
                    }
                    if isProcessingEdit {
                        Color.black.opacity(0.45)
                        VStack(spacing: 8) {
                            ProgressView().tint(gold).scaleEffect(1.3)
                            Text("光学重构中…").font(.caption.weight(.semibold)).foregroundColor(.white)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Quick Editor Toolbar (Live Art / Bokeh Refocus / M9 Instant Enhance)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if videoURL != nil {
                            Button { showingVideo.toggle() } label: {
                                Label(showingVideo ? "静态成片" : "播放动态 3s", systemImage: showingVideo ? "photo" : "livephoto.play")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(gold, in: Capsule())
                            }
                        }

                        Button {
                            SoundAndHapticsManager.shared.tick()
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showBokehEditor.toggle()
                            }
                        } label: {
                            Label("人像虚化编辑", systemImage: "camera.aperture")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(showBokehEditor ? .white : .white.opacity(0.88))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(showBokehEditor ? leicaRed : Color.white.opacity(0.12), in: Capsule())
                        }

                        Button {
                            toggleM9Enhance()
                        } label: {
                            Label(m9Enhanced ? "M9 一瞬已增强" : "徕卡一瞬 M9 增强", systemImage: "sparkles")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(m9Enhanced ? .black : gold)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(m9Enhanced ? gold : Color.white.opacity(0.12), in: Capsule())
                        }
                        .disabled(isProcessingEdit)
                    }
                }

                // Expandable Portrait Bokeh Refocus Editor
                if showBokehEditor {
                    VStack(spacing: 8) {
                        HStack {
                            Text("光圈虚化")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.white.opacity(0.8))
                            Slider(value: $bokehFStop, in: 1.4...16.0, step: 0.2)
                                .tint(leicaRed)
                            Text(String(format: "f/%.1f", bokehFStop))
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundColor(gold)
                                .frame(width: 40, alignment: .trailing)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(LeicaPortraitLens.allCases) { lens in
                                    let active = bokehLens == lens
                                    Button {
                                        bokehLens = lens
                                        bokehFStop = lens.recommendedFStop
                                    } label: {
                                        Text(lens.shortTitle)
                                            .font(.caption2.weight(active ? .bold : .medium))
                                            .foregroundColor(active ? .white : .white.opacity(0.75))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(active ? leicaRed : Color.white.opacity(0.08), in: Capsule())
                                    }
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            Button("还原原片") {
                                workingBaseImage = baseImage
                                m9Enhanced = false
                                refreshFramedPreview()
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.white.opacity(0.8))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12), in: Capsule())

                            Button("应用虚化") {
                                applyBokehEdit()
                            }
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .background(leicaRed, in: Capsule())
                            .disabled(isProcessingEdit)
                        }
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                }

                // Live Watermark Frame Switcher
                if let meta = meta {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("切换水印画框")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 4)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(WatermarkStyle.availableCases) { style in
                                    let active = selectedFrame == style
                                    Button {
                                        SoundAndHapticsManager.shared.tick()
                                        selectedFrame = style
                                        refreshFramedPreview()
                                    } label: {
                                        HStack(spacing: 4) {
                                            if style.isNoel { Image(systemName: "sparkles").font(.system(size: 9)) }
                                            if style.isLeica { Circle().fill(active ? Color.white : leicaRed).frame(width: 6, height: 6) }
                                            Text(style.title).font(.caption2.weight(active ? .bold : .medium))
                                        }
                                        .foregroundColor(active ? (style.isNoel ? .black : .white) : .white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(active ? (style.isNoel ? gold : (style.isLeica ? leicaRed : hassleOrange)) : Color.white.opacity(0.1), in: Capsule())
                                    }
                                }
                            }
                        }
                    }

                    // EXIF Card
                    VStack(spacing: 4) {
                        HStack {
                            Text(meta.brandSystem == .leica ? meta.deviceIdentityName : meta.bodyMode.rawValue)
                                .font(.caption.weight(.bold))
                                .foregroundColor(accent)
                            Text("· \(meta.shootingMode.shortBadge)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Spacer()
                            Text(meta.resolutionLabel)
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(gold)
                        }
                        HStack {
                            Text(meta.exifLine)
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(.white.opacity(0.85))
                            Spacer()
                            Text("\(meta.deviceMake) · \(meta.presetName)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }

                // Actions
                VStack(spacing: 9) {
                    HStack(spacing: 12) {
                        Button {
                            let updatedMeta = meta.map {
                                CapturedPhotoMeta(
                                    brandSystem: $0.brandSystem, bodyMode: $0.bodyMode, x2dAspect: $0.x2dAspect,
                                    leicaAspect: $0.leicaAspect, shootingMode: $0.shootingMode,
                                    focalLengthMM: $0.focalLengthMM, aperture: showBokehEditor ? bokehFStop : $0.aperture,
                                    simulatedApertureLabel: $0.simulatedApertureLabel, shutterSeconds: $0.shutterSeconds,
                                    iso: $0.iso, presetName: m9Enhanced ? "徕卡一瞬 M9" : $0.presetName,
                                    presetKey: m9Enhanced ? FilmPreset.leicaM9.id : $0.presetKey,
                                    isAIHDR: $0.isAIHDR, deviceIdentityName: $0.deviceIdentityName,
                                    deviceMake: $0.deviceMake, resolutionModeLabel: $0.resolutionModeLabel,
                                    leicaColorLookLabel: $0.leicaColorLookLabel,
                                    portraitLensLabel: bokehLens == .none ? $0.portraitLensLabel : bokehLens.title,
                                    isPortraitBokehEligible: $0.isPortraitBokehEligible, isM9Enhanced: m9Enhanced,
                                    stickerTemplate: $0.stickerTemplate, timestamp: $0.timestamp,
                                    width: Int(displayedImage.size.width), height: Int(displayedImage.size.height)
                                )
                            }
                            engine.saveReFramedCopy(
                                displayedImage,
                                baseImage: workingBaseImage,
                                meta: updatedMeta,
                                watermarkStyle: selectedFrame
                            )
                        } label: {
                            Label("保存新副本", systemImage: "square.and.arrow.down")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }

                        ShareLink(
                            item: Image(uiImage: displayedImage),
                            preview: SharePreview(AppEdition.current.appDisplayName, image: Image(uiImage: displayedImage))
                        ) {
                            Label("分享成片", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(accent, in: Capsule())
                        }
                    }

                    if let onExportToSystemAlbum = onExportToSystemAlbum {
                        Button(action: onExportToSystemAlbum) {
                            Label("存入本机相册（保留 EXIF）", systemImage: "photo.on.rectangle.angled")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(gold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.white.opacity(0.08), in: Capsule())
                        }
                    }
                }
            }
            .padding()
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("成片编辑与预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if onDelete != nil {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(role: .destructive) { showDeleteConfirm = true } label: {
                            Image(systemName: "trash").foregroundColor(.red)
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.foregroundColor(accent)
                }
            }
            .confirmationDialog("确定删除这张 App 内照片？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("删除照片", role: .destructive) {
                    onDelete?()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
    }

    private func refreshFramedPreview() {
        guard let meta else {
            displayedImage = workingBaseImage
            return
        }
        displayedImage = engine.pipeline.applyWatermark(to: workingBaseImage, style: selectedFrame, meta: meta)
    }

    private func applyBokehEdit() {
        isProcessingEdit = true
        let src = m9Enhanced ? engine.pipeline.applyLeicaM9InstantEnhance(to: baseImage) : baseImage
        let fStop = bokehFStop
        let lens = bokehLens
        DispatchQueue.global(qos: .userInitiated).async {
            let result = engine.pipeline.applyPortraitBokeh(to: src, apertureFStop: fStop, lens: lens)
            DispatchQueue.main.async {
                workingBaseImage = result
                refreshFramedPreview()
                isProcessingEdit = false
                SoundAndHapticsManager.shared.notifySuccess()
                engine.showBanner(String(format: "已应用人像虚化 f/%.1f · %@", fStop, lens.shortTitle))
            }
        }
    }

    private func toggleM9Enhance() {
        isProcessingEdit = true
        let nextState = !m9Enhanced
        DispatchQueue.global(qos: .userInitiated).async {
            let result = nextState ? engine.pipeline.applyLeicaM9InstantEnhance(to: baseImage) : baseImage
            DispatchQueue.main.async {
                m9Enhanced = nextState
                workingBaseImage = result
                if nextState { selectedFrame = .leicaInstantM9 }
                refreshFramedPreview()
                isProcessingEdit = false
                SoundAndHapticsManager.shared.tick()
                engine.showBanner(nextState ? "已启用徕卡一瞬 M9 CCD 增强" : "已恢复原片色彩")
            }
        }
    }
}
