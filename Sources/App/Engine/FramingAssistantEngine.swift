import Foundation
import Vision
import CoreImage
import Combine

/// LUNA.FR Real-time AI Composition & Color Recommendation Assistant.
/// Runs Vision face / human / attention-saliency detection at ~4 Hz on a background queue.
final class FramingAssistantEngine: ObservableObject {
    @Published var isEnabled: Bool = false {
        didSet {
            if !isEnabled {
                DispatchQueue.main.async {
                    self.subjectBox = nil
                    self.guidanceText = ""
                    self.sceneTag = ""
                    self.recommendedPreset = nil
                }
            }
        }
    }

    /// Normalized Vision-converted bounding box in SwiftUI view coordinates (origin top-left).
    @Published var subjectBox: CGRect?
    @Published var guidanceText: String = ""
    @Published var sceneTag: String = ""
    @Published var recommendedPreset: FilmPreset?

    private let analysisQueue = DispatchQueue(label: "com.hasslekam.lunafr", qos: .utility)
    private var isAnalyzing: Bool = false
    private var lastAnalysisTime: CFAbsoluteTime = 0
    private let minInterval: CFAbsoluteTime = 0.24 // ~4 Hz

    func analyze(ciImage: CIImage, brightnessHint: Double) {
        guard isEnabled else { return }
        let now = CFAbsoluteTimeGetCurrent()
        guard !isAnalyzing, now - lastAnalysisTime >= minInterval else { return }
        isAnalyzing = true
        lastAnalysisTime = now

        // Downscale modestly for fast Vision inference
        let maxDim: CGFloat = 480
        let scale = min(1.0, maxDim / max(ciImage.extent.width, ciImage.extent.height, 1))
        let scaled = scale < 1.0
            ? ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : ciImage

        analysisQueue.async { [weak self] in
            defer { self?.isAnalyzing = false }
            guard let self, self.isEnabled else { return }

            let handler = VNImageRequestHandler(ciImage: scaled, options: [:])
            let faceReq = VNDetectFaceRectanglesRequest()
            let humanReq = VNDetectHumanRectanglesRequest()
            let saliencyReq = VNGenerateAttentionBasedSaliencyImageRequest()

            do {
                try handler.perform([faceReq, humanReq, saliencyReq])
            } catch {
                return
            }

            let faces = faceReq.results ?? []
            let humans = humanReq.results ?? []
            let salient = saliencyReq.results?.first?.salientObjects ?? []

            var box: CGRect?
            var tag = "构图分析"
            var guidance = "水平稳定 · 尝试三分法构图"
            var preset: FilmPreset = .realColor

            if let primaryFace = faces.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }) {
                box = self.convertVisionRect(primaryFace.boundingBox)
                tag = "人像主体"
                preset = .vivoZeiss
                let center = CGPoint(x: box!.midX, y: box!.midY)
                guidance = self.compositionTip(for: center, prefix: "人像优先 · 推荐 vivo 蔡司")
            } else if let primaryHuman = humans.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }) {
                box = self.convertVisionRect(primaryHuman.boundingBox)
                tag = "人物场景"
                preset = .portra400
                let center = CGPoint(x: box!.midX, y: box!.midY)
                guidance = self.compositionTip(for: center, prefix: "纪实人像 · 推荐 Portra 400")
            } else if let primarySalient = salient.max(by: { $0.confidence < $1.confidence }) {
                box = self.convertVisionRect(primarySalient.boundingBox)
                let center = CGPoint(x: box!.midX, y: box!.midY)
                if brightnessHint < 0.28 {
                    tag = "弱光氛围"
                    preset = .cinestill800T
                    guidance = self.compositionTip(for: center, prefix: "夜景光感 · 推荐 CineStill 800T")
                } else if brightnessHint > 0.68 {
                    tag = "明亮风光"
                    preset = .velvia50
                    guidance = self.compositionTip(for: center, prefix: "高动态场景 · 推荐 Velvia 50")
                } else {
                    tag = "主体聚焦"
                    preset = .hassleCinema
                    guidance = self.compositionTip(for: center, prefix: "电影构图 · 推荐 哈苏电影")
                }
            } else if brightnessHint < 0.25 {
                tag = "夜景建议"
                preset = .cinestill800T
                guidance = "弱光环境 · 建议切换夜景 ART 或 800T"
            } else {
                tag = "宽幅视野"
                preset = .xpanChrome
                guidance = "构图均衡 · 推荐 XPAN 正片 / 哈苏电影"
            }

            DispatchQueue.main.async {
                guard self.isEnabled else { return }
                self.subjectBox = box
                self.sceneTag = tag
                self.guidanceText = guidance
                self.recommendedPreset = preset
            }
        }
    }

    private func convertVisionRect(_ r: CGRect) -> CGRect {
        // Vision uses bottom-left origin; SwiftUI uses top-left origin.
        CGRect(x: r.minX, y: 1.0 - r.maxY, width: r.width, height: r.height)
    }

    private func compositionTip(for center: CGPoint, prefix: String) -> String {
        if center.x < 0.24 {
            return "\(prefix) · 向左轻移"
        } else if center.x > 0.76 {
            return "\(prefix) · 向右轻移"
        } else if center.y < 0.24 {
            return "\(prefix) · 略微仰拍"
        } else if center.y > 0.78 {
            return "\(prefix) · 略微俯拍"
        } else {
            return "\(prefix) · 机位理想"
        }
    }
}
