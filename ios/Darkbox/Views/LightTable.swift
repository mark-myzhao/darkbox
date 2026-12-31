import SwiftUI
import UIKit

/// The pictures on the viewing table, which scrolls up and down. They can be picked up and laid somewhere else.
struct LightTable: UIViewRepresentable {
    var layout: TableLayout
    var loupeStrength: Double
    /// Space at the top and the bottom that keys may cover.
    var insets: UIEdgeInsets
    var actions: Actions

    struct Actions {
        var picture: (Frame, _ isSharp: Bool) async -> CGImage?
        var describe: (Frame) -> String
        var open: (Frame) -> Void
        var move: (SlidePlace) -> Void
        var tapTable: () -> Void
        var setLoupeStrength: (Double) -> Void
    }

    func makeUIView(context: Context) -> LightTableView { LightTableView(actions: actions) }

    func updateUIView(_ v: LightTableView, context: Context) {
        v.actions = actions
        v.insets = insets
        v.layout = layout
        if !v.isTurningRing { v.loupeStrength = loupeStrength }
    }
}

final class LightTableView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var actions: LightTable.Actions
    var insets = UIEdgeInsets.zero { didSet { if insets != oldValue { changeInsets() } } }
    var layout = TableLayout() { didSet { if layout != oldValue { placeAll() } } }
    var loupeStrength = 1.0 { didSet { if loupeStrength != oldValue { changeStrength() } } }

    private let scroll = UIScrollView()
    private let table = UIView()
    private let loupe = LoupeView()
    private var marks: [UILabel] = []
    /// Only the pictures on the screen and just around it.
    private var slides: [UUID: SlideView] = [:]
    /// Where the finger is that turns the loupe's ring, as an angle around the loupe.
    private var ringAngle: CGFloat?
    var isTurningRing: Bool { ringAngle != nil }
    /// From the finger that moves the loupe to the loupe's middle.
    private var loupeGrip = CGPoint.zero
    private var lifted: (slide: SlideView, grip: CGPoint)?
    private var fittedSize = CGSize.zero
    /// Makes the table as wide as the screen.
    private var scale: CGFloat { fittedSize.width / TableLayout.width }

    init(actions: LightTable.Actions) {
        self.actions = actions
        super.init(frame: .zero)
        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.addSubview(table)
        addSubview(scroll)
        loupe.onLoad = { [weak self] in self?.updateLoupe() }
        loupe.onActivate = { [weak self] in
            guard let self else { return }
            glideLoupe(out: !loupe.isInUse)
        }
        loupe.onNextStrength = { [weak self] in
            guard let self else { return }
            self.actions.setLoupeStrength(LoupeView.strength(after: loupeStrength))
        }
        addSubview(loupe)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        scroll.addGestureRecognizer(tap)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.3
        hold.delegate = self
        scroll.addGestureRecognizer(hold)
        let drag = UIPanGestureRecognizer(target: self, action: #selector(loupeDragged))
        drag.maximumNumberOfTouches = 1     // a second finger would make it jump
        loupe.addGestureRecognizer(drag)
        loupe.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(loupeTapped)))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Laying out

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != fittedSize, bounds.width > 0 else { return }
        fittedSize = bounds.size
        scroll.frame = bounds
        loupe.isInUse = false
        loupe.center = loupeCorner
        scroll.contentOffset = CGPoint(x: 0, y: -insets.top)
        placeAll()
    }

    private func changeInsets() {
        scroll.contentInset = insets
        if !loupe.isInUse { loupe.center = loupeCorner }
    }

    private func placeAll() {
        guard fittedSize != .zero else { return }
        table.bounds.size = layout.size
        table.transform = CGAffineTransform(scaleX: scale, y: scale)
        let height = layout.size.height * scale
        table.center = CGPoint(x: bounds.midX, y: height / 2)
        // The table gets shorter when its lowest picture is laid further up. What is on the screen must not jump then,
        // unless nothing would be left on it.
        let visibleTop = scroll.contentOffset.y + insets.top, visibleEnd = scroll.contentOffset.y + bounds.height - insets.bottom
        scroll.contentSize = CGSize(width: bounds.width, height: height > visibleTop ? max(height, visibleEnd) : height)
        marks.forEach { $0.removeFromSuperview() }
        marks = layout.groups.map { group in
            let mark = UILabel()
            mark.attributedText = Self.heading(of: group)
            mark.accessibilityLabel = [group.name, group.date?.formatted(.dateTime.year().month(.wide).day().locale(Localization.shared.language.locale))].compactMap { $0 }.joined(separator: "，")
            mark.accessibilityTraits = .header
            mark.frame = CGRect(x: group.origin.x, y: group.origin.y + 12, width: TableLayout.width - 2 * group.origin.x, height: 32)
            table.addSubview(mark)
            return mark
        }
        showVisibleSlides()
    }

    private static func heading(of group: TableLayout.Group) -> NSAttributedString {
        func part(_ text: String, size: CGFloat, opacity: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [
                .font: UIFont(name: "BricolageGrotesque-Bold", size: size) ?? .boldSystemFont(ofSize: size),
                .foregroundColor: UIColor(hex: 0x0E0E0E).withAlphaComponent(opacity),
            ])
        }
        let text = NSMutableAttributedString(attributedString: part(group.name, size: 24, opacity: 1))
        if let date = group.date {
            let day = Calendar.current.dateComponents([.month, .day], from: date)
            text.append(part(String(format: "  %02d.%02d", day.month ?? 0, day.day ?? 0), size: 13, opacity: 0.5))
        }
        return text
    }

    /// Lays out what is on the screen, and lets go of what is not.
    private func showVisibleSlides() {
        guard fittedSize != .zero else { return }
        let area = table.convert(scroll.bounds, from: scroll).insetBy(dx: -TableLayout.cell / 2, dy: -TableLayout.cell / 2)
        var gone = slides
        for (order, slide) in layout.slides.enumerated() where area.intersects(slide.rect) {
            let view = gone.removeValue(forKey: slide.frame.id) ?? makeSlide()
            slides[slide.frame.id] = view
            if view !== lifted?.slide { view.center = slide.center }
            view.layer.zPosition = CGFloat(order)
            view.show(slide.frame, describe: actions.describe) { [actions] in await actions.picture($0, false) }
        }
        for (id, view) in gone where view !== lifted?.slide {
            slides[id] = nil
            view.removeFromSuperview()
        }
        updateLoupe()
    }

    private func makeSlide() -> SlideView {
        let view = SlideView(frame: CGRect(x: 0, y: 0, width: TableLayout.cell, height: TableLayout.cell))
        view.onLoad = { [weak self] in self?.updateLoupe() }
        view.onActivate = { [weak self] in self?.actions.open($0) }
        view.accessibilityCustomActions = nudges(of: view)
        table.addSubview(view)
        return view
    }

    /// Ways to move a picture without dragging it.
    private func nudges(of view: SlideView) -> [UIAccessibilityCustomAction] {
        let step = TableLayout.cell / 2
        let ways: [(name: String, x: CGFloat, y: CGFloat)] = [
            (tr("往左挪"), -step, 0), (tr("往右挪"), step, 0), (tr("往上挪"), 0, -step), (tr("往下挪"), 0, step),
        ]
        return ways.map { way in
            UIAccessibilityCustomAction(name: way.name) { [weak self, weak view] _ in
                guard let self, let view, let frame = view.picture else { return false }
                let target = TableLayout.clamped(CGPoint(x: view.center.x + way.x, y: view.center.y + way.y))
                guard target != view.center, let place = layout.place(of: frame, at: target) else { return false }
                actions.move(place)
                scroll.scrollRectToVisible(table.convert(view.frame.offsetBy(dx: way.x, dy: way.y), to: scroll), animated: false)
                return true
            }
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { showVisibleSlides() }

    // MARK: Touching pictures

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        if let slide = layout.slide(at: tap.location(in: table)) { actions.open(slide.frame) } else { actions.tapTable() }
    }

    /// A touch that stops the moving table is not a tap on a picture.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(recognizer is UITapGestureRecognizer) || !scroll.isDecelerating
    }

    /// A finger that rests on the empty table must not keep it from moving.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        !(recognizer is UILongPressGestureRecognizer) || layout.slide(at: recognizer.location(in: table)) != nil
    }

    /// Picks a picture up, moves it, and lays it down.
    @objc private func held(_ hold: UILongPressGestureRecognizer) {
        let point = hold.location(in: table)
        switch hold.state {
        case .began:
            guard let id = layout.slide(at: point)?.frame.id, let slide = slides[id] else { return }
            lifted = (slide, CGPoint(x: slide.center.x - point.x, y: slide.center.y - point.y))
            slide.layer.zPosition = CGFloat(layout.slides.count)
            slide.lift(around: CGPoint(x: point.x - slide.center.x, y: point.y - slide.center.y))
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .changed:
            guard let lifted else { return }
            lifted.slide.center = TableLayout.clamped(CGPoint(x: point.x + lifted.grip.x, y: point.y + lifted.grip.y))
            updateLoupe()
        case .ended, .cancelled, .failed:
            guard let (slide, _) = lifted else { return }
            lifted = nil
            slide.layDown()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            let start = layout.slides.first { $0.frame == slide.picture }?.center
            if slide.center != start, let frame = slide.picture, let place = layout.place(of: frame, at: slide.center) {
                actions.move(place)
            } else {
                showVisibleSlides()
            }
        default: break
        }
    }

    // MARK: The loupe

    /// Where its middle is while it rests: above the keys, with about a third of it on the screen.
    private var loupeCorner: CGPoint {
        let visible: CGFloat = 74
        return CGPoint(x: bounds.maxX - visible + LoupeView.diameter / 2, y: bounds.maxY - insets.bottom - LoupeView.diameter / 2)
    }

    /// Where its middle may be let go. Anywhere else it goes back to its corner.
    private var loupeArea: CGRect {
        let edge: CGFloat = 44
        return bounds.inset(by: insets).inset(by: UIEdgeInsets(top: edge, left: edge, bottom: 0, right: edge))
    }

    /// The middle of the picture that is nearest to the middle of the screen, where often only a gap is.
    private var loupeTarget: CGPoint {
        let middle = CGPoint(x: bounds.midX, y: bounds.midY), start = table.convert(middle, from: self)
        func distance(_ slide: TableLayout.Slide) -> CGFloat { hypot(slide.center.x - start.x, slide.center.y - start.y) }
        guard let nearest = layout.slides.min(by: { distance($0) < distance($1) }) else { return middle }
        let target = table.convert(nearest.center, to: self)
        return loupeArea.contains(target) ? target : middle
    }

    /// Takes the loupe to a picture, or back to its corner.
    private func glideLoupe(out: Bool) {
        let target = out ? loupeTarget : loupeCorner
        if out { placeLoupeKey(for: target) }
        scroll.isUserInteractionEnabled = false     // the second tap of two must not open the picture below
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.32, delay: 0, options: .curveEaseOut) { [self] in
            loupe.center = target
            updateLoupe()
            loupe.isInUse = out
        } completion: { [scroll] _ in
            scroll.isUserInteractionEnabled = true
        }
    }

    @objc private func loupeTapped() {
        if !loupe.isInUse { glideLoupe(out: true) }
    }

    private func changeStrength() {
        loupe.setStrength(loupeStrength)
        updateLoupe()
    }

    /// A finger on the ring turns it, which sets the strength. Anywhere else, or while the loupe rests, it moves the loupe.
    @objc private func loupeDragged(_ pan: UIPanGestureRecognizer) {
        let point = pan.location(in: self), hasEnded = pan.state == .ended || pan.state == .cancelled
        if pan.state == .began {
            let move = pan.translation(in: self), start = CGPoint(x: point.x - move.x, y: point.y - move.y)
            ringAngle = loupe.isInUse ? loupe.ringAngle(at: start) : nil
            loupeGrip = CGPoint(x: loupe.center.x - start.x, y: loupe.center.y - start.y)
        }
        if let ringAngle {
            turnRing(from: ringAngle, to: loupe.angle(at: point), hasEnded: hasEnded)
        } else {
            moveLoupe(to: CGPoint(x: point.x + loupeGrip.x, y: point.y + loupeGrip.y), hasEnded: hasEnded)
        }
    }

    private func turnRing(from last: CGFloat, to angle: CGFloat, hasEnded: Bool) {
        loupeStrength = LoupeView.strength(loupeStrength, turnedBy: remainder(angle - last, 2 * .pi))
        ringAngle = hasEnded ? nil : angle
        if hasEnded {
            loupeStrength = (loupeStrength * 10).rounded() / 10     // as the key shows it
            actions.setLoupeStrength(loupeStrength)
        }
    }

    private func placeLoupeKey(for center: CGPoint) {
        loupe.placeKey(onLeft: center.x + LoupeView.diameter / 2 > bounds.maxX)
    }

    private func moveLoupe(to point: CGPoint, hasEnded: Bool) {
        loupe.center = point
        placeLoupeKey(for: point)
        updateLoupe()
        if !loupe.isInUse { UIView.animate(withDuration: 0.2) { self.loupe.isInUse = true } }
        if hasEnded, !loupeArea.contains(point) { glideLoupe(out: false) }
    }

    /// Lays the pictures below the loupe out in it. Also while it rests, so that they are in place when it glides out.
    private func updateLoupe() {
        let point = table.convert(loupe.center, from: self)
        loupe.show(Array(slides.values), around: point, scale: scale * CGFloat(loupeStrength)) { [actions] in await actions.picture($0, true) }
    }
}

