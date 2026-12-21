import SwiftUI
import AVFoundation
import UIKit
import UniformTypeIdentifiers

struct CameraView: View {
    @ObservedObject var engine: CameraEngine
    let isOnboardingActive: Bool
    let triggerBootCeremony: () -> Void

    @StateObject private var motion = MotionLevelManager()
    @ObservedObject private var framing: FramingAssistantEngine

    @State private var selectedControl: ManualControlType? = nil
    @State private var showLUTImporter: Bool = false
    @State private var showGallerySheet: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var focusReticlePoint: CGPoint? = nil

    // Leica Magic-Wand Effects & Rear Dropdown Menu states
    @State private var showEffectsPanel: Bool = false
    @State private var showHasslePresetOverlay: Bool = false
    @State private var activeEffectTab: LeicaEffectTab = .filters
    @State private var showRearMenu: Bool = false
    @State private var showRearAspectSubmenu: Bool = false

    private let leicaRed = Color(red: 0.886, green: 0.024, blue: 0.075)
    private let hassleOrange = Color(red: 1.0, green: 0.416, blue: 0.0)
    private let gold = Color(red: 0.96, green: 0.81, blue: 0.55)

    private var accent: Color {
        engine.brandSystem == .leica ? leicaRed : hassleOrange
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? AppEdition.current.versionTag
    }

    init(engine: CameraEngine, isOnboardingActive: Bool = false, triggerBootCeremony: @escaping () -> Void) {
        self.engine = engine
        self.isOnboardingActive = isOnboardingActive
        self.triggerBootCeremony = triggerBootCeremony
        self._framing = ObservedObject(wrappedValue: engine.framingAssistant)
    }

    private var bodyBackground: Color {
        if engine.brandSystem == .hasselblad && engine.bodyMode == .x2d && engine.x2dTheme == .mossGreen {
            return Color(red: 0.095, green: 0.130, blue: 0.108)
        }
        return Color(red: 0.032, green: 0.032, blue: 0.036)
    }

    private var iconRotationAngle: Angle {
        guard !engine.isLandscapeUI else { return .zero }
        switch motion.physicalOrientation {
        case .landscapeRight: return .degrees(90)
        case .landscapeLeft: return .degrees(-90)
        default: return .zero
        }
    }

    private func viewfinderAspect(isLandscape: Bool) -> CGFloat {
        switch engine.bodyMode {
        case .xpan: return 65.0 / 24.0
        case .x2d: return engine.x2dAspect.aspectRatio(isLandscape: isLandscape)
        case .leicaRearCard: return isLandscape ? (16.0 / 10.0) : (10.0 / 16.0)
        case .leicaMain: return engine.leicaAspect.outputAspectRatio(isLandscape: isLandscape)
        }
    }

    private func syncOrientationFromWindow() {
        let current = CameraEngine.currentWindowInterfaceOrientation()
        motion.interfaceOrientation = current
        engine.updateInterfaceOrientation(current)
    }

