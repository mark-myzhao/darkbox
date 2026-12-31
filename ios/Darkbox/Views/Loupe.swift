import UIKit

/// A magnifier in a black barrel. It enlarges the pictures below it, and gets the one in its middle in full sharpness.
/// Turning its ring sets how many times it enlarges. While it is not in use, its glass is plain.
final class LoupeView: UIView {
    static let diameter: CGFloat = 210
    private static let rim: CGFloat = 11
    /// The ring is thin, so a finger may also touch it a little outside. Everything inside of it moves the loupe.
    private static let ringReach: CGFloat = 10
    private static let strengths = 2.0...5.0
    /// How much stronger one radian makes it.
    private static let gearing = 1.4
    private let glass = Glass()
    /// Holds copies of the slides in the table's coordinates, whose origin lies in the middle of the glass.
    private let copies = UIView()
    private let ring = UIImageView(image: LoupeView.ringImage)
    private var images: [UIImageView] = []
    private let strengthKey = LoupeView.makeKey()
    private var sharp: (frame: Frame, image: UIImage)?
    private var wanted: Frame?
    private var loading: Task<Void, Never>?
    var onLoad: () -> Void = {}
    var onNextStrength: () -> Void = {}
    /// Someone who does not use touch takes the loupe out or puts it back.
    var onActivate: () -> Void {
        get { glass.onActivate }
        set { glass.onActivate = newValue }
    }
    var isInUse = false { didSet { showUse() } }

