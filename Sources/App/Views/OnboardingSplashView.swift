import SwiftUI

/// First-launch onboarding splash with icon picker tailored to each edition:
/// - Standalone Leica Edition: 6 Leica icons + Red Dot aesthetic
/// - Fusion Edition: 13 dual-brand icons (Fusion + Leica + Hassle/Noel)
struct OnboardingSplashView: View {
    @ObservedObject var engine: CameraEngine
    let onContinue: () -> Void

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var appeared: Bool = false

    private let leicaRed = Color(red: 0.886, green: 0.024, blue: 0.075)
    private let hassleOrange = Color(red: 1.0, green: 0.416, blue: 0.0)
    private let gold = Color(red: 0.96, green: 0.81, blue: 0.55)

    private var primaryAccent: Color {
        AppEdition.current == .leicaOnly ? leicaRed : hassleOrange
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? AppEdition.current.versionTag
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: AppEdition.current == .leicaOnly
                    ? [Color(red: 0.05, green: 0.03, blue: 0.035), Color(red: 0.11, green: 0.04, blue: 0.05), Color(red: 0.02, green: 0.02, blue: 0.025)]
                    : [Color(red: 0.04, green: 0.05, blue: 0.055), Color(red: 0.08, green: 0.06, blue: 0.065), Color(red: 0.02, green: 0.02, blue: 0.025)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            if verticalSizeClass == .compact {
                HStack(spacing: 20) {
                    brandHeaderSection
                        .frame(maxWidth: .infinity)
                    VStack(spacing: 16) {
                        iconPickerSection
                        startButton
                            .padding(.horizontal, 16)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            } else {
                VStack(spacing: 22) {
                    Spacer()
                    brandHeaderSection
                    Spacer()
                    iconPickerSection
                        .padding(.horizontal, 16)
                    startButton
                        .padding(.horizontal, 28)
                        .padding(.bottom, 28)
                }
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.65, dampingFraction: 0.78)) {
                appeared = true
            }
        }
    }

    private var brandHeaderSection: some View {
        VStack(spacing: 18) {
            Image(engine.activeIcon.previewAssetName)
                .resizable()
                .scaledToFit()
                .frame(width: verticalSizeClass == .compact ? 84 : 102, height: verticalSizeClass == .compact ? 84 : 102)
                .shadow(color: primaryAccent.opacity(0.32), radius: 24, y: 8)
                .scaleEffect(appeared ? 1.0 : 0.85)
                .opacity(appeared ? 1.0 : 0.0)

            VStack(spacing: 8) {
                Text(AppEdition.current == .leicaOnly
                     ? "●  LEICA KAM · v\(appVersion)"
                     : "✦  FUSION EDITION · v\(appVersion)  ●")
                    .font(.caption2.weight(.semibold))
                    .tracking(2.4)
                    .foregroundColor(gold)

                Text(AppEdition.current == .leicaOnly ? "Leica Kam." : "Hassle × Leica")
                    .font(.system(size: verticalSizeClass == .compact ? 28 : 34, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                Text(AppEdition.current == .leicaOnly
                     ? "徕卡经典/生动 · 一瞬M9 · 人像大师镜头 · 大头贴 · 背屏ESP"
                     : "徕卡光学 × 哈苏中画幅 · XPAN 65:24 · X2D II · 一瞬M9")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.68))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                Text("基于 ziyuan-404/leica-camera-port-fix 与 HassleKamIOS 原生重构")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.42))
            }
            .opacity(appeared ? 1.0 : 0.0)
            .offset(y: appeared ? 0 : 12)
        }
    }

    private var iconPickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("选择你的专属图标（\(AppIconOption.allCases.count) 款）")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.90))
                    Spacer()
                    Text("当前：\(engine.activeIcon.title)")
                        .font(.caption2)
                        .foregroundColor(gold)
                }
                Text("随时可在「相机设置」中重新切换主屏幕图标")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.5))
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(AppIconOption.allCases) { option in
                        let isSelected = engine.activeIcon == option
                        Button {
                            engine.setAppIcon(option)
                        } label: {
                            VStack(spacing: 5) {
                                Image(option.previewAssetName)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 56, height: 56)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .stroke(isSelected ? primaryAccent : Color.white.opacity(0.14), lineWidth: isSelected ? 2.4 : 0.8)
                                    )
                                Text(option.title)
                                    .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                                    .foregroundColor(isSelected ? gold : .white.opacity(0.75))
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
        }
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var startButton: some View {
        Button {
            SoundAndHapticsManager.shared.tick()
            onContinue()
        } label: {
            HStack(spacing: 8) {
                Text("开始拍摄")
                    .font(.headline.weight(.semibold))
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                LinearGradient(
                    colors: AppEdition.current == .leicaOnly ? [leicaRed, Color(red: 0.65, green: 0.04, blue: 0.08)] : [hassleOrange, leicaRed],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: Capsule()
            )
        }
    }
}