    var body: some View {
        GeometryReader { rootGeo in
            let isLandscape = rootGeo.size.width > rootGeo.size.height

            ZStack {
                bodyBackground
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.25), value: engine.brandSystem)
                    .animation(.easeInOut(duration: 0.25), value: engine.bodyMode)

                if isLandscape {
                    landscapeCameraLayout
                } else {
                    portraitCameraLayout
                }

                // Status toast banner
                if let banner = engine.statusBanner {
                    VStack {
                        Text(banner)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(accent.opacity(0.65), lineWidth: 0.8))
                            .padding(.top, isLandscape ? 12 : 52)
                        Spacer()
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .animation(.easeInOut(duration: 0.2), value: engine.statusBanner)
                    .allowsHitTesting(false)
                }

                if engine.permissionDenied {
                    permissionOverlay
                }
            }
            .frame(width: rootGeo.size.width, height: rootGeo.size.height)
            .onChange(of: rootGeo.size) { _ in
                syncOrientationFromWindow()
            }
        }
        .onAppear {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            engine.applyOrientationPolicy()
            syncOrientationFromWindow()
            if !isOnboardingActive {
                engine.start()
                motion.start()
            }
        }
        .onChange(of: isOnboardingActive) { active in
            if !active {
                engine.start()
                motion.start()
                syncOrientationFromWindow()
            }
        }
        .onDisappear {
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
            engine.stop()
            motion.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            syncOrientationFromWindow()
        }
        .onChange(of: motion.physicalOrientation) { newOrientation in
            engine.updatePhysicalOrientation(newOrientation)
            syncOrientationFromWindow()
        }
        .fileImporter(
            isPresented: $showLUTImporter,
            allowedContentTypes: [UTType(filenameExtension: "cube") ?? .plainText],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result, !urls.isEmpty {
                engine.importCubeLUTs(urls: urls)
            }
        }
        .sheet(isPresented: $showGallerySheet) {
            PhotoGallerySheet(engine: engine, systemLibrary: engine.systemPhotoLibrary)
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsSheet(
                engine: engine,
                onImportLUT: { showLUTImporter = true },
                onReplayBoot: {
                    showSettingsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        triggerBootCeremony()
                    }
                }
            )
        }
    }

    // MARK: - Portrait Camera Layout

    private var portraitCameraLayout: some View {
        VStack(spacing: 8) {
            if engine.isRearScreenMode {
                rearTopBar
            } else {
                topBar
            }

            viewfinderSection(isLandscape: false)

            if !showRearMenu {
                if !engine.isRearScreenMode {
                    modeStrip
                }

                if engine.brandSystem == .leica {
                    leicaSmartFOVBar
                    if engine.shootingMode == .leicaPortrait {
                        portraitMasterLensStrip
                    } else if engine.shootingMode == .leicaSticker {
                        stickerTemplateStrip
                    }
                    if showEffectsPanel {
                        leicaEffectsPanel
                    }
                    if engine.shootingMode == .leicaPro {
                        manualControlBar
                        if let control = selectedControl {
                            manualSliderPanel(for: control)
                        }
                    }
                } else {
                    hassleLensSelectorBar
                    hasslePresetStrip
                    manualControlBar
                    if let control = selectedControl {
                        manualSliderPanel(for: control)
                    }
                }

                bottomShutterDeck
            } else {
                rearDropdownMenuPanel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    // MARK: - Landscape Camera Layout (Ergonomic Horizontal HUD)

    private var landscapeCameraLayout: some View {
        HStack(spacing: 8) {
            landscapeLeftRail

            VStack(spacing: 6) {
                ZStack(alignment: .bottom) {
                    viewfinderSection(isLandscape: true)

                    if showRearMenu {
                        rearDropdownMenuPanel
                            .padding(8)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if engine.brandSystem == .leica && showEffectsPanel {
                        leicaEffectsPanel
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .padding(8)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    } else if engine.brandSystem == .hasselblad && showHasslePresetOverlay {
                        VStack(spacing: 6) {
                            HStack {
                                Text("哈苏色彩与 LUT")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.white)
                                Spacer()
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) { showHasslePresetOverlay = false }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.white.opacity(0.65))
                                }
                            }
                            hasslePresetStrip
                        }
                        .padding(10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .padding(8)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    } else {
                        VStack(spacing: 6) {
                            if engine.brandSystem == .leica && engine.shootingMode == .leicaPortrait {
                                portraitMasterLensStrip
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.55), in: Capsule())
                            } else if engine.brandSystem == .leica && engine.shootingMode == .leicaSticker {
                                stickerTemplateStrip
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.55), in: Capsule())
                            }

                            if (engine.brandSystem == .leica && engine.shootingMode == .leicaPro) || engine.brandSystem == .hasselblad {
                                VStack(spacing: 5) {
                                    if let control = selectedControl {
                                        manualSliderPanel(for: control)
                                    }
                                    manualControlBar
                                }
                                .padding(6)
                                .background(Color.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                    }
                }

                HStack(spacing: 8) {
                    if !engine.isRearScreenMode {
                        modeStrip
                    } else {
                        Text("ESP 背屏横幅取景")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(gold)
                        Spacer()
                    }
                    Text("f/\(String(format: "%.1f", engine.currentAperture))  \(formatShutterShort(engine.currentShutter))  ISO \(engine.currentISO)")
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundColor(.white.opacity(0.68))
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            landscapeLensRail

            landscapeShutterDeck
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private func orientationToggleButton(compact: Bool) -> some View {
        let isLandscape = engine.isLandscapeUI
        let iconName = isLandscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate"
        return Button {
            engine.toggleLandscapeShooting()
        } label: {
            Image(systemName: iconName)
                .font(.system(size: compact ? 13 : 12.5, weight: .semibold))
                .foregroundColor(isLandscape ? .black : (motion.isPhysicallyLandscape ? gold : .white.opacity(0.84)))
                .frame(width: compact ? 36 : nil, height: compact ? 30 : nil)
                .padding(.horizontal, compact ? 0 : 6)
                .padding(.vertical, compact ? 0 : 5)
                .background(
                    isLandscape ? accent : (motion.isPhysicallyLandscape ? gold.opacity(0.22) : Color.white.opacity(0.09)),
                    in: Capsule()
                )
        }
        .accessibilityLabel(isLandscape ? "切换竖屏拍摄" : "切换横屏拍摄")
    }

    private var landscapeLeftRail: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 9) {
                if engine.isRearScreenMode {
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            showRearMenu = false
                            showRearAspectSubmenu = false
                            engine.toggleRearScreenMode()
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 32)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }

                    Button {
                        SoundAndHapticsManager.shared.tick()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                            if showRearMenu {
                                if showRearAspectSubmenu {
                                    showRearAspectSubmenu = false
                                } else {
                                    showRearMenu = false
                                }
                            } else {
                                showRearMenu = true
                                showRearAspectSubmenu = false
                            }
                        }
                    } label: {
                        Image(systemName: showRearMenu ? "chevron.up" : "chevron.down")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(showRearMenu ? .white : gold)
                            .frame(width: 38, height: 30)
                            .background(showRearMenu ? leicaRed : Color.white.opacity(0.12), in: Capsule())
                    }

                    Button {
                        SoundAndHapticsManager.shared.tick()
                        engine.rearFillLightHalo.toggle()
                        engine.showBanner(engine.rearFillLightHalo ? "背屏补光灯常亮已开启" : "补光灯已关闭")
                    } label: {
                        Image(systemName: engine.rearFillLightHalo ? "sun.max.fill" : "sun.max")
                            .font(.system(size: 13))
                            .foregroundColor(engine.rearFillLightHalo ? gold : .gray)
                            .frame(width: 38, height: 30)
                            .background(Color.white.opacity(0.10), in: Capsule())
                    }

                    orientationToggleButton(compact: true)
                } else {
                    if AppEdition.current.supportsHasselblad {
                        VStack(spacing: 3) {
                            ForEach(CameraBrandSystem.availableCases) { brand in
                                let active = engine.brandSystem == brand
                                Button {
                                    SoundAndHapticsManager.shared.tick()
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                        showRearMenu = false
                                        showEffectsPanel = false
                                        showHasslePresetOverlay = false
                                        engine.brandSystem = brand
                                    }
                                } label: {
                                    Text(brand == .leica ? "L" : "H")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(active ? .white : .white.opacity(0.62))
                                        .frame(width: 38, height: 24)
                                        .background(active ? (brand == .leica ? leicaRed : hassleOrange) : Color.clear, in: Capsule())
                                }
                            }
                        }
                        .padding(2)
                        .background(Color.white.opacity(0.10), in: Capsule())
                    } else {
                        Circle()
                            .fill(leicaRed)
                            .frame(width: 24, height: 24)
                            .overlay(Text("L").font(.system(size: 10, weight: .bold)).foregroundColor(.white))
                    }

                    if engine.brandSystem == .leica {
                        Button { engine.toggleLeicaLook() } label: {
                            Text(engine.leicaColorLook.shortLabel)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 42, height: 26)
                                .background(leicaRed.opacity(0.85), in: Capsule())
                        }
                        Button { engine.toggleLeicaResolution() } label: {
                            Text(engine.leicaResolution.rawValue)
                                .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                                .foregroundColor(engine.leicaResolution == .mp50 ? .black : .white.opacity(0.85))
                                .frame(width: 42, height: 26)
                                .background(engine.leicaResolution == .mp50 ? gold : Color.white.opacity(0.09), in: Capsule())
                        }
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                showRearMenu = false
                                showRearAspectSubmenu = false
                                engine.toggleRearScreenMode()
                            }
                        } label: {
                            Image(systemName: "rectangle.inset.filled")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.85))
                                .frame(width: 38, height: 28)
                                .background(Color.white.opacity(0.09), in: Capsule())
                        }
                    } else {
                        Button {
                            SoundAndHapticsManager.shared.tick()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                engine.bodyMode = (engine.bodyMode == .xpan) ? .x2d : .xpan
                            }
                        } label: {
                            Text(engine.bodyMode == .xpan ? "XPAN" : "X2D")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 42, height: 26)
                                .background(Color.white.opacity(0.11), in: Capsule())
                        }
                        Button {
                            SoundAndHapticsManager.shared.tick()
                            engine.aiHDREnabled.toggle()
                            engine.showBanner(engine.aiHDREnabled ? "LUNA.4I AI HDR 已开启" : "LUNA.4I AI HDR 已关闭")
                        } label: {
                            Text("HDR")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(engine.aiHDREnabled ? .black : .white.opacity(0.75))
                                .frame(width: 42, height: 26)
                                .background(engine.aiHDREnabled ? gold : Color.white.opacity(0.08), in: Capsule())
                        }
                        Button {
                            SoundAndHapticsManager.shared.tick()
                            framing.isEnabled.toggle()
                            engine.showBanner(framing.isEnabled ? "LUNA.FR 实时构图已开启" : "LUNA.FR 已关闭")
                        } label: {
                            Image(systemName: "viewfinder")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(framing.isEnabled ? .black : .white.opacity(0.8))
                                .frame(width: 38, height: 28)
                                .background(framing.isEnabled ? hassleOrange : Color.white.opacity(0.08), in: Capsule())
                        }
                    }

                    Divider().background(Color.white.opacity(0.16)).padding(.horizontal, 6)

                    orientationToggleButton(compact: true)

                    Button { engine.cycleFlashMode() } label: {
                        Image(systemName: flashIconName)
                            .font(.system(size: 13))
                            .foregroundColor(engine.flashMode == .off ? .gray : gold)
                            .frame(width: 36, height: 28)
                    }

                    Button { engine.cycleTimer() } label: {
                        if engine.selfTimer == .off {
                            Image(systemName: "timer")
                                .font(.system(size: 13))
                                .foregroundColor(.gray)
                                .frame(width: 36, height: 28)
                        } else {
                            Text(engine.selfTimer.label)
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundColor(accent)
                                .frame(width: 36, height: 28)
                        }
                    }

                    Menu {
                        Section("徕卡水印与画框") {
                            ForEach(WatermarkStyle.availableCases.filter { $0.isLeica }) { style in
                                Button { engine.watermarkStyle = style } label: {
                                    Label(style.title, systemImage: engine.watermarkStyle == style ? "checkmark" : "photo.artframe")
                                }
                            }
                        }
                        if AppEdition.current.supportsHasselblad {
                            Section("哈苏与圣诞相框") {
                                ForEach(WatermarkStyle.availableCases.filter { !$0.isLeica && $0 != .none }) { style in
                                    Button { engine.watermarkStyle = style } label: {
                                        Label(style.title, systemImage: engine.watermarkStyle == style ? "checkmark" : (style.isNoel ? "sparkles" : "photo.artframe"))
                                    }
                                }
                            }
                        }
                        Divider()
                        Button { engine.watermarkStyle = .none } label: {
                            Label("无相框", systemImage: engine.watermarkStyle == .none ? "checkmark" : "xmark")
                        }
                    } label: {
                        Image(systemName: engine.watermarkStyle == .none ? "photo" : "photo.artframe")
                            .font(.system(size: 13.5))
                            .foregroundColor(engine.watermarkStyle == .none ? .gray : accent)
                            .frame(width: 36, height: 28)
                    }

                    Button { showSettingsSheet = true } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 13.5))
                            .foregroundColor(.white.opacity(0.84))
                            .frame(width: 36, height: 28)
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .frame(width: 54)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
    }

    private var landscapeLensRail: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            if engine.brandSystem == .leica {
                ForEach(leicaSmartFOVStops, id: \.self) { stop in
                    let isSelected = engine.activeLeicaZoomStop == stop && !engine.isUsingFrontCamera
                    let labelText: String = {
                        if isSelected && stop == "1x" { return "\(engine.leicaMainFocalStep)" }
                        if isSelected && stop == "2x" && engine.shootingMode == .leicaPortrait { return "\(engine.leicaPortrait2xFocalMM)" }
                        return stop
                    }()
                    Button {
                        engine.selectLeicaZoomStop(stop)
                    } label: {
                        Text(labelText)
                            .font(.system(size: 9.5, weight: isSelected ? .bold : .medium).monospacedDigit())
                            .foregroundColor(isSelected ? .white : .white.opacity(0.80))
                            .frame(width: 38, height: 30)
                            .background(isSelected ? leicaRed : Color.white.opacity(0.10), in: Circle())
                    }
                }
            } else {
                ForEach(engine.availableLenses) { lens in
                    let isSelected = engine.activeLens == lens && !engine.isUsingFrontCamera
                    Button { engine.selectLens(lens) } label: {
                        Text(lens.id)
                            .font(.system(size: 9.5, weight: isSelected ? .bold : .medium).monospacedDigit())
                            .foregroundColor(isSelected ? .black : .white.opacity(0.82))
                            .frame(width: 38, height: 30)
                            .background(isSelected ? hassleOrange : Color.white.opacity(0.10), in: Circle())
                    }
                }
            }

            Button { engine.toggleFrontBackCamera() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(engine.isUsingFrontCamera ? accent : .white.opacity(0.82))
                    .frame(width: 38, height: 30)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
            Spacer(minLength: 0)
        }
        .frame(width: 46)
    }

    private var landscapeShutterDeck: some View {
        VStack {
            if engine.brandSystem == .leica {
                Button {
                    SoundAndHapticsManager.shared.tick()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                        showEffectsPanel.toggle()
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(showEffectsPanel || engine.beautySettings.isActive ? leicaRed : .white.opacity(0.88))
                        Text("效果")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundColor(showEffectsPanel ? gold : .gray)
                    }
                    .frame(width: 48, height: 48)
                    .background(Color.white.opacity(showEffectsPanel ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(showEffectsPanel ? leicaRed.opacity(0.8) : Color.white.opacity(0.14), lineWidth: 0.9))
                }
            } else {
                Button {
                    SoundAndHapticsManager.shared.tick()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                        showHasslePresetOverlay.toggle()
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "camera.filters")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(showHasslePresetOverlay ? hassleOrange : .white.opacity(0.88))
                        Text("色彩")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundColor(showHasslePresetOverlay ? gold : .gray)
                    }
                    .frame(width: 48, height: 48)
                    .background(Color.white.opacity(showHasslePresetOverlay ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(showHasslePresetOverlay ? hassleOrange.opacity(0.8) : Color.white.opacity(0.14), lineWidth: 0.9))
                }
                .contextMenu {
                    ForEach(AIColorStyle.allCases) { style in
                        Button {
                            engine.selectedPreset = style.linkedPreset
                            engine.showBanner("AI 色彩：\(style.title)")
                        } label: {
                            Label("\(style.title) · \(style.subtitle)", systemImage: engine.selectedPreset == style.linkedPreset ? "checkmark" : "paintpalette")
                        }
                    }
                }
            }

            Spacer()

            ZStack {
                Circle()
                    .stroke(engine.isRecordingPano ? gold : (engine.brandSystem == .leica ? leicaRed : Color.white.opacity(0.88)), lineWidth: 3.2)
                    .frame(width: 70, height: 70)
                Circle()
                    .fill(engine.isRecordingPano ? Color.red : (engine.brandSystem == .leica ? .white : hassleOrange))
                    .frame(width: engine.isRecordingPano ? 32 : 56, height: engine.isRecordingPano ? 32 : 56)
                    .clipShape(RoundedRectangle(cornerRadius: engine.isRecordingPano ? 8 : 28))
                    .overlay(
                        Circle()
                            .stroke(engine.brandSystem == .leica && !engine.isRecordingPano ? leicaRed.opacity(0.3) : .clear, lineWidth: 1.5)
                    )
                    .scaleEffect(engine.isCapturing ? 0.88 : 1.0)
                    .animation(.easeOut(duration: 0.14), value: engine.isCapturing)
            }
            .contentShape(Circle())
            .onTapGesture { engine.triggerShutter() }
            .onLongPressGesture(minimumDuration: 0.65) { triggerBootCeremony() }

            Spacer()

            Button { showGallerySheet = true } label: {
                Group {
                    if let thumb = engine.lastCapturedImage {
                        Image(uiImage: thumb).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.08)
                            .overlay(
                                Image(systemName: engine.photoStorageLocation == .inApp ? "photo.stack" : "photo.on.rectangle")
                                    .foregroundColor(.gray)
                            )
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.28), lineWidth: 1))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: engine.photoStorageLocation == .inApp ? "folder.fill" : "photo.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.white)
                        .padding(3)
                        .background(Color.black.opacity(0.72), in: Circle())
                        .padding(2)
                }
            }
        }
        .padding(.vertical, 10)
        .frame(width: 76)
    }

    // MARK: - Fusion / Standard Top Bar

    private var topBar: some View {
        HStack(spacing: 6) {
            if AppEdition.current.supportsHasselblad {
                // Fusion dual-brand switcher: LEICA <-> HASSELBLAD
                HStack(spacing: 2) {
                    ForEach(CameraBrandSystem.availableCases) { brand in
                        let active = engine.brandSystem == brand
                        Button {
                            SoundAndHapticsManager.shared.tick()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                showRearMenu = false
                                showEffectsPanel = false
                                engine.brandSystem = brand
                            }
                        } label: {
                            Text(brand.shortLabel)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(active ? .white : .white.opacity(0.6))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(
                                    active ? (brand == .leica ? leicaRed : hassleOrange) : Color.clear,
                                    in: Capsule()
                                )
                        }
                    }
                }
                .padding(2)
                .background(Color.white.opacity(0.10), in: Capsule())
            } else {
                // Standalone Leica Red Dot badge
                HStack(spacing: 5) {
                    Circle().fill(leicaRed).frame(width: 10, height: 10)
                    Text("LEICA")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.2)
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.10), in: Capsule())
            }

            if engine.brandSystem == .leica {
                // Authentic / Vibrant Look toggle
                Button {
                    engine.toggleLeicaLook()
                } label: {
                    Text(engine.leicaColorLook.shortLabel)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(leicaRed.opacity(0.85), in: Capsule())
                }

                // 12.5M / 50M resolution toggle
                Button {
                    engine.toggleLeicaResolution()
                } label: {
                    Text(engine.leicaResolution.rawValue)
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundColor(engine.leicaResolution == .mp50 ? .black : .white.opacity(0.85))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(engine.leicaResolution == .mp50 ? gold : Color.white.opacity(0.09), in: Capsule())
                }

                // Native ESP Rear-Screen mode toggle
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        showRearMenu = false
                        showRearAspectSubmenu = false
                        engine.toggleRearScreenMode()
                    }
                } label: {
                    Image(systemName: "rectangle.inset.filled")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.09), in: Capsule())
                }
            } else {
                // Hasselblad body switch (XPAN <-> X2D II)
                Button {
                    SoundAndHapticsManager.shared.tick()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        engine.bodyMode = (engine.bodyMode == .xpan) ? .x2d : .xpan
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(engine.bodyMode.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                        Text(engine.bodyMode == .xpan ? "65:24" : engine.x2dAspect.rawValue)
                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                            .foregroundColor(hassleOrange)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.11), in: Capsule())
                }

                Button {
                    SoundAndHapticsManager.shared.tick()
                    engine.aiHDREnabled.toggle()
                    engine.showBanner(engine.aiHDREnabled ? "LUNA.4I AI HDR 已开启" : "LUNA.4I AI HDR 已关闭")
                } label: {
                    Text("HDR")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(engine.aiHDREnabled ? .black : .white.opacity(0.7))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .background(engine.aiHDREnabled ? gold : Color.white.opacity(0.08), in: Capsule())
                }

                Button {
                    SoundAndHapticsManager.shared.tick()
                    framing.isEnabled.toggle()
                    engine.showBanner(framing.isEnabled ? "LUNA.FR 实时构图已开启" : "LUNA.FR 已关闭")
                } label: {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(framing.isEnabled ? .black : .white.opacity(0.75))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .background(framing.isEnabled ? hassleOrange : Color.white.opacity(0.08), in: Capsule())
                }
            }

            Spacer(minLength: 2)

            // Orientation quick toggle
            orientationToggleButton(compact: false)
                .rotationEffect(iconRotationAngle)
                .animation(.easeInOut(duration: 0.22), value: iconRotationAngle)

            // Flash quick toggle
            Button { engine.cycleFlashMode() } label: {
                Image(systemName: flashIconName)
                    .font(.system(size: 13))
                    .foregroundColor(engine.flashMode == .off ? .gray : gold)
                    .rotationEffect(iconRotationAngle)
                    .animation(.easeInOut(duration: 0.22), value: iconRotationAngle)
            }

            // Timer quick toggle
            Button { engine.cycleTimer() } label: {
                if engine.selfTimer == .off {
                    Image(systemName: "timer")
                        .font(.system(size: 13))
                        .foregroundColor(.gray)
                        .rotationEffect(iconRotationAngle)
                        .animation(.easeInOut(duration: 0.22), value: iconRotationAngle)
                } else {
                    Text(engine.selfTimer.label)
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundColor(accent)
                        .rotationEffect(iconRotationAngle)
                        .animation(.easeInOut(duration: 0.22), value: iconRotationAngle)
                }
            }

            // Watermark menu
            Menu {
                Section("徕卡水印与画框") {
                    ForEach(WatermarkStyle.availableCases.filter { $0.isLeica }) { style in
                        Button { engine.watermarkStyle = style } label: {
                            Label(style.title, systemImage: engine.watermarkStyle == style ? "checkmark" : "photo.artframe")
                        }
                    }
                }
                if AppEdition.current.supportsHasselblad {
                    Section("哈苏与圣诞相框") {
                        ForEach(WatermarkStyle.availableCases.filter { !$0.isLeica && $0 != .none }) { style in
                            Button { engine.watermarkStyle = style } label: {
                                Label(style.title, systemImage: engine.watermarkStyle == style ? "checkmark" : (style.isNoel ? "sparkles" : "photo.artframe"))
                            }
                        }
                    }
                }
                Divider()
                Button { engine.watermarkStyle = .none } label: {
                    Label("无相框", systemImage: engine.watermarkStyle == .none ? "checkmark" : "xmark")
                }
            } label: {
                Image(systemName: engine.watermarkStyle == .none ? "photo" : "photo.artframe")
                    .font(.system(size: 13.5))
                    .foregroundColor(engine.watermarkStyle == .none ? .gray : accent)
                    .rotationEffect(iconRotationAngle)
                    .animation(.easeInOut(duration: 0.22), value: iconRotationAngle)
            }

            // Settings
            Button { showSettingsSheet = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13.5))
                    .foregroundColor(.white.opacity(0.84))
                    .rotationEffect(iconRotationAngle)
                    .animation(.easeInOut(duration: 0.22), value: iconRotationAngle)
            }
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Rear Screen Compact Top Bar (ESP Mode)

    private var rearTopBar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    showRearMenu = false
                    showRearAspectSubmenu = false
                    engine.toggleRearScreenMode()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold))
                    Text("返回主屏").font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.12), in: Capsule())
            }

            Spacer()

            // Compact Rear Menu trigger (mutually exclusive with shutter/bottom deck)
            Button {
                SoundAndHapticsManager.shared.tick()
                withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                    if showRearMenu {
                        if showRearAspectSubmenu {
                            showRearAspectSubmenu = false
                        } else {
                            showRearMenu = false
                        }
                    } else {
                        showRearMenu = true
                        showRearAspectSubmenu = false
                    }
                }
            } label: {
                Image(systemName: showRearMenu ? "chevron.up" : "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(showRearMenu ? .white : gold)
                    .frame(width: 34, height: 28)
                    .background(showRearMenu ? leicaRed : Color.white.opacity(0.12), in: Capsule())
            }

            Spacer()

            // Orientation quick toggle in Rear ESP mode
            orientationToggleButton(compact: false)
                .rotationEffect(iconRotationAngle)
                .animation(.easeInOut(duration: 0.22), value: iconRotationAngle)

            // Rear Fill-Light Halo quick toggle
            Button {
                SoundAndHapticsManager.shared.tick()
                engine.rearFillLightHalo.toggle()
                engine.showBanner(engine.rearFillLightHalo ? "背屏补光灯常亮已开启" : "补光灯已关闭")
            } label: {
                Image(systemName: engine.rearFillLightHalo ? "sun.max.fill" : "sun.max")
                    .font(.system(size: 13))
                    .foregroundColor(engine.rearFillLightHalo ? gold : .gray)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.10), in: Capsule())
            }
        }
    }

    // MARK: - Rear Dropdown Menu (Native Mutex Collapse + Back-to-Parent Aspect Flow)

    private var rearDropdownMenuPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showRearAspectSubmenu {
                HStack {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showRearAspectSubmenu = false
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("返回上级菜单")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(gold)
                    }
                    Spacer()
                    Text("选择画幅")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(LeicaAspectRatio.allCases) { ratio in
                        let selected = engine.leicaAspect == ratio
                        Button {
                            SoundAndHapticsManager.shared.tick()
                            engine.leicaAspect = ratio
                            // Exact native behavior: picking an aspect returns to parent menu, keeping menu open
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showRearAspectSubmenu = false
                            }
                        } label: {
                            Text(ratio.rawValue)
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(selected ? .white : .white.opacity(0.85))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(selected ? leicaRed : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(selected ? leicaRed : Color.white.opacity(0.14), lineWidth: 1)
                                )
                        }
                    }
                }
            } else {
                HStack {
                    Circle().fill(leicaRed).frame(width: 8, height: 8)
                    Text("背屏快捷菜单 · \(engine.resolvedDeviceName)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.9))
                    Spacer()
                    Button("收起") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showRearMenu = false
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(leicaRed)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    rearMenuTile(title: "画幅", value: engine.leicaAspect.rawValue, icon: "aspectratio") {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showRearAspectSubmenu = true
                        }
                    }
                    rearMenuTile(title: "分辨率", value: engine.leicaResolution.rawValue, icon: "square.grid.2x2") {
                        engine.toggleLeicaResolution()
                    }
                    rearMenuTile(title: "画质", value: engine.leicaColorLook.shortLabel, icon: "camera.filters") {
                        engine.toggleLeicaLook()
                    }
                    rearMenuTile(title: "补光灯", value: engine.rearFillLightHalo ? "常亮" : "关", icon: "sun.max.fill") {
                        engine.rearFillLightHalo.toggle()
                    }
                    rearMenuTile(title: "网格线", value: engine.gridStyle.rawValue, icon: "grid") {
                        let all = GridStyle.allCases
                        let idx = all.firstIndex(of: engine.gridStyle) ?? 0
                        engine.gridStyle = all[(idx + 1) % all.count]
                    }
                    rearMenuTile(title: "轻点拍照", value: engine.rearTapToShoot ? "开" : "关", icon: "hand.tap.fill") {
                        engine.rearTapToShoot.toggle()
                    }
                }

                // Rear modes bar
                HStack(spacing: 8) {
                    ForEach([ShootingMode.leicaPhoto, .leicaPortrait, .leicaSticker], id: \.self) { m in
                        let active = engine.shootingMode == m
                        Button {
                            SoundAndHapticsManager.shared.tick()
                            engine.shootingMode = m
                        } label: {
                            Text(m.shortBadge)
                                .font(.caption.weight(.bold))
                                .foregroundColor(active ? .white : .white.opacity(0.75))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(active ? leicaRed : Color.white.opacity(0.08), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Color(red: 0.08, green: 0.08, blue: 0.09), in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(leicaRed.opacity(0.35), lineWidth: 1)
        )
    }

    private func rearMenuTile(title: String, value: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(gold)
                Text(title)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.65))
                Text(value)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var flashIconName: String {
        switch engine.flashMode {
        case .on: return "bolt.fill"
        case .auto: return "bolt.badge.a.fill"
        default: return "bolt.slash"
        }
    }

    // MARK: - Viewfinder

    private func viewfinderSection(isLandscape: Bool) -> some View {
        GeometryReader { geo in
            let containerW = geo.size.width
            let containerH = geo.size.height
            let ratio = viewfinderAspect(isLandscape: isLandscape)
            let frameW = min(containerW, containerH * ratio)
            let frameH = frameW / ratio

            ZStack {
                Color.black.opacity(0.75)

                ZStack {
                    MetalPreviewView(engine: engine) { normPt in
                        if engine.isRearScreenMode && engine.rearTapToShoot {
                            engine.triggerShutter()
                        } else {
                            engine.focusAt(normalizedPoint: normPt)
                            focusReticlePoint = CGPoint(x: normPt.x * frameW, y: normPt.y * frameH)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                focusReticlePoint = nil
                            }
                        }
                    }
                    .colorInvertIf(engine.showNegativeFlash)
                    .blur(radius: engine.isSwitchingLens ? 10 : 0)
                    .animation(.easeOut(duration: 0.14), value: engine.isSwitchingLens)

                    // Grid overlay
                    if engine.gridStyle != .none {
                        ViewfinderGridOverlay(style: engine.gridStyle)
                            .stroke(Color.white.opacity(0.24), lineWidth: 0.65)
                            .allowsHitTesting(false)
                    }

                    // 60Hz electronic horizon level
                    if engine.showLevel {
                        HorizonLevelOverlay(rollDegrees: motion.rollDegrees, isLevel: motion.isLevel, accent: accent)
                    }

                    // Rear-Screen Fill-Light Soft Halo
                    if engine.rearFillLightHalo {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color(red: 1.0, green: 0.96, blue: 0.88).opacity(0.92), lineWidth: 18)
                            .shadow(color: .white.opacity(0.65), radius: 14)
                            .allowsHitTesting(false)
                    }

                    // Live Sticker Template frame preview when in 大头贴 mode
                    if engine.brandSystem == .leica && engine.shootingMode == .leicaSticker {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(leicaRed.opacity(0.75), style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                            .padding(10)
                            .allowsHitTesting(false)
                        VStack {
                            Spacer()
                            Text("大头贴 · \(engine.leicaStickerTemplate.title)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(leicaRed.opacity(0.85), in: Capsule())
                                .padding(.bottom, 14)
                        }
                        .allowsHitTesting(false)
                    }

                    // LUNA.FR Subject Detection Box (Hassleblad mode)
                    if engine.brandSystem == .hasselblad && framing.isEnabled, let box = framing.subjectBox {
                        let rect = CGRect(
                            x: box.minX * frameW,
                            y: box.minY * frameH,
                            width: box.width * frameW,
                            height: box.height * frameH
                        )
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(gold.opacity(0.85), style: StrokeStyle(lineWidth: 1.4, dash: [6, 4]))
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                            .allowsHitTesting(false)
                    }

                    // Tap-to-focus reticle
                    if let pt = focusReticlePoint {
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(accent, lineWidth: 1.5)
                            .frame(width: 56, height: 56)
                            .position(pt)
                            .allowsHitTesting(false)
                    }

                    // Corner status badges
                    VStack {
                        HStack {
                            if engine.isRecordingLiveClip {
                                HStack(spacing: 4) {
                                    Circle().fill(Color.red).frame(width: 7, height: 7)
                                    Text("LIVE 3s").font(.system(size: 10, weight: .bold).monospacedDigit())
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.62), in: Capsule())
                            } else if engine.isRecordingPano {
                                Text("扫拍中 \(engine.panoFrameCount)/14 · 再按完成")
                                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(gold, in: Capsule())
                            } else if engine.isAwaitingSecondExposure {
                                HStack(spacing: 6) {
                                    Text("双曝 1/2 已锁定")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(hassleOrange, in: Capsule())
                                    Button("取消") { engine.cancelDoubleExposure() }
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.black.opacity(0.7), in: Capsule())
                                }
                            } else if engine.brandSystem == .leica && engine.shootingMode == .leicaInstantM9 {
                                HStack(spacing: 4) {
                                    Circle().fill(leicaRed).frame(width: 6, height: 6)
                                    Text("LEICA M9 · CCD")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundColor(gold)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.55), in: Capsule())
                            }

                            Spacer()

                            if engine.isRearScreenMode {
                                Text(engine.rearTapToShoot ? "轻点取景拍照" : "ESP 背屏")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(gold)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.black.opacity(0.52), in: Capsule())
                            } else if engine.brandSystem == .hasselblad && engine.bodyMode == .xpan {
                                Text("XPAN 65:24")
                                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                                    .foregroundColor(gold.opacity(0.85))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.black.opacity(0.45), in: Capsule())
                            }
                        }
                        .padding(8)

                        Spacer()

                        // Native transient Leica millimeter indicator (auto-fades)
                        if let mmText = engine.focalToastText {
                            Text(mmText)
                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.68), in: Capsule())
                                .overlay(Capsule().stroke(leicaRed.opacity(0.7), lineWidth: 0.8))
                                .padding(.bottom, 10)
                                .transition(.opacity)
                        }
                    }

                    // Self-timer countdown
                    if engine.countdownRemaining > 0 {
                        Text("\(engine.countdownRemaining)")
                            .font(.system(size: 72, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.65), radius: 12)
                    }

                    // Night ART progress
                    if engine.isRecordingNightArt {
                        VStack(spacing: 8) {
                            ProgressView(value: engine.nightArtProgress)
                                .progressViewStyle(.circular)
                                .tint(gold)
                                .scaleEffect(1.5)
                            Text("夜景 ART 合成 \(Int(engine.nightArtProgress * 100))%")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.65), in: Capsule())
                        }
                    }
                }
                .frame(width: frameW, height: frameH)
                .clipped()
                .overlay(
                    Rectangle()
                        .stroke(accent.opacity(0.32), lineWidth: 0.9)
                )
            }
            .frame(width: containerW, height: containerH)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - Mode Strip

    private var modeStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ShootingMode.modes(for: engine.brandSystem)) { mode in
                    let isSelected = engine.shootingMode == mode
                    Button {
                        SoundAndHapticsManager.shared.tick()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            engine.shootingMode = mode
                            if mode != .doubleExposure {
                                engine.firstExposureImage = nil
                                engine.isAwaitingSecondExposure = false
                            }
                            if mode == .xpanPano {
                                engine.bodyMode = .xpan
                            } else if mode == .leicaInstantM9 {
                                engine.selectedPreset = .leicaM9
                            }
                        }
                    } label: {
                        Text(mode.shortBadge)
                            .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                            .foregroundColor(isSelected ? .white : .white.opacity(0.75))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                isSelected ? accent : Color.white.opacity(0.07),
                                in: Capsule()
                            )
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - Leica Native Smart FOV Bar (23/28/35mm, Portrait 46/75mm, Tele 10x/20x)

    private var leicaSmartFOVStops: [String] {
        switch engine.shootingMode {
        case .leicaPortrait:
            return ["0.7x", "1x", "2x", "5x"]
        case .leicaSticker:
            return ["0.7x", "1x", "2x", "5x"]
        default:
            return ["0.6x", "1x", "2x", "5x", "\(engine.leicaTeleFocalStep)x"]
        }
    }

    private var leicaSmartFOVBar: some View {
        HStack(spacing: 6) {
            ForEach(leicaSmartFOVStops, id: \.self) { stop in
                let isSelected = engine.activeLeicaZoomStop == stop && !engine.isUsingFrontCamera
                let labelText: String = {
                    if isSelected && stop == "1x" { return "\(engine.leicaMainFocalStep)mm" }
                    if isSelected && stop == "2x" && engine.shootingMode == .leicaPortrait { return "\(engine.leicaPortrait2xFocalMM)mm" }
                    return stop
                }()
                Button {
                    engine.selectLeicaZoomStop(stop)
                } label: {
                    Text(labelText)
                        .font(.system(size: 10, weight: isSelected ? .bold : .medium).monospacedDigit())
                        .foregroundColor(isSelected ? .white : .white.opacity(0.80))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(isSelected ? leicaRed : Color.white.opacity(0.10), in: Capsule())
                }
            }

            Button { engine.toggleFrontBackCamera() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(engine.isUsingFrontCamera ? leicaRed : .white.opacity(0.8))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.10), in: Capsule())
                    .rotationEffect(iconRotationAngle)
                    .animation(.easeInOut(duration: 0.22), value: iconRotationAngle)
            }

            Spacer()

            Text("f/\(String(format: "%.1f", engine.currentAperture))  \(formatShutterShort(engine.currentShutter))  ISO \(engine.currentISO)")
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundColor(.white.opacity(0.68))
        }
    }

    private var portraitMasterLensStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(LeicaPortraitLens.allCases) { lens in
                    let active = engine.leicaPortraitLens == lens
                    Button {
                        SoundAndHapticsManager.shared.tick()
                        engine.leicaPortraitLens = lens
                    } label: {
                        Text(lens.shortTitle)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .foregroundColor(active ? .white : gold.opacity(0.85))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(active ? leicaRed : Color.white.opacity(0.08), in: Capsule())
                    }
                }
            }
        }
    }

    private var stickerTemplateStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(LeicaStickerTemplate.allCases) { tpl in
                    let active = engine.leicaStickerTemplate == tpl
                    Button {
                        SoundAndHapticsManager.shared.tick()
                        engine.leicaStickerTemplate = tpl
                    } label: {
                        Text(tpl.title)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .foregroundColor(active ? .white : .white.opacity(0.8))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(active ? leicaRed : Color.white.opacity(0.08), in: Capsule())
                    }
                }
            }
        }
    }

    // MARK: - Native Magic-Wand Effects Panel (Filters + Beauty dual tabs)

    private var leicaEffectsPanel: some View {
        VStack(spacing: 8) {
            HStack {
                ForEach(LeicaEffectTab.allCases) { tab in
                    let active = activeEffectTab == tab
                    Button {
                        SoundAndHapticsManager.shared.tick()
                        activeEffectTab = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.caption.weight(active ? .bold : .medium))
                            .foregroundColor(active ? .white : .white.opacity(0.6))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(active ? leicaRed : Color.clear, in: Capsule())
                    }
                }
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { showEffectsPanel = false }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.white.opacity(0.6))
                }
            }

            if activeEffectTab == .filters {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        Button { showLUTImporter = true } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "cube.transparent").font(.system(size: 11)).foregroundColor(leicaRed)
                                Text("LUT").font(.system(size: 9)).foregroundColor(.gray)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                        }
                        ForEach(engine.allPresetsForActiveBrand) { preset in
                            let selected = engine.selectedPreset == preset
                            Button {
                                SoundAndHapticsManager.shared.tick()
                                engine.selectedPreset = preset
                            } label: {
                                VStack(spacing: 2) {
                                    Text(preset.shortCode)
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(selected ? leicaRed : .white)
                                    Text(preset.title)
                                        .font(.system(size: 9))
                                        .foregroundColor(selected ? gold : .gray)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(selected ? Color.white.opacity(0.14) : Color.white.opacity(0.05))
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? leicaRed : Color.clear, lineWidth: 1))
                                )
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Text("强度").font(.system(size: 10)).foregroundColor(.gray)
                    Slider(value: $engine.presetIntensity, in: 0...1).tint(leicaRed)
                    Text("\(Int(engine.presetIntensity * 100))%")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundColor(.white.opacity(0.8))
                        .frame(width: 34, alignment: .trailing)
                }
            } else {
                VStack(spacing: 6) {
                    beautySliderRow(title: "磨皮", value: $engine.beautySettings.smooth)
                    beautySliderRow(title: "焕亮", value: $engine.beautySettings.brighten)
                    beautySliderRow(title: "红润", value: $engine.beautySettings.warmth)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private func beautySliderRow(title: String, value: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 10)).foregroundColor(.white.opacity(0.8)).frame(width: 28, alignment: .leading)
            Slider(value: value, in: 0...1).tint(leicaRed)
            Text("\(Int(value.wrappedValue * 100))")
                .font(.system(size: 10).monospacedDigit())
                .foregroundColor(gold)
                .frame(width: 28, alignment: .trailing)
        }
    }

    // MARK: - Hasselblad Lens & Preset Strips (Fusion Edition)

    private var hassleLensSelectorBar: some View {
        HStack(spacing: 6) {
            ForEach(engine.availableLenses) { lens in
                let isSelected = engine.activeLens == lens && !engine.isUsingFrontCamera
                Button { engine.selectLens(lens) } label: {
                    Text(lens.label)
                        .font(.system(size: 10, weight: isSelected ? .bold : .medium).monospacedDigit())
                        .foregroundColor(isSelected ? .black : .white.opacity(0.82))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isSelected ? hassleOrange : Color.white.opacity(0.10), in: Capsule())
                }
            }
            Button { engine.toggleFrontBackCamera() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(engine.isUsingFrontCamera ? hassleOrange : .white.opacity(0.8))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.10), in: Capsule())
                    .rotationEffect(iconRotationAngle)
                    .animation(.easeInOut(duration: 0.22), value: iconRotationAngle)
            }
            Spacer()
            Text("f/\(String(format: "%.1f", engine.currentAperture))  \(formatShutterShort(engine.currentShutter))  ISO \(engine.currentISO)")
                .font(.system(size: 10).monospacedDigit())
                .foregroundColor(.white.opacity(0.68))
        }
    }

    private var hasslePresetStrip: some View {
        VStack(spacing: 5) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Button { showLUTImporter = true } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "cube.transparent").font(.system(size: 12)).foregroundColor(hassleOrange)
                            Text("导入LUT").font(.system(size: 9)).foregroundColor(.gray)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    }
                    ForEach(engine.allPresetsForActiveBrand) { preset in
                        let selected = engine.selectedPreset == preset
                        Button {
                            SoundAndHapticsManager.shared.tick()
                            engine.selectedPreset = preset
                        } label: {
                            VStack(spacing: 2) {
                                Text(preset.shortCode)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(selected ? hassleOrange : .white)
                                Text(preset.title)
                                    .font(.system(size: 9))
                                    .foregroundColor(selected ? gold : .gray)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(selected ? Color.white.opacity(0.14) : Color.white.opacity(0.05))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? hassleOrange : Color.clear, lineWidth: 1))
                            )
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Text("滤镜强度").font(.system(size: 10)).foregroundColor(.gray)
                Slider(value: $engine.presetIntensity, in: 0...1).tint(hassleOrange)
                Text("\(Int(engine.presetIntensity * 100))%")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 32, alignment: .trailing)
            }
        }
    }

    // MARK: - Pro Manual Parameters Bar

    private var manualControlBar: some View {
        HStack(spacing: 6) {
            ForEach(ManualControlType.allCases) { item in
                let isSelected = selectedControl == item
                Button {
                    SoundAndHapticsManager.shared.tick()
                    withAnimation(.easeInOut(duration: 0.16)) {
                        selectedControl = isSelected ? nil : item
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text(item.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(isSelected ? accent : .white.opacity(0.85))
                        Text(manualValueLabel(for: item))
                            .font(.system(size: 9).monospacedDigit())
                            .foregroundColor(.gray)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.white.opacity(0.14) : Color.white.opacity(0.05)))
                }
            }
        }
    }

    @ViewBuilder
    private func manualSliderPanel(for control: ManualControlType) -> some View {
        HStack(spacing: 10) {
            switch control {
            case .ev:
                Slider(value: Binding(get: { Double(engine.evBias) }, set: { engine.setExposureBias(Float($0)) }), in: -2.5...2.5, step: 0.1)
                    .tint(accent)
                autoResetButton { engine.resetAutoExposure() }
            case .iso:
                Slider(value: Binding(get: { Double(engine.isoValue) }, set: { engine.setManualISOAndShutter(iso: Float($0), shutter: engine.shutterSeconds) }), in: Double(engine.minISO)...Double(engine.maxISO))
                    .tint(accent)
                autoResetButton { engine.resetAutoExposure() }
            case .shutter:
                Slider(value: Binding(get: { log2(max(engine.shutterSeconds, 1.0 / 8000.0)) }, set: { engine.setManualISOAndShutter(iso: engine.isoValue, shutter: pow(2.0, $0)) }), in: log2(engine.minShutter)...log2(engine.maxShutter))
                    .tint(accent)
                autoResetButton { engine.resetAutoExposure() }
            case .whiteBalance:
                Slider(value: Binding(get: { Double(engine.kelvinWB) }, set: { engine.setManualWhiteBalance(kelvin: Float($0)) }), in: 2500...8500, step: 100)
                    .tint(accent)
                autoResetButton { engine.resetAutoWB() }
            case .focus:
                Slider(value: Binding(get: { Double(engine.focusPosition) }, set: { engine.setManualFocus(Float($0)) }), in: 0.0...1.0)
                    .tint(accent)
                autoResetButton { engine.resetAutoFocus() }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func autoResetButton(action: @escaping () -> Void) -> some View {
        Button("AUTO", action: action)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.black)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.88), in: Capsule())
    }

    // MARK: - Bottom Shutter Deck

    private var bottomShutterDeck: some View {
        HStack {
            // Gallery thumbnail
            Button { showGallerySheet = true } label: {
                Group {
                    if let thumb = engine.lastCapturedImage {
                        Image(uiImage: thumb).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.08)
                            .overlay(
                                Image(systemName: engine.photoStorageLocation == .inApp ? "photo.stack" : "photo.on.rectangle")
                                    .foregroundColor(.gray)
                            )
                    }
                }
                .frame(width: 50, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.28), lineWidth: 1))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: engine.photoStorageLocation == .inApp ? "folder.fill" : "photo.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.white)
                        .padding(3)
                        .background(Color.black.opacity(0.72), in: Circle())
                        .padding(2)
                }
            }

            Spacer()

            // Tactile brand shutter button (Leica Red-Ring / Hasselblad Orange)
            ZStack {
                Circle()
                    .stroke(engine.isRecordingPano ? gold : (engine.brandSystem == .leica ? leicaRed : Color.white.opacity(0.88)), lineWidth: 3.2)
                    .frame(width: 72, height: 72)
                Circle()
                    .fill(engine.isRecordingPano ? Color.red : (engine.brandSystem == .leica ? .white : hassleOrange))
                    .frame(width: engine.isRecordingPano ? 34 : 58, height: engine.isRecordingPano ? 34 : 58)
                    .clipShape(RoundedRectangle(cornerRadius: engine.isRecordingPano ? 8 : 30))
                    .overlay(
                        Circle()
                            .stroke(engine.brandSystem == .leica && !engine.isRecordingPano ? leicaRed.opacity(0.3) : .clear, lineWidth: 1.5)
                    )
                    .scaleEffect(engine.isCapturing ? 0.88 : 1.0)
                    .animation(.easeOut(duration: 0.14), value: engine.isCapturing)
            }
            .contentShape(Circle())
            .onTapGesture { engine.triggerShutter() }
            .onLongPressGesture(minimumDuration: 0.65) { triggerBootCeremony() }

            Spacer()

            if engine.brandSystem == .leica {
                // Magic-Wand Filter/Beauty toggle (native rear & Leica control)
                Button {
                    SoundAndHapticsManager.shared.tick()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                        showEffectsPanel.toggle()
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(showEffectsPanel || engine.beautySettings.isActive ? leicaRed : .white.opacity(0.88))
                        Text("效果")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundColor(showEffectsPanel ? gold : .gray)
                    }
                    .frame(width: 50, height: 50)
                    .background(Color.white.opacity(showEffectsPanel ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(showEffectsPanel ? leicaRed.opacity(0.8) : Color.white.opacity(0.14), lineWidth: 0.9))
                }
            } else {
                // Hasselblad AI Color Quick Switcher
                Menu {
                    ForEach(AIColorStyle.allCases) { style in
                        Button {
                            engine.selectedPreset = style.linkedPreset
                            engine.showBanner("AI 色彩：\(style.title)")
                        } label: {
                            Label("\(style.title) · \(style.subtitle)", systemImage: engine.selectedPreset == style.linkedPreset ? "checkmark" : "paintpalette")
                        }
                    }
                    Divider()
                    Button { triggerBootCeremony() } label: {
                        Label("重播开机光影", systemImage: "sparkles")
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text("H").font(.system(size: 18, weight: .bold, design: .serif)).foregroundColor(hassleOrange)
                        Text("v\(appVersion)").font(.system(size: 8, weight: .semibold)).foregroundColor(gold)
                    }
                    .frame(width: 50, height: 50)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.14), lineWidth: 0.8))
                }
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private var permissionOverlay: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.fill").font(.largeTitle).foregroundColor(accent)
            Text("请在系统设置中开启相机权限").font(.headline).foregroundColor(.white)
            Button("前往设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(accent, in: Capsule())
            .foregroundColor(.white)
        }
        .padding(24)
        .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
    }

    private func manualValueLabel(for control: ManualControlType) -> String {
        switch control {
        case .ev: return String(format: "%+.1f", engine.evBias)
        case .iso: return engine.isAutoExposure ? "AUTO" : "\(Int(engine.isoValue))"
        case .shutter: return engine.isAutoExposure ? "AUTO" : formatShutterShort(engine.shutterSeconds)
        case .whiteBalance: return engine.isAutoWB ? "AUTO" : "\(Int(engine.kelvinWB))K"
        case .focus: return engine.isAutoFocus ? "AF" : String(format: "%.2f", engine.focusPosition)
        }
    }

    private func formatShutterShort(_ sec: Double) -> String {
        if sec >= 1.0 { return String(format: "%.1fs", sec) }
        guard sec > 0 else { return "AUTO" }
        return "1/\(max(1, Int(round(1.0 / sec))))"
    }
}

