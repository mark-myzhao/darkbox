import SwiftUI
import UIKit

/// The rolls and pictures on the viewing table, which scrolls up and down. Large pictures can be picked up and laid somewhere else.
struct LightTable: UIViewRepresentable {
    var layout: TableLayout
    /// The chosen pictures, or nil while none are to be chosen.
    var chosen: Set<UUID>?
    /// The key below everything, if there is one.
    var footer: String?
    var loupeStrength: Double
    /// Space at the top and the bottom that keys may cover.
    var insets: UIEdgeInsets
    var actions: Actions

    struct Actions {
        var picture: (Frame, _ isSharp: Bool) async -> CGImage?
        var describe: (Frame) -> String
        var open: (Frame) -> Void
        var move: (SlidePlace) -> Void
        /// The row or the label of a roll was touched.
        var tapRoll: (TableLayout.Group) -> Void
        /// What can be done with a roll that is laid out or was deleted.
        var menu: (Roll) -> UIMenu
        var tapFooter: () -> Void
        var tapTable: () -> Void
        var setLoupeStrength: (Double) -> Void
    }

    func makeUIView(context: Context) -> LightTableView { LightTableView(actions: actions) }

    func updateUIView(_ v: LightTableView, context: Context) {
        v.actions = actions
        v.insets = insets
        v.footerTitle = footer
        v.chosen = chosen
        v.layout = layout
        if !v.isTurningRing { v.loupeStrength = loupeStrength }
    }
}