/// One piece of film on the table.
final class SlideView: UIView {
    private(set) var picture: Frame?
    private let film = UIImageView()
    private var loading: Task<Void, Never>?
    var onLoad: () -> Void = {}
    var onActivate: (Frame) -> Void = { _ in }
    var image: UIImage? { film.image }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        film.layer.shadowOpacity = 0.28
        film.layer.shouldRasterize = true       // the shadow follows the holes in the film, which is slow to draw
        film.layer.rasterizationScale = 3
        addSubview(film)
        film.layer.shadowRadius = Self.shadow.radius
        film.layer.shadowOffset = Self.shadow.offset
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func removeFromSuperview() {
        loading?.cancel()
        super.removeFromSuperview()
    }

    func show(_ frame: Frame, describe: (Frame) -> String, load: @escaping (Frame) async -> CGImage?) {
        guard frame != picture else { return }
        picture = frame
        accessibilityLabel = describe(frame)
        loading?.cancel()
        loading = Task {
            guard let new = await load(frame), !Task.isCancelled else { return }
            let isFirst = film.image == nil
            film.image = UIImage(cgImage: new)
            film.frame = Self.fit(new, in: bounds)
            onLoad()
            guard isFirst else { return }
            film.alpha = 0
            UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) { self.film.alpha = 1 }
        }
    }

    static func fit(_ image: CGImage, in area: CGRect) -> CGRect {
        let k = min(area.width / CGFloat(image.width), area.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * k, height: CGFloat(image.height) * k)
        return CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }

    private static let shadow = (radius: 2.5, offset: CGSize(width: 0, height: 2))
    private static let liftedShadow = (radius: 9.0, offset: CGSize(width: 0, height: 9))

    /// Makes the picture a little larger. The point under the finger, measured from the middle, stays where it is.
    func lift(around finger: CGPoint) {
        let growth = 0.06
        move(to: CGAffineTransform(translationX: -finger.x * growth, y: -finger.y * growth).scaledBy(x: 1 + growth, y: 1 + growth),
             shadow: Self.liftedShadow)
    }

    func layDown() { move(to: .identity, shadow: Self.shadow) }

    private func move(to transform: CGAffineTransform, shadow: (radius: Double, offset: CGSize)) {
        let duration = 0.2
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]) {
            self.transform = transform
        }
        for key in ["shadowRadius", "shadowOffset"] {
            let change = CABasicAnimation(keyPath: key)
            change.fromValue = film.layer.presentation()?.value(forKey: key)
            change.duration = duration
            change.timingFunction = CAMediaTimingFunction(name: .easeOut)
            film.layer.add(change, forKey: key)
        }
        film.layer.shadowRadius = shadow.radius
        film.layer.shadowOffset = shadow.offset
    }

    override func accessibilityActivate() -> Bool {
        picture.map(onActivate)
        return picture != nil
    }
}
