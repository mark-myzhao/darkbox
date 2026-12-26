import MetalKit
import SwiftUI

/// The picture on the light table. Redraws whenever its job changes.
struct MetalPicture: UIViewRepresentable {
    var job: RenderJob
    var renderer: Renderer

    func makeCoordinator() -> Coordinator { Coordinator(renderer: renderer) }

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: renderer.device)
        v.colorPixelFormat = .bgra8Unorm
        v.framebufferOnly = true
        v.enableSetNeedsDisplay = true
        v.isPaused = true
        v.delegate = context.coordinator
        v.backgroundColor = .clear
        (v.layer as? CAMetalLayer)?.colorspace = ImageLoading.sRGB
        return v
    }

    func updateUIView(_ v: MTKView, context: Context) {
        context.coordinator.job = job
        v.setNeedsDisplay()
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        let renderer: Renderer
        var job: RenderJob?
        init(renderer: Renderer) { self.renderer = renderer }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { view.setNeedsDisplay() }

        func draw(in view: MTKView) {
            guard let job, let drawable = view.currentDrawable, let commands = renderer.queue.makeCommandBuffer() else { return }
            guard (try? renderer.encode(job, into: drawable.texture, commands: commands)) != nil else { return }
            commands.present(drawable)
            commands.commit()
        }
    }
}
