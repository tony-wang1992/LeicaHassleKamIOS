import SwiftUI

/// Metallic light-sweep cold-start boot overlay:
/// - Leica Red Dot ceramic sweep in Leica / Standalone edition
/// - Dual-brand Hasselblad × Leica or X2D II metallic sweep in Fusion edition
struct BrandBootOverlay: View {
    let brand: CameraBrandSystem
    let onFinish: () -> Void

    @State private var sweepProgress: CGFloat = -0.6
    @State private var textOpacity: Double = 0.0
    @State private var lineScale: CGFloat = 0.0
    @State private var dotScale: CGFloat = 0.65
    @State private var didFinish: Bool = false
    @State private var finishWorkItem: DispatchWorkItem? = nil

    private let leicaRed = Color(red: 0.886, green: 0.024, blue: 0.075)
    private let hassleOrange = Color(red: 1.0, green: 0.416, blue: 0.0)
    private let gold = Color(red: 0.96, green: 0.81, blue: 0.55)

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? AppEdition.current.versionTag
    }

    private var spacedVersion: String {
        appVersion.map { String($0) }.joined(separator: " ")
    }

    var body: some View {
        ZStack {
            Color(red: 0.032, green: 0.032, blue: 0.036)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                if AppEdition.current == .leicaOnly || brand == .leica {
                    // Leica Red Dot ceramic emblem
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [leicaRed.opacity(0.32), .clear],
                                    center: .center,
                                    startRadius: 20,
                                    endRadius: 90
                                )
                            )
                            .frame(width: 160, height: 160)

                        Circle()
                            .fill(leicaRed)
                            .frame(width: 88, height: 88)
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(0.28), lineWidth: 1.2)
                            )
                            .shadow(color: leicaRed.opacity(0.45), radius: 20)

                        Text("Leica")
                            .font(.custom("Georgia-BoldItalic", size: 25))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.white.opacity(0.65), .white, .white.opacity(0.55)],
                                    startPoint: UnitPoint(x: sweepProgress, y: 0),
                                    endPoint: UnitPoint(x: sweepProgress + 0.7, y: 1)
                                )
                            )
                    }
                    .scaleEffect(dotScale)

                    if AppEdition.current == .fusion {
                        HStack(spacing: 8) {
                            Rectangle().fill(hassleOrange).frame(width: 24, height: 2.2)
                            Rectangle().fill(leicaRed).frame(width: 24, height: 2.2)
                        }
                        .scaleEffect(x: lineScale, y: 1)
                    } else {
                        Rectangle()
                            .fill(leicaRed)
                            .frame(width: 48, height: 2.2)
                            .scaleEffect(x: lineScale, y: 1)
                    }

                    VStack(spacing: 6) {
                        Text(AppEdition.current == .fusion ? "H A S S L E  ×  L E I C A" : "L E I C A   K A M")
                            .font(.system(size: 16, weight: .semibold))
                            .tracking(5.0)
                            .foregroundColor(.white.opacity(0.94))
                        Text(AppEdition.current == .fusion ? "D U A L  O P T I C S  ·  v \(spacedVersion)" : "D A S  W E S E N T L I C H E  ·  v \(spacedVersion)")
                            .font(.caption2.monospacedDigit())
                            .tracking(2.6)
                            .foregroundColor(gold.opacity(0.75))
                    }
                    .opacity(textOpacity)
                } else {
                    Text("H")
                        .font(.system(size: 72, weight: .bold, design: .serif))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white.opacity(0.45), .white, .white.opacity(0.35)],
                                startPoint: UnitPoint(x: sweepProgress, y: 0),
                                endPoint: UnitPoint(x: sweepProgress + 0.65, y: 1)
                            )
                        )
                        .shadow(color: .white.opacity(0.15), radius: 18)

                    Rectangle()
                        .fill(hassleOrange)
                        .frame(width: 46, height: 2.5)
                        .scaleEffect(x: lineScale, y: 1)

                    VStack(spacing: 6) {
                        Text("H A S S E L B L A D")
                            .font(.system(size: 17, weight: .semibold))
                            .tracking(5.5)
                            .foregroundColor(.white.opacity(0.92))
                        Text("X 2 D  II  ·  X P A N  ·  v \(spacedVersion)")
                            .font(.caption2.monospacedDigit())
                            .tracking(2.8)
                            .foregroundColor(.white.opacity(0.55))
                    }
                    .opacity(textOpacity)
                }
            }
        }
        .onAppear {
            didFinish = false
            withAnimation(.spring(response: 0.65, dampingFraction: 0.72)) {
                dotScale = 1.0
            }
            withAnimation(.easeInOut(duration: 1.25)) {
                sweepProgress = 1.2
            }
            withAnimation(.easeOut(duration: 0.55).delay(0.15)) {
                lineScale = 1.0
                textOpacity = 1.0
            }
            let item = DispatchWorkItem { completeOnce() }
            finishWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.45, execute: item)
        }
        .onDisappear {
            finishWorkItem?.cancel()
            finishWorkItem = nil
        }
        .onTapGesture {
            completeOnce()
        }
    }

    private func completeOnce() {
        guard !didFinish else { return }
        didFinish = true
        finishWorkItem?.cancel()
        finishWorkItem = nil
        onFinish()
    }
}
