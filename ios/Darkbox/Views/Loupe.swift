import UIKit

/// A magnifier in a black barrel. It enlarges the pictures below it, and gets the one in its middle in full sharpness.
/// Turning its ring sets how many times it enlarges. While it is not in use, its glass is plain.
final class LoupeView: UIView {
    /// Most of the width of an iPhone.
    static let diameter = min(300, max(240, (0.7 * min(UIScreen.main.bounds.width, UIScreen.main.bounds.height)).rounded()))
    private static let rim: CGFloat = 26
    /// A finger may also touch the ring a little outside. Everything inside of it moves the loupe.
    private static let ringReach: CGFloat = 18
    private static let strengths = 2.0...5.0
    /// How much stronger one radian makes it. The ring turns 124 degrees from the weakest to the strongest.
    private static let gearing = 3 / (124 * Double.pi / 180)
    private let glass = UIView()
    /// Holds copies of the slides in the table's coordinates, whose origin lies in the middle of the glass.
    private let copies = UIView()
    private let ring = UIImageView(image: LoupeView.ringImage)
    private var images: [UIImageView] = []
    private var sharp: (frame: Frame, image: UIImage)?
    private var wanted: Frame?
    private var loading: Task<Void, Never>?
    var onLoad: () -> Void = {}
    /// Someone who does not use touch takes the loupe out or puts it back, or changes its strength by so much.
    var onActivate: () -> Void = {}
    var onAdjust: (Double) -> Void = { _ in }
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
        layer.addSublayer(Self.makeIndex())
        isAccessibilityElement = true
        accessibilityLabel = tr("观片镜")
        showUse()
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 9)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        hypot(point.x - bounds.midX, point.y - bounds.midY) <= Self.diameter / 2 + (isInUse ? Self.ringReach : 0)
    }

    private func showUse() {
        copies.alpha = isInUse ? 1 : 0
        accessibilityTraits = isInUse ? [.button, .selected, .adjustable] : .button
    }

    // MARK: Its strength

    /// Turns the ring so that this strength stands at the index.
    func setStrength(_ times: Double) {
        let number = times.formatted(.number.precision(.fractionLength(0...1)).locale(Localization.shared.language.locale))
        accessibilityValue = tr("放大 \(number) 倍")
        ring.transform = CGAffineTransform(rotationAngle: Self.angle(of: times))
    }

    private static func angle(of times: Double) -> CGFloat { (times - strengths.lowerBound) / gearing }

    static func strength(_ times: Double, turnedBy angle: CGFloat) -> Double { strength(times, changedBy: angle * gearing) }

    static func strength(_ times: Double, changedBy step: Double) -> Double {
        min(strengths.upperBound, max(strengths.lowerBound, times + step))
    }

    /// The direction from the middle of the loupe to a point beside it on the table's view.
    func angle(at point: CGPoint) -> CGFloat { atan2(point.y - center.y, point.x - center.x) }

    /// The same, but nil if the point is inside the ring.
    func ringAngle(at point: CGPoint) -> CGFloat? {
        hypot(point.x - center.x, point.y - center.y) > Self.inner ? angle(at: point) : nil
    }

    // MARK: How it looks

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

    /// The knurled ring around the glass, engraved with the strengths. The weakest is on top.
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
        for times in stride(from: strengths.lowerBound, through: strengths.upperBound, by: 0.5) {
            context.saveGState()
            context.translateBy(x: middle.x, y: middle.y)
            context.rotate(by: -angle(of: times))
            context.translateBy(x: 0, y: rim / 2 - outer)
            engrave(times)
            context.restoreGState()
        }
    }

    /// A numeral on a dark plate for a whole number, and a tick between two of them.
    private static func engrave(_ times: Double) {
        let ivory = UIColor(hex: 0xF4F1E6)
        guard times == times.rounded() else {
            ivory.setFill()
            return UIBezierPath(rect: CGRect(x: -1, y: -4, width: 2, height: 8)).fill()
        }
        UIColor(hex: 0x161512).setFill()
        UIBezierPath(roundedRect: CGRect(x: -9, y: -10, width: 18, height: 20), cornerRadius: 3).fill()
        let numeral = NSAttributedString(string: "\(Int(times))", attributes: [
            .font: UIFont(name: "BricolageGrotesque-Bold", size: 14) ?? .boldSystemFont(ofSize: 14), .foregroundColor: ivory,
        ])
        let size = numeral.size()
        numeral.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
    }

    /// The amber mark above the barrel at which the strength is read.
    private static func makeIndex() -> CALayer {
        let path = UIBezierPath(), mark = CAShapeLayer()
        path.move(to: CGPoint(x: middle.x - 6, y: -8))
        path.addLine(to: CGPoint(x: middle.x + 6, y: -8))
        path.addLine(to: CGPoint(x: middle.x, y: 2))
        path.close()
        mark.path = path.cgPath
        mark.fillColor = UIColor(hex: 0xF2B21C).cgColor
        return mark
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

    // MARK: Without touch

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

    override func accessibilityIncrement() { onAdjust(0.5) }
    override func accessibilityDecrement() { onAdjust(-0.5) }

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
