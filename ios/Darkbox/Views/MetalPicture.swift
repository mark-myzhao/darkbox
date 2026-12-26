import MetalKit
import SwiftUI

/// The picture on the light table.
struct MetalPicture: UIViewRepresentable {
    var job: RenderJob
    var renderer: Renderer

    func makeUIView(context: Context) -> RenderView { RenderView(renderer: renderer) }
    func updateUIView(_ v: RenderView, context: Context) { v.job = job }
}

/// Draws a picture whenever its job or its size changes.
final class RenderView: MTKView, MTKViewDelegate {
    var job: RenderJob? { didSet { setNeedsDisplay() } }
    private let renderer: Renderer

    init(renderer: Renderer) {
        self.renderer = renderer
        super.init(frame: .zero, device: renderer.device)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        enableSetNeedsDisplay = true
        isPaused = true
        delegate = self
        backgroundColor = .clear
        (layer as? CAMetalLayer)?.colorspace = ImageLoading.sRGB
    }

    required init(coder: NSCoder) { fatalError("not used") }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { setNeedsDisplay() }

    func draw(in view: MTKView) {
        guard let job, let drawable = currentDrawable, let commands = renderer.queue.makeCommandBuffer() else { return }
        guard (try? renderer.encode(job, into: drawable.texture, commands: commands)) != nil else { return }
        commands.present(drawable)
        commands.commit()
    }
}