private extension View {
    @ViewBuilder
    func colorInvertIf(_ active: Bool) -> some View {
        if active { self.colorInvert() } else { self }
    }
}

struct ViewfinderGridOverlay: Shape {
    let style: GridStyle

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch style {
        case .none:
            break
        case .ruleOfThirds:
            for i in 1...2 {
                let x = rect.width * CGFloat(i) / 3.0
                path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: rect.height))
                let y = rect.height * CGFloat(i) / 3.0
                path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: rect.width, y: y))
            }
        case .goldenRatio:
            for f: CGFloat in [0.382, 0.618] {
                path.move(to: CGPoint(x: rect.width * f, y: 0)); path.addLine(to: CGPoint(x: rect.width * f, y: rect.height))
                path.move(to: CGPoint(x: 0, y: rect.height * f)); path.addLine(to: CGPoint(x: rect.width, y: rect.height * f))
            }
        case .crosshair:
            let cx = rect.midX; let cy = rect.midY
            path.move(to: CGPoint(x: cx - 18, y: cy)); path.addLine(to: CGPoint(x: cx + 18, y: cy))
            path.move(to: CGPoint(x: cx, y: cy - 18)); path.addLine(to: CGPoint(x: cx, y: cy + 18))
        }
        return path
    }
}

struct HorizonLevelOverlay: View {
    let rollDegrees: Double
    let isLevel: Bool
    let accent: Color

    var body: some View {
        ZStack {
            HStack(spacing: 42) {
                Rectangle().fill(Color.white.opacity(0.55)).frame(width: 14, height: 1)
                Rectangle().fill(Color.white.opacity(0.55)).frame(width: 14, height: 1)
            }
            Rectangle()
                .fill(isLevel ? accent : Color.white.opacity(0.85))
                .frame(width: 36, height: isLevel ? 2.0 : 1.2)
                .rotationEffect(.degrees(-rollDegrees))
        }
        .allowsHitTesting(false)
    }
}
