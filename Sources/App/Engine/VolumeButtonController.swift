import Foundation
import AVFoundation
import MediaPlayer
import UIKit

/// Hardware volume button AI Key controller:
/// - Volume Up: cycles Aperture Starburst stop (关 -> f/1.48 -> f/2.0 -> f/2.8 -> f/4.0)
/// - Volume Down: triggers shutter capture
/// Uses an off-screen MPVolumeView slider to quietly keep volume anchored near its baseline.
final class VolumeButtonController: NSObject {
    var onVolumeUp: (() -> Void)?
    var onVolumeDown: (() -> Void)?
    var isEnabled: Bool = true {
        didSet {
            if isEnabled {
                start()
            } else {
                stop()
            }
        }
    }

    private var observation: NSKeyValueObservation?
    private var hiddenVolumeView: MPVolumeView?
    private var volumeSlider: UISlider?
    private var baselineVolume: Float = 0.5
    private var isResetting: Bool = false
    private var isListening: Bool = false

    func start() {
        guard isEnabled, !isListening else { return }
        isListening = true

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true)

            let current = session.outputVolume
            // Avoid sitting strictly at 0 or 1 so both up and down produce deltas
            self.baselineVolume = min(max(current, 0.25), 0.75)

            self.attachHiddenVolumeView()
            if abs(current - self.baselineVolume) > 0.01 {
                self.setSystemVolume(self.baselineVolume)
            }

            self.observation = session.observe(\.outputVolume, options: [.new, .old]) { [weak self] _, change in
                guard let self, self.isEnabled, !self.isResetting else { return }
                guard let newVal = change.newValue else { return }
                let diff = newVal - self.baselineVolume
                if abs(diff) < 0.01 { return }

                if diff > 0 {
                    DispatchQueue.main.async { self.onVolumeUp?() }
                } else {
                    DispatchQueue.main.async { self.onVolumeDown?() }
                }

                self.isResetting = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    self.setSystemVolume(self.baselineVolume)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        self.isResetting = false
                    }
                }
            }
        }
    }

    func stop() {
        observation?.invalidate()
        observation = nil
        isListening = false
        DispatchQueue.main.async { [weak self] in
            self?.hiddenVolumeView?.removeFromSuperview()
            self?.hiddenVolumeView = nil
            self?.volumeSlider = nil
        }
    }

    private func attachHiddenVolumeView() {
        guard hiddenVolumeView == nil else { return }
        let vv = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 1, height: 1))
        vv.alpha = 0.001
        vv.clipsToBounds = true
        if let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
           let window = windowScene.windows.first {
            window.addSubview(vv)
        }
        self.hiddenVolumeView = vv
        self.volumeSlider = vv.subviews.compactMap { $0 as? UISlider }.first
    }

    private func setSystemVolume(_ value: Float) {
        if volumeSlider == nil {
            volumeSlider = hiddenVolumeView?.subviews.compactMap { $0 as? UISlider }.first
        }
        volumeSlider?.value = value
    }

    deinit {
        stop()
    }
}
