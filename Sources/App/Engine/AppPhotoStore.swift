import Foundation
import UIKit

/// Metadata record for a photo stored inside the app sandbox.
struct StoredPhotoRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let createdAt: Date
    let imageFilename: String
    let baseFilename: String?
    let thumbFilename: String
    let rawFilename: String?
    let videoFilename: String?
    let watermarkStyle: WatermarkStyle
    let meta: CapturedPhotoMeta
}

/// Manages local sandbox storage for captured photos so the app does not write
/// to the system Photos library unless the user opts in.
final class AppPhotoStore {
    static let shared = AppPhotoStore()

    private let ioQueue = DispatchQueue(label: "com.tony.leicahassle.photoStore", qos: .userInitiated)
    private let fileManager = FileManager.default
    private let indexFilename = "index.json"

    private let storageDirectory: URL = {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent(AppEdition.current.storageFolderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }()

    private var indexURL: URL {
        storageDirectory.appendingPathComponent(indexFilename)
    }

    private init() {
        ensureDirectoryExists()
    }

    private func ensureDirectoryExists() {
        if !fileManager.fileExists(atPath: storageDirectory.path) {
            try? fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        }
    }

    private func fileURL(for filename: String) -> URL {
        storageDirectory.appendingPathComponent(filename)
    }

    private func loadRecordsLocked() -> [StoredPhotoRecord] {
        ensureDirectoryExists()
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([StoredPhotoRecord].self, from: data) else {
            return []
        }
        let existing = decoded.filter { fileManager.fileExists(atPath: fileURL(for: $0.imageFilename).path) }
            .sorted { $0.createdAt > $1.createdAt }
        if existing.count != decoded.count {
            saveRecordsLocked(existing)
        }
        return existing
    }

    private func saveRecordsLocked(_ records: [StoredPhotoRecord]) {
        ensureDirectoryExists()
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    func loadRecords() -> [StoredPhotoRecord] {
        ioQueue.sync {
            loadRecordsLocked()
        }
    }

    @discardableResult
    func savePhoto(
        finalJPEGData: Data?,
        finalImage: UIImage,
        baseImage: UIImage,
        meta: CapturedPhotoMeta,
        watermarkStyle: WatermarkStyle,
        rawData: Data?,
        videoURL: URL?
    ) -> StoredPhotoRecord? {
        ioQueue.sync {
            ensureDirectoryExists()
            let id = UUID()
            let prefix = id.uuidString

            guard let finalData = finalJPEGData ?? finalImage.jpegData(compressionQuality: 0.95) else { return nil }
            let imageFilename = "\(prefix)_final.jpg"
            do {
                try finalData.write(to: fileURL(for: imageFilename), options: .atomic)
            } catch {
                return nil
            }

            let thumbFilename = "\(prefix)_thumb.jpg"
            let thumbImage = makeThumbnail(from: finalImage, maxEdge: 360)
            if let thumbData = thumbImage.jpegData(compressionQuality: 0.80) {
                try? thumbData.write(to: fileURL(for: thumbFilename), options: .atomic)
            }

            var baseFilename: String? = nil
            if let baseData = baseImage.jpegData(compressionQuality: 0.94) {
                let candidate = "\(prefix)_base.jpg"
                if (try? baseData.write(to: fileURL(for: candidate), options: .atomic)) != nil {
                    baseFilename = candidate
                }
            }

            var rawFilename: String? = nil
            if let rawData = rawData {
                let candidate = "\(prefix).dng"
                if (try? rawData.write(to: fileURL(for: candidate), options: .atomic)) != nil {
                    rawFilename = candidate
                }
            }

            var videoFilename: String? = nil
            if let videoURL = videoURL, fileManager.fileExists(atPath: videoURL.path) {
                let candidate = "\(prefix).mov"
                let destination = fileURL(for: candidate)
                try? fileManager.removeItem(at: destination)
                if (try? fileManager.copyItem(at: videoURL, to: destination)) != nil {
                    videoFilename = candidate
                }
            }

            let record = StoredPhotoRecord(
                id: id,
                createdAt: meta.timestamp,
                imageFilename: imageFilename,
                baseFilename: baseFilename,
                thumbFilename: thumbFilename,
                rawFilename: rawFilename,
                videoFilename: videoFilename,
                watermarkStyle: watermarkStyle,
                meta: meta
            )

            var records = loadRecordsLocked()
            records.insert(record, at: 0)
            saveRecordsLocked(records)
            return record
        }
    }

    func loadThumbnail(for record: StoredPhotoRecord) -> UIImage? {
        let thumbPath = fileURL(for: record.thumbFilename)
        if let data = try? Data(contentsOf: thumbPath), let image = UIImage(data: data) {
            return image
        }
        return loadFullImage(for: record)
    }

    func loadFullImage(for record: StoredPhotoRecord) -> UIImage? {
        guard let data = try? Data(contentsOf: fileURL(for: record.imageFilename)) else { return nil }
        return UIImage(data: data)
    }

    func loadBaseImage(for record: StoredPhotoRecord) -> UIImage? {
        if let baseFilename = record.baseFilename,
           let data = try? Data(contentsOf: fileURL(for: baseFilename)),
           let image = UIImage(data: data) {
            return image
        }
        return loadFullImage(for: record)
    }

    func videoURL(for record: StoredPhotoRecord) -> URL? {
        guard let videoFilename = record.videoFilename else { return nil }
        let url = fileURL(for: videoFilename)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func rawData(for record: StoredPhotoRecord) -> Data? {
        guard let rawFilename = record.rawFilename else { return nil }
        return try? Data(contentsOf: fileURL(for: rawFilename))
    }

    @discardableResult
    func delete(ids: Set<UUID>) -> [StoredPhotoRecord] {
        ioQueue.sync {
            var records = loadRecordsLocked()
            let toDelete = records.filter { ids.contains($0.id) }
            for record in toDelete {
                try? fileManager.removeItem(at: fileURL(for: record.imageFilename))
                try? fileManager.removeItem(at: fileURL(for: record.thumbFilename))
                if let base = record.baseFilename { try? fileManager.removeItem(at: fileURL(for: base)) }
                if let raw = record.rawFilename { try? fileManager.removeItem(at: fileURL(for: raw)) }
                if let video = record.videoFilename { try? fileManager.removeItem(at: fileURL(for: video)) }
            }
            records.removeAll { ids.contains($0.id) }
            saveRecordsLocked(records)
            return records
        }
    }

    private func makeThumbnail(from image: UIImage, maxEdge: CGFloat) -> UIImage {
        let width = max(1, image.size.width)
        let height = max(1, image.size.height)
        let longest = max(width, height)
        let scale = min(1.0, maxEdge / longest)
        let targetSize = CGSize(width: max(1, round(width * scale)), height: max(1, round(height * scale)))
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
