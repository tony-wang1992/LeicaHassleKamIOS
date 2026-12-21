import Foundation
import CoreMotion
import Combine

/// 60Hz smoothed roll, pitch, and yaw sensor manager for the electronic level
/// and XPAN Panorama guided sweep capture.
final class MotionLevelManager: ObservableObject {
    @Published var rollDegrees: Double = 0.0
    @Published var pitchDegrees: Double = 0.0
    @Published var yawDegrees: Double = 0.0
    @Published var isLevel: Bool = true

    private let motionManager = CMMotionManager()
    private var smoothedRoll: Double = 0.0
    private var smoothedPitch: Double = 0.0
    private let alpha: Double = 0.18
    private var referenceYaw: Double?

    func start() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let gravity = motion.gravity
            let rawRoll = atan2(gravity.x, -gravity.y) * 180.0 / .pi
            let rawPitch = atan2(gravity.z, sqrt(gravity.x * gravity.x + gravity.y * gravity.y)) * 180.0 / .pi

            self.smoothedRoll = self.smoothedRoll * (1.0 - self.alpha) + rawRoll * self.alpha
            self.smoothedPitch = self.smoothedPitch * (1.0 - self.alpha) + rawPitch * self.alpha
            self.rollDegrees = self.smoothedRoll
            self.pitchDegrees = self.smoothedPitch
            self.isLevel = abs(self.smoothedRoll) < 0.85

            let currentYaw = motion.attitude.yaw * 180.0 / .pi
            if let ref = self.referenceYaw {
                var delta = currentYaw - ref
                if delta > 180 { delta -= 360 }
                if delta < -180 { delta += 360 }
                self.yawDegrees = delta
            } else {
                self.yawDegrees = 0
            }
        }
    }

    func resetYawReference() {
        referenceYaw = motionManager.deviceMotion.map { $0.attitude.yaw * 180.0 / .pi }
        yawDegrees = 0
    }

    func clearYawReference() {
        referenceYaw = nil
        yawDegrees = 0
    }

    func stop() {
        motionManager.stopDeviceMotionUpdates()
    }
}
