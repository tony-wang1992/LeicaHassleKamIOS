import SwiftUI
import MetalKit
import CoreImage

/// High-frame-rate 60 FPS Metal viewfinder with tap-to-focus & pinch-to-zoom.
struct MetalPreviewView: UIViewRepresentable {
    let engine: CameraEngine
    let onTapToFocus: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(engine: engine, onTap: onTapToFocus)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: engine.pipeline.device)
        view.framebufferOnly = false
        view.enableSetNeedsDisplay = false
        view.isPaused = true
        view.contentMode = .scaleAspectFit
        view.clearColor = MTLClearColor(red: 0.03, green: 0.03, blue: 0.03, alpha: 1.0)
        view.delegate = context.coordinator

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tap)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        view.addGestureRecognizer(pinch)

        engine.onPreviewFrame = { [weak coordinator = context.coordinator, weak view] ciImage in
            coordinator?.latestImage = ciImage
            DispatchQueue.main.async {
                view?.draw()
            }
        }

        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}

    final class Coordinator: NSObject, MTKViewDelegate {
        let engine: CameraEngine
        let pipeline: ImageProcessingPipeline
        let commandQueue: MTLCommandQueue?
        let onTap: (CGPoint) -> Void
        var latestImage: CIImage?

        init(engine: CameraEngine, onTap: @escaping (CGPoint) -> Void) {
            self.engine = engine
            self.pipeline = engine.pipeline
            self.commandQueue = engine.pipeline.device?.makeCommandQueue()
            self.onTap = onTap
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view, view.bounds.width > 0, view.bounds.height > 0 else { return }
            let pt = gesture.location(in: view)
            let norm = CGPoint(x: pt.x / view.bounds.width, y: pt.y / view.bounds.height)
            onTap(norm)
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            if gesture.state == .began {
                engine.handlePinchZoom(scale: 1.0, began: true)
            } else if gesture.state == .changed {
                engine.handlePinchZoom(scale: gesture.scale, began: false)
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let image = latestImage,
                  let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue?.makeCommandBuffer() else {
                return
            }

            let drawableSize = view.drawableSize
            guard drawableSize.width > 0, drawableSize.height > 0 else { return }

            let scaleX = drawableSize.width / max(image.extent.width, 1)
            let scaleY = drawableSize.height / max(image.extent.height, 1)
            let scale = min(scaleX, scaleY)

            let scaledWidth = image.extent.width * scale
            let scaledHeight = image.extent.height * scale
            let offsetX = (drawableSize.width - scaledWidth) / 2.0
            let offsetY = (drawableSize.height - scaledHeight) / 2.0

            let transformed = image
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY))

            let bounds = CGRect(origin: .zero, size: drawableSize)
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

            pipeline.ciContext.render(
                transformed,
                to: drawable.texture,
                commandBuffer: commandBuffer,
                bounds: bounds,
                colorSpace: colorSpace
            )

            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}