    init() {
        let bounds = CGRect(x: 0, y: 0, width: Self.diameter, height: Self.diameter)
        super.init(frame: bounds)
        glass.frame = bounds.insetBy(dx: Self.rim, dy: Self.rim)
        glass.layer.cornerRadius = glass.bounds.width / 2
        glass.clipsToBounds = true
        glass.backgroundColor = UIColor(hex: 0xF7F7F4)
        copies.center = CGPoint(x: glass.bounds.midX, y: glass.bounds.midY)
        glass.addSubview(copies)
        addSubview(glass)
        addSubview(ring)
        addSubview(UIImageView(image: Self.light))
        strengthKey.accessibilityLabel = tr("放大倍数")
        strengthKey.addAction(UIAction { [weak self] _ in self?.onNextStrength() }, for: .touchUpInside)
        addSubview(strengthKey)
        showUse()
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 9)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        hypot(point.x - bounds.midX, point.y - bounds.midY) <= Self.diameter / 2 + Self.ringReach
            || isInUse && strengthKey.frame.contains(point)
    }

    private func showUse() {
        copies.alpha = isInUse ? 1 : 0
        strengthKey.alpha = isInUse ? 1 : 0
        glass.accessibilityTraits = isInUse ? [.button, .selected] : .button
    }

    /// The key sits on the right of the barrel, or on its left where it would be off the screen.
    func placeKey(onLeft: Bool) {
        let side: CGFloat = onLeft ? -1 : 1, angle = CGFloat.pi / 5, radius = Self.diameter / 2
        strengthKey.center = CGPoint(x: bounds.midX + side * cos(angle) * radius, y: bounds.midY + sin(angle) * radius)
    }

    // MARK: Its strength

    /// Turns the ring to this strength. Its dot is on top halfway between the weakest and the strongest.
    func setStrength(_ times: Double) {
        let title = times.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US"))) + "×"
        strengthKey.setTitle(title, for: .normal)
        strengthKey.accessibilityValue = title
        ring.transform = CGAffineTransform(rotationAngle: (times - (Self.strengths.lowerBound + Self.strengths.upperBound) / 2) / Self.gearing)
    }

    /// The next stronger step, or the weakest after the strongest.
    static func strength(after times: Double) -> Double { [2, 3, 5].first { $0 > times } ?? 2 }

    static func strength(_ times: Double, turnedBy angle: CGFloat) -> Double {
        min(strengths.upperBound, max(strengths.lowerBound, times + angle * gearing))
    }

    /// The direction from the middle of the loupe to a point beside it on the table's view.
    func angle(at point: CGPoint) -> CGFloat { atan2(point.y - center.y, point.x - center.x) }

    /// The same, but nil if the point is inside the ring.
    func ringAngle(at point: CGPoint) -> CGFloat? {
        hypot(point.x - center.x, point.y - center.y) > Self.inner ? angle(at: point) : nil
    }

    // MARK: How it looks

    /// A round key that sits on the barrel.
    private static func makeKey() -> UIButton {
        let key = UIButton(frame: CGRect(x: 0, y: 0, width: 40, height: 40))
        key.backgroundColor = UIColor(hex: 0x23211D)
        key.tintColor = UIColor(hex: 0xF4F1E6)
        key.setTitleColor(UIColor(hex: 0xF4F1E6), for: .normal)
        key.titleLabel?.font = UIFont(name: "BricolageGrotesque-Bold", size: 14)
        key.layer.cornerRadius = 20
        key.layer.borderWidth = 1
        key.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        key.layer.shadowOpacity = 0.45
        key.layer.shadowRadius = 3
        key.layer.shadowOffset = CGSize(width: 0, height: 2)
        return key
    }

    private static let middle = CGPoint(x: diameter / 2, y: diameter / 2)
    private static let outer = diameter / 2, inner = outer - rim

    private static func circle(_ radius: CGFloat, around point: CGPoint = middle) -> UIBezierPath {
        UIBezierPath(arcCenter: point, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
    }

    private static func draw(_ actions: (CGContext) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter)).image { actions($0.cgContext) }
    }

    private static func clipToRing() {
        let ring = circle(outer)
        ring.append(circle(inner))
        ring.usesEvenOddFillRule = true
        ring.addClip()
    }

    /// The knurled ring around the glass, with an ivory dot that shows how far it is turned.
    private static let ringImage = draw { context in
        clipToRing()
        UIColor(hex: 0x161512).setFill()
        context.fill(CGRect(x: 0, y: 0, width: diameter, height: diameter))
        UIColor(hex: 0x45423B).setStroke()
        let ridges = 150
        for i in 0..<ridges {
            let angle = CGFloat(i) / CGFloat(ridges) * 2 * .pi, ridge = UIBezierPath()
            ridge.move(to: CGPoint(x: middle.x + cos(angle) * (inner + 2), y: middle.y + sin(angle) * (inner + 2)))
            ridge.addLine(to: CGPoint(x: middle.x + cos(angle) * (outer - 1), y: middle.y + sin(angle) * (outer - 1)))
            ridge.lineWidth = 1.6
            ridge.stroke()
        }
        let dot = CGPoint(x: middle.x, y: rim / 2)
        UIColor(hex: 0x161512).setFill()
        circle(4.5, around: dot).fill()
        UIColor(hex: 0xF4F1E6).setFill()
        circle(2.5, around: dot).fill()
    }

    /// What stays in place while the ring turns: light from the upper left, the chrome that holds the glass, and the shadow
    /// they throw on it.
    private static let light = draw { context in
        func gradient(_ stops: [(white: CGFloat, alpha: CGFloat, at: CGFloat)]) -> CGGradient? {
            CGGradient(colorsSpace: nil, colors: stops.map { UIColor(white: $0.white, alpha: $0.alpha).cgColor } as CFArray,
                       locations: stops.map { $0.at })
        }
        if let shadow = gradient([(0, 0, 0), (0, 0.4, 1)]) {
            context.drawRadialGradient(shadow, startCenter: middle, startRadius: inner - 14, endCenter: middle, endRadius: inner, options: [])
        }
        context.saveGState()
        clipToRing()
        if let light = gradient([(1, 0.38, 0), (1, 0, 0.4), (0, 0, 0.6), (0, 0.45, 1)]) {
            context.drawLinearGradient(light, start: CGPoint(x: diameter * 0.15, y: diameter * 0.15),
                                       end: CGPoint(x: diameter * 0.85, y: diameter * 0.85),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.restoreGState()
        UIColor(hex: 0xC9C6BD).setStroke()
        let chrome = circle(inner)
        chrome.lineWidth = 1.5
        chrome.stroke()
    }

    // MARK: What it shows

    /// `point` is the middle of the glass on the table, and `scale` how much larger than the table it shows the pictures.
    func show(_ slides: [SlideView], around point: CGPoint, scale: CGFloat, load: @escaping (Frame) async -> CGImage?) {
        let slides = slides.filter { $0.image != nil }.sorted { $0.layer.zPosition < $1.layer.zPosition }
        UIView.performWithoutAnimation { copy(slides) }     // while the loupe glides, only the way to its middle changes
        copies.transform = CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: -point.x, y: -point.y)

        let middle = slides.last { $0.frame.contains(point) }?.picture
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

    private func copy(_ slides: [SlideView]) {
        while images.count < slides.count {
            let view = UIImageView()
            view.contentMode = .scaleAspectFit
            images.append(view)
            copies.addSubview(view)
        }
        for (i, view) in images.enumerated() {
            view.isHidden = i >= slides.count
            guard i < slides.count else { continue }
            view.frame = slides[i].frame
            view.image = sharp?.frame == slides[i].picture ? sharp?.image : slides[i].image
        }
    }
}

/// The glass stands for the whole loupe in VoiceOver, Voice Control and Switch Control.
private final class Glass: UIView {
    var onActivate: () -> Void = {}

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityLabel = tr("观片镜")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// In the part that is on the screen, for the middle is not while the loupe rests.
    override var accessibilityActivationPoint: CGPoint {
        get {
            let visible = accessibilityFrame.intersection(window?.bounds ?? .infinite)
            return CGPoint(x: visible.midX, y: visible.midY)
        }
        set {}
    }

    override func accessibilityActivate() -> Bool {
        onActivate()
        return true
    }
}
