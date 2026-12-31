import SwiftUI

/// The picture on the whole screen, as it would be saved, or the negative if it is not developed yet.
/// A sideways swipe shows the next picture, a downward one goes back.
struct LargeView: View {
    @Environment(Darkroom.self) private var room
    @State private var drag = CGSize.zero

    var body: some View {
        ZStack {
            Color(hex: 0x0B0A09)
            if let renderer = room.renderer {
                ZoomPicture(job: room.enlargedJob(), renderer: renderer, onSwipe: { drag = $0 }, onSwipeEnd: finish, onHold: hold)
                    .offset(drag)
                    .opacity(max(0.35, 1 - drag.height / 400))
                    .accessibilityElement()
                    .accessibilityLabel(room.frame?.exposure == nil ? "成片大图" : "负片大图，还没冲扫")
                    .accessibilityAddTraits(.isImage)
                    .accessibilityAction(named: "下一张") { room.step(1) }
                    .accessibilityAction(named: "上一张") { room.step(-1) }
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topTrailing) { key("xmark", label: "返回", action: close) }
        .overlay(alignment: .topLeading) {
            if room.isViewing, room.frame?.exposure == nil {
                key("slider.horizontal.3", label: "调整这一张") { room.workOnViewedFrame() }
            }
        }
        .statusBarHidden()
        .accessibilityAction(.escape, close)
        // The swiped picture stays where it was let go until the next one is there.
        .onChange(of: room.image.map { ObjectIdentifier($0) }) { if room.image != nil { drag = .zero } }
        .onChange(of: room.problem, initial: true) { if room.problem != nil, room.image == nil { close() } }      // it cannot be opened
    }

    private func key(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(Color.cream)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.5), in: Circle())
        }
        .buttonStyle(.plain)
        .padding(10)
        .accessibilityLabel(label)
    }

    private func close() { room.isEnlarged = false }

    private func finish() {
        if drag.height > 90 { return close() }
        if abs(drag.width) > 56, room.step(drag.width < 0 ? 1 : -1) { return }
        withAnimation(.snappy) { drag = .zero }
    }

    /// The picture develops for as long as it is held.
    private func hold(_ isHeld: Bool) {
        if isHeld, room.image != nil { room.play() } else { room.playback.scrub(to: 1) }
    }
}

/// A picture that can be zoomed and moved. Swipes are reported only while it is not zoomed.
private struct ZoomPicture: UIViewRepresentable {
    /// Nil while a picture loads. The previous one stays until then.
    var job: RenderJob?
    var renderer: Renderer
    var onSwipe: (CGSize) -> Void
    var onSwipeEnd: () -> Void
    var onHold: (Bool) -> Void

    func makeUIView(context: Context) -> ZoomView { ZoomView(renderer: renderer) }

    func updateUIView(_ v: ZoomView, context: Context) {
        v.onSwipe = onSwipe
        v.onSwipeEnd = onSwipeEnd
        v.onHold = onHold
        if let job { v.show(job) }
    }
}

private final class ZoomView: UIScrollView, UIScrollViewDelegate {
    var onSwipe: (CGSize) -> Void = { _ in }
    var onSwipeEnd: () -> Void = {}
    var onHold: (Bool) -> Void = { _ in }
    private let picture: RenderView
    private let swipe = UIPanGestureRecognizer()
    private var isSideways = false
    private var fittedSize = CGSize.zero

    init(renderer: Renderer) {
        picture = RenderView(renderer: renderer)
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = 6
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        addSubview(picture)
        swipe.maximumNumberOfTouches = 1
        swipe.addTarget(self, action: #selector(swiped))
        addGestureRecognizer(swipe)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.38
        hold.allowableMovement = 8
        addGestureRecognizer(hold)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ job: RenderJob) {
        if job.frame.id != picture.job?.frame.id {
            fittedSize = .zero
            setNeedsLayout()
        }
        picture.job = job
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if fittedSize != bounds.size { fit() }
        picture.center = CGPoint(x: max(contentSize.width, bounds.width) / 2, y: max(contentSize.height, bounds.height) / 2)
    }

    /// Shows the whole picture.
    private func fit() {
        guard let aspect = picture.job?.geometry.screenAspect, bounds.width > 0, bounds.height > 0 else { return }
        fittedSize = bounds.size
        zoomScale = 1
        let width = min(bounds.width, bounds.height * aspect)
        picture.bounds.size = CGSize(width: width, height: width / aspect)
        contentSize = picture.bounds.size
        sharpen()
    }

    /// Draws as many pixels as the zoomed picture can show, up to a size that is easy on memory.
    private func sharpen() {
        guard let (width, height) = picture.job?.outputSize(longEdge: 3000) else { return }
        let screen = traitCollection.displayScale
        let most = Double(max(width, height)) / max(picture.bounds.width, picture.bounds.height)
        picture.contentScaleFactor = min(screen * zoomScale, max(screen, most))
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { sharpen() }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        switch recognizer {
        case swipe: zoomScale <= 1
        case panGestureRecognizer: zoomScale > 1
        default: super.gestureRecognizerShouldBegin(recognizer)
        }
    }

    @objc private func swiped() {
        switch swipe.state {
        case .began:
            let speed = swipe.velocity(in: window)
            isSideways = abs(speed.x) > abs(speed.y)
        case .changed:
            let move = swipe.translation(in: window)
            onSwipe(isSideways ? CGSize(width: move.x, height: 0) : CGSize(width: 0, height: max(0, move.y)))
        case .ended: onSwipeEnd()
        case .cancelled: onSwipe(.zero)
        default: break
        }
    }

    @objc private func held(_ hold: UILongPressGestureRecognizer) {
        switch hold.state {
        case .began: onHold(true)
        case .ended, .cancelled: onHold(false)
        default: break
        }
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard zoomScale <= 1 else { return setZoomScale(1, animated: true) }
        let scale = 2.5, point = tap.location(in: picture)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}
