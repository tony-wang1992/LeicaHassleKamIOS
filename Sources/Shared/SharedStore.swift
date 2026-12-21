import Foundation
import WidgetKit
#if canImport(UIKit)
import UIKit
#endif

/// Shares the latest capture thumbnail, EXIF telemetry, device identity, and active film preset
/// between the main app and all 6 WidgetKit home screen widgets.
/// Gracefully falls back to standard storage if App Group entitlement is unavailable on sideloaded installs.
final class SharedStore {
    static let shared = SharedStore()
    static var appGroupID: String { AppEdition.current.appGroupID }

    private let snapshotKey = "leicahassle_widget_snapshot_v1"
    private let thumbFilename = "last_capture_thumb.jpg"

    private var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID)
    }

    private var defaults: UserDefaults {
        UserDefaults(suiteName: Self.appGroupID) ?? .standard
    }

    private var fallbackDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    private var thumbURL: URL {
        (containerURL ?? fallbackDirectory).appendingPathComponent(thumbFilename)
    }

    private init() {}

    func saveSnapshot(_ snapshot: WidgetSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotKey)
            defaults.synchronize()
        }
        reloadWidgets()
    }

    func loadSnapshot() -> WidgetSnapshot {
        guard let data = defaults.data(forKey: snapshotKey),
              let decoded = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return .placeholder
        }
        return decoded
    }

    func updateState(brand: CameraBrandSystem, preset: FilmPreset, bodyMode: CameraBodyMode, deviceIdentity: String) {
        var snap = loadSnapshot()
        snap.brandSystem = brand
        snap.presetKey = preset.id
        snap.presetTitle = preset.title
        snap.presetShortCode = preset.shortCode
        snap.bodyMode = bodyMode
        snap.deviceIdentity = deviceIdentity
        snap.updatedAt = Date()
        saveSnapshot(snap)
    }

    #if canImport(UIKit)
    func saveLastCapture(image: UIImage, meta: CapturedPhotoMeta) {
        let targetWidth: CGFloat = 680
        let scale = min(1.0, targetWidth / max(image.size.width, 1))
        let thumbSize = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: thumbSize)
        let thumb = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: thumbSize))
        }
        if let jpeg = thumb.jpegData(compressionQuality: 0.82) {
            try? jpeg.write(to: thumbURL, options: .atomic)
        }

        let fmt = DateFormatter()
        fmt.dateFormat = "MM·dd HH:mm"

        let preset = FilmPreset.fromKey(meta.presetKey)
        let snap = WidgetSnapshot(
            brandSystem: meta.brandSystem,
            bodyMode: meta.bodyMode,
            presetKey: meta.presetKey,
            presetTitle: meta.presetName,
            presetShortCode: preset?.shortCode ?? "LUT",
            lastExifLine: meta.exifLine,
            lastAspectLabel: meta.aspectBadge,
            lastDateString: fmt.string(from: meta.timestamp),
            deviceIdentity: meta.deviceIdentityName,
            hasPhoto: true,
            updatedAt: Date()
        )
        saveSnapshot(snap)
    }

    func loadLastCaptureImage() -> UIImage? {
        guard let data = try? Data(contentsOf: thumbURL) else { return nil }
        return UIImage(data: data)
    }
    #endif

    func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