final class LightTableView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var actions: LightTable.Actions
    var insets = UIEdgeInsets.zero { didSet { if insets != oldValue { changeInsets() } } }
    var layout = TableLayout() { didSet { if layout != oldValue { change(from: oldValue) } } }
    var chosen: Set<UUID>? { didSet { if chosen != oldValue { slides.values.forEach(markChosen) } } }
    var footerTitle: String? { didSet { if footerTitle != oldValue { placeAll() } } }
    var loupeStrength = 1.0 { didSet { if loupeStrength != oldValue { changeStrength() } } }

    private let scroll = UIScrollView()
    private let table = UIView()
    private let loupe = LoupeView()
    private let footer = UIButton(type: .system)
    private var heads: [UUID: RollHead] = [:]
    private var months: [UILabel] = []
    private var shadows: [StripShadow] = []
    /// Only the pictures on the screen and just around it.
    private var slides: [UUID: SlideView] = [:]
    /// Where the finger is that turns the loupe's ring, as an angle around the loupe.
    private var ringAngle: CGFloat?
    var isTurningRing: Bool { ringAngle != nil }
    private let loupeDrag = UIPanGestureRecognizer()
    /// Where the finger touched the loupe. The drag only begins some way from there.
    private var loupeTouch = CGPoint.zero
    /// From that finger to the loupe's middle.
    private var loupeGrip = CGPoint.zero
    private var lifted: (slide: SlideView, grip: CGPoint)?
    private var fittedSize = CGSize.zero
    private var lastMove = Date.distantPast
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
        setUpFooter()
        addSubview(scroll)
        loupe.onLoad = { [weak self] in self?.updateLoupe() }
        loupe.onActivate = { [weak self] in
            guard let self else { return }
            glideLoupe(out: !loupe.isInUse)
        }
        loupe.onAdjust = { [weak self] step in
            guard let self else { return }
            loupeStrength = LoupeView.strength(loupeStrength, changedBy: step)
            self.actions.setLoupeStrength(loupeStrength)
        }
        addSubview(loupe)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        scroll.addGestureRecognizer(tap)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.3
        hold.delegate = self
        scroll.addGestureRecognizer(hold)
        loupeDrag.addTarget(self, action: #selector(loupeDragged))
        loupeDrag.maximumNumberOfTouches = 1    // a second finger would make it jump
        loupeDrag.delegate = self
        loupe.addGestureRecognizer(loupeDrag)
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
        scrollToSpreadRoll(from: nil)
    }

    private func changeInsets() {
        scroll.contentInset = insets
        if !loupe.isInUse { loupe.center = loupeCorner }
    }

    /// What is on both tables moves to its new place, and the roll that was touched keeps its height on the screen.
    private func change(from old: TableLayout) {
        let isOther = layout.mode != old.mode, isMove = isOther || layout.spreadRoll != old.spreadRoll
        if isMove { lastMove = .now }
        let duration = isMove && window != nil && !UIAccessibility.isReduceMotionEnabled ? 0.3 : 0
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { [self] in
            placeAll()
            if isOther { scroll.contentOffset.y = -insets.top } else if isMove { scrollToSpreadRoll(from: old) }
        }
    }

    /// Shows as much as possible of the roll that is laid out. If one was touched, its label stays where it was if it can.
    private func scrollToSpreadRoll(from old: TableLayout?) {
        guard let id = layout.spreadRoll ?? old?.spreadRoll, let i = layout.groups.firstIndex(where: { $0.roll.id == id }) else { return }
        let top = layout.groups[i].y * scale, view = bounds.height - insets.bottom
        let was = old?.groups.first { $0.roll.id == id }.map { $0.y * scale } ?? top
        var offset = scroll.contentOffset.y + top - was
        if layout.spreadRoll != nil {
            let end = (i + 1 < layout.groups.count ? layout.groups[i + 1].y : layout.height) * scale
            offset = min(max(offset, end - view), top - insets.top)
        }
        scroll.contentOffset.y = max(-insets.top, min(offset, scroll.contentSize.height - view))
    }

    private func placeAll() {
        guard fittedSize != .zero else { return }
        let footerHeight: CGFloat = footerTitle == nil ? 0 : 56
        table.bounds.size = CGSize(width: TableLayout.width, height: layout.height + footerHeight)
        table.transform = CGAffineTransform(scaleX: scale, y: scale)
        let height = table.bounds.height * scale
        table.center = CGPoint(x: bounds.midX, y: height / 2)
        // The table gets shorter when its lowest picture is laid further up. What is on the screen must not jump then,
        // unless nothing would be left on it.
        let visibleTop = scroll.contentOffset.y + insets.top, visibleEnd = scroll.contentOffset.y + bounds.height - insets.bottom
        scroll.contentSize = CGSize(width: bounds.width, height: layout.mode == .circled && height > visibleTop ? max(height, visibleEnd) : height)
        placeHeads()
        placeMonths()
        placeShadows()
        UIView.performWithoutAnimation {
            footer.configuration?.title = footerTitle
            footer.isHidden = footerTitle == nil
            footer.frame = CGRect(x: 4, y: layout.height + 4, width: TableLayout.width - 8, height: 48)
        }
        showVisibleSlides()
    }

    private func placeHeads() {
        var gone = heads
        for (i, group) in layout.groups.enumerated() {
            let tilt = i.isMultiple(of: 2) ? -0.7 : 0.5, menu = group.style == .sheet || group.daysLeft != nil ? actions.menu(group.roll) : nil
            if let head = gone.removeValue(forKey: group.roll.id) {
                head.show(group, tilt: tilt, menu: menu)
            } else {
                heads[group.roll.id] = appear(RollHead(group, tilt: tilt)) { head in
                    head.show(group, tilt: tilt, menu: menu)
                    head.onTap = { [weak self, weak head] in
                        guard let self, let head else { return }
                        actions.tapRoll(head.group)
                    }
                }
            }
            heads[group.roll.id]?.layer.zPosition = CGFloat(2 * layout.slides.count)      // the pack lies over the film that leaves it
        }
        for (id, head) in gone {
            heads[id] = nil
            head.removeFromSuperview()
        }
    }

    private func placeMonths() {
        months.forEach { $0.removeFromSuperview() }
        months = layout.months.map { month in
            let isThisYear = Calendar.current.isDate(month.date, equalTo: .now, toGranularity: .year)
            let format = isThisYear ? Date.FormatStyle.dateTime.month(.wide) : .dateTime.year().month(.wide)
            return appear(UILabel()) { label in
                label.text = month.date.formatted(format.locale(Localization.shared.language.locale))
                label.font = .systemFont(ofSize: 13, weight: .bold)
                label.textColor = UIColor(hex: 0x0E0E0E).withAlphaComponent(0.6)
                label.accessibilityTraits = .header
                label.frame = CGRect(x: 16, y: month.y + 6, width: 300, height: 20)
            }
        }
    }

    private func placeShadows() {
        shadows.forEach { $0.removeFromSuperview() }
        shadows = layout.strips.map { strip in
            appear(StripShadow(size: strip.size)) { $0.frame = strip }
        }
    }

    /// Puts something new on the table, which fades in at its place if the table is changing.
    private func appear<Part: UIView>(_ part: Part, prepare: (Part) -> Void) -> Part {
        UIView.performWithoutAnimation {
            prepare(part)
            table.addSubview(part)
            part.alpha = 0
        }
        part.alpha = 1
        return part
    }

    private func setUpFooter() {
        var look = UIButton.Configuration.plain()
        look.image = UIImage(systemName: "trash", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium))
        look.imagePadding = 9
        look.baseForegroundColor = UIColor(hex: 0x0E0E0E).withAlphaComponent(0.66)
        look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var attributes = $0
            attributes.font = .systemFont(ofSize: 14, weight: .semibold)
            return attributes
        }
        footer.configuration = look
        footer.contentHorizontalAlignment = .leading
        footer.addAction(UIAction { [weak self] _ in self?.actions.tapFooter() }, for: .touchUpInside)
        table.addSubview(footer)
    }

    /// Lays out what is on the screen, and lets go of what is not.
    private func showVisibleSlides() {
        guard fittedSize != .zero else { return }
        let area = table.convert(scroll.bounds, from: scroll).insetBy(dx: -TableLayout.cell / 2, dy: -TableLayout.cell / 2)
        var gone = slides
        for (order, slide) in layout.slides.enumerated() where area.intersects(slide.rect) {
            let view = gone.removeValue(forKey: slide.frame.id) ?? makeSlide(at: slide)
            slides[slide.frame.id] = view
            if view !== lifted?.slide { view.lie(like: slide) }
            // A circle reaches over the pictures beside it.
            view.layer.zPosition = CGFloat(order) + (slide.frame.isCircled && slide.style != .prints ? CGFloat(layout.slides.count) : 0)
            view.show(slide.frame, describe: actions.describe) { [actions] in await actions.picture($0, false) }
            view.accessibilityCustomActions = slide.style == .prints ? nudges(of: view) : nil
            markChosen(view)
        }
        for (id, view) in gone where view !== lifted?.slide {
            slides[id] = nil
            view.removeFromSuperview()
        }
        updateLoupe()
    }

    private func makeSlide(at slide: TableLayout.Slide) -> SlideView {
        appear(SlideView(frame: .zero)) { view in
            view.onLoad = { [weak self] in self?.updateLoupe() }
            view.onActivate = { [weak self] in self?.actions.open($0) }
            view.lie(like: slide)
        }
    }

    private func markChosen(_ view: SlideView) {
        guard let id = view.picture?.id else { return }
        view.choice = view.isAccessibilityElement ? chosen.map { $0.contains(id) } : nil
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
        // The second tap of two must not open the picture that has just come under the finger.
        guard lastMove.timeIntervalSinceNow < -0.35 else { return }
        let point = tap.location(in: table)
        if let slide = layout.slide(at: point) {
            actions.open(slide.frame)
        } else if let group = layout.group(at: point) {
            actions.tapRoll(group)
        } else {
            actions.tapTable()
        }
    }

    /// A touch that stops the moving table is not a tap on a picture.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if recognizer == loupeDrag, loupeDrag.numberOfTouches == 0 { loupeTouch = touch.location(in: self) }
        return !(recognizer is UITapGestureRecognizer) || !scroll.isDecelerating
    }

    /// Only large pictures can be picked up. A finger that rests anywhere else must not keep the table from moving.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        !(recognizer is UILongPressGestureRecognizer) || layout.slide(at: recognizer.location(in: table))?.style == .prints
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
            let start = layout.slides.first { $0.frame.id == slide.picture?.id }?.center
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
        CGPoint(x: bounds.maxX + LoupeView.diameter * 0.19, y: bounds.maxY - insets.bottom - LoupeView.diameter / 2)
    }

    /// Where its middle may be let go. Anywhere else it goes back to its corner.
    private var loupeArea: CGRect {
        let edge: CGFloat = 12
        return bounds.inset(by: insets).inset(by: UIEdgeInsets(top: edge, left: edge, bottom: 0, right: edge))
    }

    /// The middle of the picture that is nearest to the middle of the screen, where often only a gap is. The middle of the
    /// screen if there is none in reach.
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
            ringAngle = loupe.isInUse ? loupe.ringAngle(at: loupeTouch) : nil
            loupeGrip = CGPoint(x: loupe.center.x - loupeTouch.x, y: loupe.center.y - loupeTouch.y)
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
        if hasEnded { actions.setLoupeStrength(loupeStrength) }
    }

    private func moveLoupe(to point: CGPoint, hasEnded: Bool) {
        loupe.center = point
        loupe.isInUse = true        // an animation here would cancel the drag
        updateLoupe()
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
    let circle = CircleMark()
    private var style = TableLayout.Style.prints
    /// Whether it is chosen, or nil while none are to be chosen.
    var choice: Bool? { didSet { if choice != oldValue { showChoice() } } }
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
        addSubview(circle)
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
        let isSame = frame.look == picture?.look
        picture = frame
        accessibilityLabel = describe(frame)
        showCircle()
        if isSame { return }
        loading?.cancel()
        loading = Task {
            guard let new = await load(frame), !Task.isCancelled else { return }
            let isFirst = film.image == nil
            film.image = UIImage(cgImage: new)
            showGround()
            setNeedsLayout()
            layoutIfNeeded()
            onLoad()
            guard isFirst else { return }
            film.alpha = 0
            UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) { self.showChoice() }
        }
    }

    /// Takes the place, size and direction of a picture in the layout.
    func lie(like slide: TableLayout.Slide) {
        bounds.size = slide.size
        center = slide.center
        transform = slide.isTurned ? CGAffineTransform(rotationAngle: -.pi / 2) : .identity
        layoutIfNeeded()
        guard style != slide.style || backgroundColor == nil else { return }
        style = slide.style
        isAccessibilityElement = style != .row
        film.layer.shadowOpacity = style == .prints ? 0.28 : 0      // strips have one shadow for all of their pictures
        film.layer.shouldRasterize = style == .prints
        showGround()
        showCircle()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let image = film.image?.cgImage { film.frame = Self.fit(image, in: bounds) }
        circle.frame = bounds
    }

    /// Until its picture is drawn, a piece of a strip is dark film.
    private func showGround() {
        backgroundColor = style != .prints && film.image == nil ? UIColor(hex: 0x1A1815) : .clear
    }

    /// Large pictures lie there because they are circled, which needs no mark.
    private func showCircle() {
        circle.number = style == .prints ? nil : picture.flatMap { $0.isCircled ? $0.number : nil }
    }

    private func showChoice() {
        film.alpha = choice == false ? 0.42 : 1
        layer.borderWidth = choice == true ? 2.5 : 0
        layer.borderColor = UIColor(hex: 0xFFC800).cgColor
        accessibilityTraits = choice == true ? [.button, .selected] : .button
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

/// The shadow around a piece of film. Nothing of it lies below the film, where it would darken the light that comes through.
private final class StripShadow: UIView {
    init(size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size))
        isUserInteractionEnabled = false
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 1.8
        layer.shadowOffset = CGSize(width: 0, height: 1.5)
        let around = UIBezierPath(rect: bounds.insetBy(dx: -12, dy: -12)), mask = CAShapeLayer()
        around.append(UIBezierPath(rect: bounds))
        mask.path = around.cgPath
        mask.fillRule = .evenOdd
        layer.mask = mask
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}
