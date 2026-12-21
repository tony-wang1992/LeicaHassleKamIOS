import Foundation
import CoreImage

/// Parsed 3D LUT ready to feed into `CIColorCubeWithColorSpace`.
struct ParsedCubeLUT {
    let name: String
    let dimension: Int
    let cubeData: Data
}

enum CubeLUTError: LocalizedError {
    case unreadableFile
    case missingSize
    case unsupportedSize(Int)
    case invalidDataCount(expected: Int, actual: Int)
    case limitExceeded

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return "无法读取 .cube 文件"
        case .missingSize:
            return "缺少 LUT_3D_SIZE 字段"
        case .unsupportedSize(let size):
            return "不支持的 LUT 维度：\(size)（仅支持 2~64）"
        case .invalidDataCount(let expected, let actual):
            return "LUT 数据点数不匹配（期望 \(expected)，实际 \(actual)）"
        case .limitExceeded:
            return "单次最多导入 10 个 .cube 文件"
        }
    }
}

/// Spec-compliant parser & persistent storage manager for Adobe/Resolve `.cube` 3D LUT files.
final class CubeLUTParser {
    static let maxBatchImport = 10

    static var storageDirectory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("LUTs", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func fileURL(for filename: String) -> URL {
        storageDirectory.appendingPathComponent(filename)
    }

    /// Copies a security-scoped `.cube` file into `Documents/LUTs/` and parses it.
    static func importAndPersist(from sourceURL: URL) throws -> (filename: String, lut: ParsedCubeLUT) {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let safeName = sanitizeFilename(sourceURL.lastPathComponent)
        let destURL = fileURL(for: safeName)

        let data = try Data(contentsOf: sourceURL)
        try data.write(to: destURL, options: .atomic)

        do {
            let parsed = try parse(url: destURL)
            return (safeName, parsed)
        } catch {
            try? FileManager.default.removeItem(at: destURL)
            throw error
        }
    }

    static func loadPersistedPresets() -> [FilmPreset] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: storageDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return urls
            .filter { $0.pathExtension.lowercased() == "cube" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                let displayName = extractTitle(from: url) ?? url.deletingPathExtension().lastPathComponent
                return .customLUT(name: displayName, filename: url.lastPathComponent)
            }
    }

    static func deletePersisted(filename: String) {
        let target = fileURL(for: filename)
        try? FileManager.default.removeItem(at: target)
    }

    static func parse(url: URL) throws -> ParsedCubeLUT {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            throw CubeLUTError.unreadableFile
        }

        var size: Int?
        var domainMin: (Float, Float, Float) = (0, 0, 0)
        var domainMax: (Float, Float, Float) = (1, 1, 1)
        var title = url.deletingPathExtension().lastPathComponent
        var values: [Float] = []

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }

            let upper = line.uppercased()
            if upper.hasPrefix("TITLE") {
                let cleaned = line.dropFirst(5)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if !cleaned.isEmpty { title = cleaned }
                continue
            }

            if upper.hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 2, let parsed = Int(parts[1]) {
                    size = parsed
                }
                continue
            }

            if upper.hasPrefix("DOMAIN_MIN") {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 4,
                   let r = Float(parts[1]), let g = Float(parts[2]), let b = Float(parts[3]) {
                    domainMin = (r, g, b)
                }
                continue
            }

            if upper.hasPrefix("DOMAIN_MAX") {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 4,
                   let r = Float(parts[1]), let g = Float(parts[2]), let b = Float(parts[3]) {
                    domainMax = (r, g, b)
                }
                continue
            }

            if line.first?.isLetter == true { continue }

            let parts = line.split(whereSeparator: { $0.isWhitespace })
            if parts.count >= 3,
               let r = Float(parts[0]), let g = Float(parts[1]), let b = Float(parts[2]) {
                values.append(normalize(r, min: domainMin.0, max: domainMax.0))
                values.append(normalize(g, min: domainMin.1, max: domainMax.1))
                values.append(normalize(b, min: domainMin.2, max: domainMax.2))
                values.append(1.0)
            }
        }

        guard let dim = size else { throw CubeLUTError.missingSize }
        guard dim >= 2 && dim <= 64 else { throw CubeLUTError.unsupportedSize(dim) }

        let expectedEntries = dim * dim * dim
        let actualEntries = values.count / 4
        guard actualEntries == expectedEntries else {
            throw CubeLUTError.invalidDataCount(expected: expectedEntries, actual: actualEntries)
        }

        let cubeData = values.withUnsafeBufferPointer { Data(buffer: $0) }
        return ParsedCubeLUT(name: title, dimension: dim, cubeData: cubeData)
    }

    private static func extractTitle(from url: URL) -> String? {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for line in content.components(separatedBy: .newlines).prefix(20) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.uppercased().hasPrefix("TITLE") {
                let cleaned = trimmed.dropFirst(5)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if !cleaned.isEmpty { return cleaned }
            }
        }
        return nil
    }

    private static func sanitizeFilename(_ name: String) -> String {
        let base = name.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        if base.lowercased().hasSuffix(".cube") {
            return base
        }
        return base + ".cube"
    }

    private static func normalize(_ v: Float, min: Float, max: Float) -> Float {
        let span = max - min
        guard span > 0.0001 else { return Swift.min(Swift.max(v, 0), 1) }
        return Swift.min(Swift.max((v - min) / span, 0), 1)
    }
}
