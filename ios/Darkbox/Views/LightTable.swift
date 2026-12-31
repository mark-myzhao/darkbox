import SwiftUI
import UIKit

/// The viewing table as a surface to move over and to zoom. Pictures can be picked up and laid somewhere else.
struct LightTable: UIViewRepresentable {
    var layout: TableLayout
    var hasLoupe: Bool
    /// Space at the top and the bottom that keys may cover.
    var insets: UIEdgeInsets
    var actions: Actions

    struct Actions {
        var picture: (Frame, _ isSharp: Bool) async -> CGImage?
        var describe: (Frame) -> String
        var open: (Frame) -> Void
        var move: (SlidePlace) -> Void
        var tapTable: () -> Void
    }

    func makeUIView(context: Context) -> LightTableView { LightTableView(actions: actions) }

    func updateUIView(_ v: LightTableView, context: Context) {
        v.actions = actions
        v.insets = insets
        v.layout = layout
        v.hasLoupe = hasLoupe
    }
}

final class LightTableView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var actions: LightTable.Actions
    var insets = UIEdgeInsets.zero { didSet { if insets != oldValue { scroll.contentInset = insets } } }
    var layout = TableLayout(days: [], places: []) { didSet { if layout != oldValue { placeAll() } } }
    var hasLoupe = false { didSet { if hasLoupe != oldValue { showLoupe() } } }

    private let scroll = UIScrollView()
    private let table = UIView()
    private let loupe = LoupeView()
    private var marks: [UILabel] = []
    /// Only the pictures on the screen and just around it.
    private var slides: [UUID: SlideView] = [:]
    private var lifted: (slide: SlideView, grip: CGPoint)?
    /// The picture between the fingers when they began to zoom.
    private var pinched: TableLayout.Slide?
    private var fittedSize = CGSize.zero
    /// The zoom at which the two columns fill the screen.
    private var normalZoom: CGFloat { bounds.width / TableLayout.columns }
    /// Zoomed in this far, one picture fills the screen, so it is opened.
    private let openingZoom: CGFloat = 1.8

    init(actions: LightTable.Actions) {
        self.actions = actions
        super.init(frame: .zero)
        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.isDirectionalLockEnabled = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.addSubview(table)
        addSubview(scroll)
        loupe.isHidden = true
        loupe.onLoad = { [weak self] in self?.updateLoupe() }
        addSubview(loupe)
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.3
        hold.delegate = self
        scroll.addGestureRecognizer(hold)
        loupe.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(loupeMoved)))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Laying out

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != fittedSize, bounds.width > 0 else { return }
        fittedSize = bounds.size
        scroll.frame = bounds
        scroll.minimumZoomScale = normalZoom * 0.4
        scroll.maximumZoomScale = normalZoom * 2.2
        scroll.zoomScale = normalZoom
        loupe.center = CGPoint(x: bounds.midX, y: bounds.midY)
        placeAll()
        scroll.contentOffset = CGPoint(x: TableLayout.side * normalZoom, y: -insets.top)
    }

    private func placeAll() {
        let zoom = scroll.zoomScale
        table.bounds.size = layout.size
        scroll.contentSize = CGSize(width: layout.size.width * zoom, height: layout.size.height * zoom)
        table.center = CGPoint(x: scroll.contentSize.width / 2, y: scroll.contentSize.height / 2)
        marks.forEach { $0.removeFromSuperview() }
        marks = layout.days.map { day in
            let mark = UILabel()
            mark.attributedText = Self.text(for: day.date)
            mark.accessibilityLabel = day.date.formatted(date: .long, time: .omitted)
            mark.accessibilityTraits = .header
            mark.frame = CGRect(x: day.origin.x, y: day.origin.y + 12, width: TableLayout.columns, height: 32)
            table.addSubview(mark)
            return mark
        }
        showVisibleSlides()
    }

    private static func text(for date: Date) -> NSAttributedString {
        func part(_ text: String, size: CGFloat, opacity: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [
                .font: UIFont(name: "BricolageGrotesque-Bold", size: size) ?? .boldSystemFont(ofSize: size),
                .foregroundColor: UIColor(hex: 0x0E0E0E).withAlphaComponent(opacity),
            ])
        }
        let day = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let text = NSMutableAttributedString(attributedString: part(String(format: "%02d.%02d ", day.month ?? 0, day.day ?? 0), size: 24, opacity: 1))
        text.append(part(String(day.year ?? 0), size: 13, opacity: 0.5))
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
        table.addSubview(view)
        return view
    }

    // MARK: Moving over the table

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { table }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { showVisibleSlides() }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { showVisibleSlides() }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        pinched = scroll.pinchGestureRecognizer.flatMap { layout.nearestSlide(to: $0.location(in: table)) }
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard scale >= normalZoom * openingZoom, lifted == nil, let slide = pinched else { return }
        actions.open(slide.frame)
        // Behind the opened picture, the table goes back to its normal size around it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.showNormalSize(around: slide.center) }
    }

    private func showNormalSize(around point: CGPoint) {
        scroll.zoomScale = normalZoom
        let columns = TableLayout.side...(TableLayout.side + TableLayout.columns)
        let x = columns.contains(point.x) ? TableLayout.side : point.x - TableLayout.columns / 2
        let lowest = max(-insets.top, scroll.contentSize.height + insets.bottom - bounds.height)
        scroll.contentOffset = CGPoint(x: min(max(0, x * normalZoom), scroll.contentSize.width - bounds.width),
                                       y: min(max(-insets.top, point.y * normalZoom - bounds.midY), lowest))
    }

    // MARK: Touching pictures

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        if let slide = layout.slide(at: tap.location(in: table)) { actions.open(slide.frame) } else { actions.tapTable() }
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
            slide.setLifted(true)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .changed:
            guard let lifted else { return }
            lifted.slide.center = TableLayout.clamped(CGPoint(x: point.x + lifted.grip.x, y: point.y + lifted.grip.y))
            updateLoupe()
        case .ended, .cancelled, .failed:
            guard let (slide, _) = lifted else { return }
            lifted = nil
            slide.setLifted(false)
            let start = layout.slides.first { $0.frame == slide.picture }?.center
            if hold.state == .ended, slide.center != start, let frame = slide.picture, let place = layout.place(of: frame, at: slide.center) {
                actions.move(place)
            } else {
                showVisibleSlides()
            }
        default: break
        }
    }

    // MARK: The loupe

    private func showLoupe() {
        loupe.isHidden = !hasLoupe
        updateLoupe()
    }

    @objc private func loupeMoved(_ pan: UIPanGestureRecognizer) {
        let move = pan.translation(in: self)
        pan.setTranslation(.zero, in: self)
        let area = bounds.inset(by: insets)     // never lost under the keys
        loupe.center = CGPoint(x: min(area.maxX, max(area.minX, loupe.center.x + move.x)),
                               y: min(area.maxY, max(area.minY, loupe.center.y + move.y)))
        updateLoupe()
    }

    private func updateLoupe() {
        guard hasLoupe else { return }
        let point = table.convert(loupe.center, from: self)
        loupe.show(Array(slides.values), around: point, zoom: scroll.zoomScale) { [actions] in await actions.picture($0, true) }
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
        addSubview(film)
        setLifted(false)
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
            film.layer.shadowPath = UIBezierPath(rect: film.bounds).cgPath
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

    func setLifted(_ isLifted: Bool) {
        film.layer.shadowRadius = isLifted ? 9 : 2.5
        film.layer.shadowOffset = CGSize(width: 0, height: isLifted ? 9 : 2)
        UIView.animate(withDuration: 0.18) { self.transform = isLifted ? CGAffineTransform(scaleX: 1.06, y: 1.06) : .identity }
    }

    override func accessibilityActivate() -> Bool {
        picture.map(onActivate)
        return picture != nil
    }
}

