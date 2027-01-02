import SwiftUI

/// The picture on the whole screen, as it would be saved, or the negative if it is not developed yet.
/// A sideways swipe shows the next picture, a downward one goes back. So does a tap, if it was opened from the viewing table.
struct LargeView: View {
    @Environment(Darkroom.self) private var room
    @State private var drag = CGSize.zero
    @State private var isZoomed = false
    /// The picture that was circled here. Its circle is drawn, and fades away.
    @State private var circled: UUID?
    @State private var lastDeletion = Date.distantPast

    var body: some View {
        ZStack {
            Color(hex: 0x0B0A09).opacity(room.isViewing ? 0.9 : 1)      // the viewing table shows through
            if let renderer = room.renderer {
                ZoomPicture(job: room.enlargedJob(), renderer: renderer, onSwipe: { drag = $0 }, onSwipeEnd: finish, onHold: hold,
                            onZoom: { isZoomed = $0 }, onPinchOut: close, onTap: room.isViewing ? close : nil)
                    .overlay { drawnCircle }
                    .offset(drag)
                    .opacity(max(0.35, 1 - drag.height / 400))
                    .accessibilityElement()
                    .accessibilityLabel(room.frame?.exposure == nil ? tr("成片大图") : tr("负片大图，还没冲扫"))
                    .accessibilityAddTraits(.isImage)
                    .accessibilityAction(named: tr("下一张")) { room.step(1) }
                    .accessibilityAction(named: tr("上一张")) { room.step(-1) }
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottomTrailing) { if !isZoomed { keys.transition(.opacity) } }
        .animation(.easeInOut(duration: 0.18), value: isZoomed)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .statusBarHidden()
        .accessibilityAction(.escape, close)
        // The swiped picture stays where it was let go until the next one is there.
        .onChange(of: room.image.map { ObjectIdentifier($0) }) { if room.image != nil { drag = .zero } }
        .onChange(of: room.problem, initial: true) { if room.problem != nil, room.image == nil { close() } }      // it cannot be opened
    }

    private var keys: some View {
        HStack(spacing: 10) {
            if let frame = room.frame, frame.exposure == nil {
                Group {
                    Button { circle(frame) } label: { WaxIcon(isOn: frame.isCircled).scaleEffect(1.25).roundKeyFace(size: 56, isOn: frame.isCircled) }
                        .buttonStyle(ShutterStyle())
                        .accessibilityLabel(tr("圈出来"))
                        .accessibilityAddTraits(frame.isCircled ? .isSelected : [])
                    if room.isViewing {
                        RoundKey(icon: "slider.horizontal.3", label: tr("调整这一张"), size: 56) { room.workOnViewedFrame() }
                    }
                    RoundKey(icon: "trash", label: tr("删除这张"), size: 56) { delete(frame) }
                }
                .disabled(room.image == nil)        // still the previous picture is on the screen
            }
            RoundKey(icon: "xmark", label: tr("返回"), size: 56, action: close)
        }
        .environment(\.colorScheme, .dark)      // like the ground
        .padding(EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 14))
    }

    private func close() { room.isEnlarged = false }

    private func circle(_ frame: Frame) {
        room.circle([frame])
        circled = frame.isCircled ? nil : frame.id
    }

    /// The second tap of two must not delete the next picture as well.
    private func delete(_ frame: Frame) {
        guard lastDeletion.timeIntervalSinceNow < -0.6 else { return }
        lastDeletion = .now
        room.delete([frame])
    }

    @ViewBuilder private var drawnCircle: some View {
        if let frame = room.frame, frame.id == circled, let aspect = room.finishedJob()?.geometry.screenAspect {
            DrawnCircle(number: room.number(of: frame)).aspectRatio(aspect, contentMode: .fit).padding(10)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func finish() {
        if drag.height > 90 { return close() }
        if abs(drag.width) > 56, room.step(drag.width < 0 ? 1 : -1) { return }
        withAnimation(.snappy) { drag = .zero }
    }

    /// The picture develops for as long as it is held.
    private func hold(_ isHeld: Bool) {
        if isHeld, room.image != nil { room.play() } else { room.scrub(to: 1) }
    }
}

/// The circle while it is drawn, before it fades away.
private struct DrawnCircle: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    var number: Int
    @State private var isDrawn = false
    @State private var isGone = false

    var body: some View {
        WaxCircle(number: number).trim(from: 0, to: isDrawn || reducesMotion ? 1 : 0)
            .stroke(Color(WaxCircle.color), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            .opacity(isGone ? 0 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.45)) { isDrawn = true }
                withAnimation(.easeIn(duration: 0.4).delay(1)) { isGone = true }
            }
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
    var onZoom: (Bool) -> Void
    /// The picture was made smaller than the screen.
    var onPinchOut: () -> Void
    /// What a tap does instead of zooming in.
    var onTap: (() -> Void)?

    func makeUIView(context: Context) -> ZoomView { ZoomView(renderer: renderer) }

    func updateUIView(_ v: ZoomView, context: Context) {
        v.onSwipe = onSwipe
        v.onSwipeEnd = onSwipeEnd
        v.onHold = onHold
        v.onZoom = onZoom
        v.onPinchOut = onPinchOut
        v.onTap = onTap
        if let job { v.show(job) }
    }
}

private final class ZoomView: UIScrollView, UIScrollViewDelegate {
    var onSwipe: (CGSize) -> Void = { _ in }
    var onSwipeEnd: () -> Void = {}
    var onHold: (Bool) -> Void = { _ in }
    var onZoom: (Bool) -> Void = { _ in }
    var onPinchOut: () -> Void = {}
    var onTap: (() -> Void)?
    private let picture: RenderView
    private let swipe = UIPanGestureRecognizer()
    private var isSideways = false
    private var wasZoomed = false
    private var pinchedScale: CGFloat = 1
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
        pinchGestureRecognizer?.addTarget(self, action: #selector(pinched))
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

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let isZoomed = zoomScale > 1.01
        if isZoomed != wasZoomed { onZoom(isZoomed) }
        wasZoomed = isZoomed
    }

    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        switch pinch.state {
        case .changed: pinchedScale = zoomScale        // at the end it may be on its way back already
        case .ended: if pinchedScale < 0.9 { onPinchOut() }
        default: break
        }
    }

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
        if let onTap { return onTap() }
        let scale = 2.5, point = tap.location(in: picture)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}
