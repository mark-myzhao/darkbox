import MetalKit
import SwiftUI

extension FocusScreen {
    var name: String {
        switch self {
        case .auto: tr("自动")
        case .split: tr("裂像")
        case .prism: tr("微棱镜")
        }
    }
}

/// The live picture with a split image or microprisms in the middle.
struct FocusFinder: UIViewRepresentable {
    var camera: Camera
    var renderer: Renderer
    var screen: FocusScreen
    var magnification: Double

    func makeUIView(context: Context) -> FocusFinderView { FocusFinderView(camera: camera, renderer: renderer) }
    func updateUIView(_ v: FocusFinderView, context: Context) {
        v.screen = screen
        v.magnification = magnification
    }
}

final class FocusFinderView: MTKView, MTKViewDelegate {
    var screen = FocusScreen.split
    var magnification = 1.0
    private let camera: Camera
    private let renderer: Renderer
    private var picture: CVPixelBuffer?
    #if DEBUG
    /// Numbers for tuning. Only builds started from Xcode show them.
    private let readings = UILabel()
    private var pictures = 0, rate = 0, since = Date.now, drawingTime = 0.0
    #endif

    init(camera: Camera, renderer: Renderer) {
        self.camera = camera
        self.renderer = renderer
        super.init(frame: .zero, device: renderer.device)
        colorPixelFormat = .bgra8Unorm
        enableSetNeedsDisplay = true
        isPaused = true
        delegate = self
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        camera.showPicture = { [weak self] in self?.show($0) }
        #if DEBUG
        readings.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        readings.textColor = .white
        readings.shadowColor = .black
        addSubview(readings)
        #endif
    }

    required init(coder: NSCoder) { fatalError("not used") }

    private func show(_ new: CVPixelBuffer) {
        if picture == nil {
            let isWide = CVBufferCopyAttachment(new, kCVImageBufferColorPrimariesKey, nil) as? String == kCVImageBufferColorPrimaries_P3_D65 as String
            (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: isWide ? CGColorSpace.displayP3 : CGColorSpace.sRGB)
        }
        picture = new
        setNeedsDisplay()
        #if DEBUG
        pictures += 1
        if since.timeIntervalSinceNow < -1 {
            rate = pictures
            pictures = 0
            since = .now
        }
        #endif
    }

    private var look: FinderLook? {
        guard let picture, bounds.width > 0, bounds.height > 0 else { return nil }
        return FinderLook(screen: screen, defocus: camera.defocus, finder: bounds.size, picture: picture, magnification: magnification)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { setNeedsDisplay() }

    func draw(in view: MTKView) {
        guard let picture, let look, let drawable = currentDrawable, let commands = renderer.queue.makeCommandBuffer(),
              (try? renderer.encodeFinder(look, picture: picture, into: drawable.texture, commands: commands)) != nil else { return }
        #if DEBUG
        commands.addCompletedHandler { done in
            let time = done.gpuEndTime - done.gpuStartTime
            Task { @MainActor [weak self] in self?.drawingTime = time }
        }
        #endif
        commands.present(drawable)
        commands.commit()
        #if DEBUG
        readings.numberOfLines = 2
        readings.text = camera.readings + String(format: "\n%d fps  %.1f ms  %d px", rate, drawingTime * 1000, CVPixelBufferGetWidth(picture))
        readings.sizeToFit()
        readings.frame.origin = CGPoint(x: 10, y: bounds.height - readings.frame.height - 8)
        #endif
    }

    /// Meters at the touched point, and looks for the sharp position again. The camera's own coordinates lie on their side.
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let look else { return }
        let p = g.location(in: self)
        let x = 0.5 + (p.x / bounds.width - 0.5) * CGFloat(look.visible.x), y = 0.5 + (p.y / bounds.height - 0.5) * CGFloat(look.visible.y)
        camera.focus(at: CGPoint(x: y, y: 1 - x))
    }
}

/// The lens's focus ring. To the right is farther away.
struct FocusRing: View {
    var camera: Camera
    /// How far this drag has already turned the ring, in points.
    @State private var turned = 0.0
    @GestureState private var isDragging = false
    /// From the nearest to the farthest distance, in points.
    private static let travel = 420.0

    var body: some View {
        Ridges(turn: (camera.ring ?? 0) * Self.travel)
            .frame(height: 34)
            .machined(RoundedRectangle(cornerRadius: 5))
            .opacity(camera.ring == nil ? 0.45 : 1)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { drag in
                    turn(by: (drag.translation.width - turned) / Self.travel)
                    turned = drag.translation.width
                }
                .updating($isDragging) { _, dragging, _ in dragging = true })
            .onChange(of: isDragging) { if !isDragging { turned = 0 } }       // also when the system cancels the drag
            .accessibilityElement()
            .accessibilityLabel(tr("对焦环"))
            .accessibilityValue((camera.ring ?? 0).formatted(.percent.precision(.fractionLength(0))))
            .accessibilityAdjustableAction { turn(by: $0 == .increment ? 0.05 : -0.05) }
    }

    private func turn(by change: Double) {
        if let ring = camera.ring { camera.turnRing(to: ring + change) }
    }
}