/// A round magnifier. It enlarges the pictures below it, and gets the one in its middle in full sharpness.
private final class LoupeView: UIView {
    private static let diameter: CGFloat = 210
    private static let magnification: CGFloat = 2.6
    private let glass = UIView()
    /// Holds copies of the slides in the table's coordinates, whose origin lies in the middle of the glass.
    private let copies = UIView()
    private var images: [UIImageView] = []
    private var sharp: (frame: Frame, image: UIImage)?
    private var wanted: Frame?
    private var loading: Task<Void, Never>?
    var onLoad: () -> Void = {}

    init() {
        let bounds = CGRect(x: 0, y: 0, width: Self.diameter, height: Self.diameter)
        super.init(frame: bounds)
        glass.frame = bounds.insetBy(dx: 7, dy: 7)
        glass.layer.cornerRadius = glass.bounds.width / 2
        glass.clipsToBounds = true
        glass.backgroundColor = UIColor(hex: 0xF7F7F4)
        copies.center = CGPoint(x: glass.bounds.midX, y: glass.bounds.midY)
        glass.addSubview(copies)
        addSubview(glass)
        backgroundColor = UIColor(hex: 0x1C1A16)
        layer.cornerRadius = Self.diameter / 2
        layer.borderWidth = 1
        layer.borderColor = UIColor(white: 1, alpha: 0.25).cgColor
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 9)
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        hypot(point.x - bounds.midX, point.y - bounds.midY) <= bounds.width / 2
    }

    /// `point` is the middle of the glass on the table.
    func show(_ slides: [SlideView], around point: CGPoint, zoom: CGFloat, load: @escaping (Frame) async -> CGImage?) {
        let scale = zoom * Self.magnification, reach = glass.bounds.width / 2 / scale
        let area = CGRect(x: point.x - reach, y: point.y - reach, width: 2 * reach, height: 2 * reach)
        let below = slides.filter { $0.image != nil && $0.frame.intersects(area) }.sorted { $0.layer.zPosition < $1.layer.zPosition }
        while images.count < below.count {
            let view = UIImageView()
            view.contentMode = .scaleAspectFit
            images.append(view)
            copies.addSubview(view)
        }
        for (i, view) in images.enumerated() {
            view.isHidden = i >= below.count
            guard i < below.count else { continue }
            view.frame = below[i].frame
            view.image = sharp?.frame == below[i].picture ? sharp?.image : below[i].image
        }
        copies.transform = CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: -point.x, y: -point.y)

        let middle = below.last { $0.frame.contains(point) }?.picture
        guard let middle, middle != wanted else { return }
        wanted = middle
        loading?.cancel()
        loading = Task {
            try? await Task.sleep(for: .milliseconds(120))      // not for every picture it passes over
            if Task.isCancelled { return }
            let new = await load(middle)
            if Task.isCancelled { return }
            guard let new else { return wanted = nil }
            sharp = (middle, UIImage(cgImage: new))
            onLoad()
        }
    }
}
