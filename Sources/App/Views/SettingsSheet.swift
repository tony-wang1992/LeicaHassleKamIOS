import SwiftUI

/// Comprehensive Settings sheet covering:
/// - Edition-specific App Icon Switcher (6 Leica icons / 13 Fusion icons)
/// - Leica Device Display Identity & real EXIF Make/Model preview
/// - Leica Optics, Resolution, Sound, and Rear-Card ESP settings
/// - Hasselblad X2D II / XPAN / LUNA.4I settings (Fusion edition only)
/// - Photo Storage Location, Interaction & Ceremony, 3D `.cube` LUT Manager, Credits
struct SettingsSheet: View {
    @ObservedObject var engine: CameraEngine
    let onImportLUT: () -> Void
    let onReplayBoot: () -> Void

    @Environment(\.dismiss) private var dismiss
    private let leicaRed = Color(red: 0.886, green: 0.024, blue: 0.075)
    private let hassleOrange = Color(red: 1.0, green: 0.416, blue: 0.0)
    private let gold = Color(red: 0.96, green: 0.81, blue: 0.55)

    private var accent: Color {
        engine.brandSystem == .leica ? leicaRed : hassleOrange
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? AppEdition.current.versionTag
    }

    private let iconColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            List {
                // App Icons
                Section {
                    LazyVGrid(columns: iconColumns, spacing: 14) {
                        ForEach(AppIconOption.allCases) { option in
                            let selected = engine.activeIcon == option
                            Button { engine.setAppIcon(option) } label: {
                                VStack(spacing: 6) {
                                    ZStack(alignment: .topTrailing) {
                                        Image(option.previewAssetName)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 60, height: 60)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .stroke(selected ? accent : Color.white.opacity(0.14), lineWidth: selected ? 2.4 : 0.8)
                                            )
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 16))
                                                .foregroundColor(accent)
                                                .background(Circle().fill(Color.black))
                                                .offset(x: 5, y: -5)
                                        }
                                    }
                                    Text(option.title)
                                        .font(.caption2.weight(selected ? .bold : .regular))
                                        .foregroundColor(selected ? gold : .primary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                } header: {
                    Text("应用图标（\(AppIconOption.allCases.count) 款）")
                }

                // Leica Device Identity & EXIF
                Section {
                    Picker("水印与 EXIF 机型", selection: $engine.deviceIdentity) {
                        ForEach(LeicaDeviceIdentity.allCases) { identity in
                            Text(identity.displayName).tag(identity)
                        }
                    }
                    if engine.deviceIdentity == .custom {
                        TextField("输入自定义机型名称", text: $engine.customDeviceName)
                            .autocorrectionDisabled()
                    }
                    HStack {
                        Text("EXIF Make / Model")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(engine.resolvedDeviceMake) · \(engine.resolvedDeviceName)")
                            .font(.caption2.monospaced())
                            .foregroundColor(gold)
                            .lineLimit(1)
                    }
                } header: {
                    Text("徕卡机型回显与 EXIF")
                } footer: {
                    Text("对齐 leica-camera-port-fix 的 DisplayIdentity 设计：仅调整水印展示与 JPEG 的 EXIF Make / Model 字段，保留原机影像管线。")
                }

                // Leica Camera Options
                Section("徕卡光学与背屏") {
                    Picker("默认徕卡画质", selection: $engine.leicaColorLook) {
                        ForEach(LeicaColorLook.allCases) { look in
                            Text(look.title).tag(look)
                        }
                    }
                    Picker("徕卡画幅", selection: $engine.leicaAspect) {
                        ForEach(LeicaAspectRatio.allCases) { r in
                            Text(r.displayTitle).tag(r)
                        }
                    }
                    Picker("输出分辨率", selection: $engine.leicaResolution) {
                        ForEach(LeicaResolutionMode.allCases) { res in
                            Text(res.rawValue).tag(res)
                        }
                    }
                    Picker("快门声学", selection: $engine.leicaShutterSound) {
                        ForEach(LeicaShutterSoundStyle.allCases) { s in
                            Text(s.title).tag(s)
                        }
                    }
                    Toggle("背屏补光灯常亮光环", isOn: $engine.rearFillLightHalo)
                    Toggle("背屏轻点取景拍照", isOn: $engine.rearTapToShoot)
                }

                // Hasselblad Options (Fusion Edition Only)
                if AppEdition.current.supportsHasselblad {
                    Section("哈苏机身与 LUNA（融合版专属）") {
                        Picker("X2D II 机身配色", selection: $engine.x2dTheme) {
                            ForEach(X2DBodyTheme.allCases) { t in Text(t.rawValue).tag(t) }
                        }
                        Picker("X2D II 画幅", selection: $engine.x2dAspect) {
                            ForEach(X2DAspectRatio.allCases) { r in Text(r.rawValue).tag(r) }
                        }
                        Toggle("LUNA.4I AI HDR 常驻", isOn: $engine.aiHDREnabled)
                        Toggle("夜景 ART 光轨叠加模式", isOn: $engine.nightArtLightTrails)
                        Picker("双重曝光混合模式", selection: $engine.doubleExposureBlend) {
                            ForEach(DoubleExposureBlend.allCases) { b in Text(b.rawValue).tag(b) }
                        }
                    }
                }

                // Photo Storage
                Section {
                    Picker("存储位置", selection: $engine.photoStorageLocation) {
                        ForEach(PhotoStorageLocation.allCases) { loc in Text(loc.title).tag(loc) }
                    }
                } header: {
                    Text("照片存储")
                } footer: {
                    Text("\(engine.photoStorageLocation.descriptionText)。App 内已保存 \(engine.inAppPhotos.count) 张照片。")
                }

                // Interaction & Ceremony
                Section("仪式感与取景辅助") {
                    Picker("横竖屏拍摄模式", selection: $engine.orientationMode) {
                        ForEach(ShootingOrientationMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Picker("构图辅助网格", selection: $engine.gridStyle) {
                        ForEach(GridStyle.allCases) { g in Text(g.rawValue).tag(g) }
                    }
                    Toggle("60 Hz 电子水平仪", isOn: $engine.showLevel)
                    Toggle("机械快门 / 对焦音效", isOn: $engine.soundEnabled)
                    Toggle("触感震动反馈", isOn: $engine.hapticsEnabled)
                    Toggle("AI 音量按键（+光圈 / -拍照）", isOn: $engine.aiKeysEnabled)
                    Picker("倒计时快门", selection: $engine.selfTimer) {
                        ForEach(SelfTimerOption.allCases) { t in Text(t.label).tag(t) }
                    }
                    Button(action: onReplayBoot) {
                        Label("重播冷启动开机光影动画", systemImage: "sparkles").foregroundColor(gold)
                    }
                }

                // 3D LUT Management
                Section("3D LUT 色彩管理") {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { onImportLUT() }
                    } label: {
                        Label("导入 .cube 3D LUT（单次最多 10 个）", systemImage: "cube.transparent")
                            .foregroundColor(accent)
                    }
                    if engine.customPresets.isEmpty {
                        Text("暂无已导入的自定义 3D LUT").font(.caption).foregroundColor(.secondary)
                    } else {
                        ForEach(engine.customPresets) { preset in
                            HStack {
                                Image(systemName: "cube.fill").foregroundColor(accent)
                                Text(preset.title).font(.subheadline)
                                Spacer()
                                Button(role: .destructive) { engine.deleteCustomLUT(preset) } label: {
                                    Image(systemName: "trash").font(.caption)
                                }
                            }
                        }
                    }
                }

                // Credits
                Section("关于与致谢") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(AppEdition.current.appDisplayName) · v\(appVersion)")
                            .font(.subheadline.weight(.semibold))
                        Text(AppEdition.current == .fusion
                             ? "双品牌融合版 · Leica Optics × Hasselblad X2D / XPAN"
                             : "单独徕卡版 · Native iOS Leica Experience")
                            .font(.caption)
                            .foregroundColor(gold)
                        Text("参考项目：\n• ziyuan-404/leica-camera-port-fix（基础模块作者：酷安 kobbin）\n• HassleKamIOS / Bai-2008/Hassle-Kam-CN（原作风格：Yume. System）\n说明：Leica、Hasselblad、XPAN、X2D 等商标归各自权利人所有，本项目为非官方原生 iOS 摄影工具重构。")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .padding(.top, 2)
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("相机设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.foregroundColor(accent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
