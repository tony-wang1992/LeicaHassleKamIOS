import SwiftUI
import UIKit

final class AppOrientationDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask = .allButUpsideDown

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientationLock
    }
}

@main
struct HassleLeicaApp: App {
    @UIApplicationDelegateAdaptor(AppOrientationDelegate.self) private var appDelegate
    @StateObject private var engine = CameraEngine()
    @State private var showBootOverlay: Bool = true
    @State private var bootPlaybackID: UUID = UUID()
    @State private var hasTriggeredColdBoot: Bool = false

    init() {
        UIApplication.shared.isIdleTimerDisabled = true
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                CameraView(
                    engine: engine,
                    isOnboardingActive: !engine.hasCompletedInitialIconSetup,
                    triggerBootCeremony: {
                        bootPlaybackID = UUID()
                        withAnimation(.easeInOut(duration: 0.25)) {
                            showBootOverlay = true
                        }
                        SoundAndHapticsManager.shared.playBootChime(brand: engine.brandSystem)
                    }
                )

                if !engine.hasCompletedInitialIconSetup {
                    OnboardingSplashView(engine: engine) {
                        withAnimation(.easeInOut(duration: 0.36)) {
                            engine.completeInitialIconSetup()
                        }
                    }
                    .transition(.opacity)
                    .zIndex(30)
                }

                if showBootOverlay {
                    BrandBootOverlay(brand: engine.brandSystem) {
                        withAnimation(.easeOut(duration: 0.34)) {
                            showBootOverlay = false
                        }
                    }
                    .id(bootPlaybackID)
                    .transition(.opacity)
                    .zIndex(40)
                }
            }
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                engine.handleDeepLink(url)
            }
            .onAppear {
                engine.applyOrientationPolicy()
                if !hasTriggeredColdBoot {
                    hasTriggeredColdBoot = true
                    SoundAndHapticsManager.shared.playBootChime(brand: engine.brandSystem)
                }
            }
        }
    }
}
