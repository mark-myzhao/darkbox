import UIKit

/// A magnifier in a black barrel. It enlarges the pictures below it, and gets the one in its middle in full sharpness.
/// Turning its ring sets how many times it enlarges. While it is not in use, its glass is plain.
final class LoupeView: UIView {
    /// Most of the width of an iPhone.
    static let diameter = min(300, max(240, (0.7 * min(UIScreen.main.bounds.width, UIScreen.main.bounds.height)).rounded()))
    private static let rim = diameter * 0.0867      // as it was rendered
    /// A finger may also touch the ring a little outside. Everything inside of it moves the loupe.
    private static let ringReach = 44 - rim
    private static let strengths = 2.0...5.0
    /// How much stronger one radian makes it. The ring turns 124 degrees from the weakest to the strongest.
    private static let gearing = 3 / (124 * Double.pi / 180)
    private let glass = UIView()
    /// Holds copies of the slides in the table's coordinates, whose origin lies in the middle of the glass.
    private let copies = UIView()
    /// Hides the pictures while the loupe is not in use.
    private let cover = UIImageView(image: LoupeView.plainGlass)
    private let grip = UIImageView(image: LoupeView.gripImage)
    private let numerals = UIImageView(image: LoupeView.numeralsImage)
    private var images: [(film: UIImageView, circle: CircleMark)] = []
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
        for part in [cover, UIImageView(image: Self.coating), UIImageView(image: Self.band), grip, numerals] { addSubview(part) }
        layer.addSublayer(Self.makeIndex())
        isAccessibilityElement = true
        accessibilityLabel = tr("观片镜")
        showUse()
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
        layer.shadowOpacity = 0.5
        layer.shadowRadius = 11
        layer.shadowOffset = CGSize(width: 0, height: 11)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        hypot(point.x - bounds.midX, point.y - bounds.midY) <= Self.diameter / 2 + (isInUse ? Self.ringReach : 0)
    }

    private func showUse() {
        cover.alpha = isInUse ? 0 : 1
        accessibilityTraits = isInUse ? [.button, .selected, .adjustable] : .button
    }

    // MARK: Its strength

    /// Turns the ring so that this strength stands at the index.
    func setStrength(_ times: Double) {
        let number = times.formatted(.number.precision(.fractionLength(0...1)).locale(Localization.shared.language.locale))
        accessibilityValue = tr("放大 \(number) 倍")
        let angle = Self.angle(of: times)
        numerals.transform = CGAffineTransform(rotationAngle: angle)
        // All teeth of the grip look alike. Turned by less than one of them, it looks the same, but keeps its light in place.
        grip.transform = CGAffineTransform(rotationAngle: remainder(angle, 2 * .pi / Self.teeth))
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

    /// The rendered barrel. Its grip turns, the band and the chrome do not. The band reaches a little under the grip, so that
    /// no gap shows.
    private static let gripImage = barrel(from: gripStart, to: 1), band = barrel(from: 0, to: gripStart + 0.01)
    /// As parts of the radius, measured in the rendered picture.
    private static let gripStart = 0.956, bandMiddle = 0.9144
    private static let teeth: CGFloat = 120

    private static func barrel(from start: Double, to end: Double) -> UIImage {
        draw { _ in
            let part = circle(outer * end)
            part.append(circle(outer * start))
            part.usesEvenOddFillRule = true
            part.addClip()
            UIImage(named: "LoupeBarrel")?.draw(in: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        }
    }

    /// The strengths, painted on the band. The weakest is on top.
    private static let numeralsImage = draw { context in
        context.setShadow(offset: CGSize(width: 0, height: -0.5), blur: 0, color: UIColor(white: 0, alpha: 0.9).cgColor)
        for times in stride(from: strengths.lowerBound, through: strengths.upperBound, by: 0.5) {
            context.saveGState()
            context.translateBy(x: middle.x, y: middle.y)
            context.rotate(by: -angle(of: times))
            context.translateBy(x: 0, y: -outer * bandMiddle)
            paint(times)
            context.restoreGState()
        }
    }

    /// A numeral for a whole number, and a tick between two of them.
    private static func paint(_ times: Double) {
        let white = UIColor(hex: 0xECE9E0)
        guard times == times.rounded() else {
            white.withAlphaComponent(0.6).setFill()
            return UIBezierPath(rect: CGRect(x: -0.75, y: -3, width: 1.5, height: 6)).fill()
        }
        let numeral = NSAttributedString(string: "\(Int(times))", attributes: [
            .font: UIFont(name: "BricolageGrotesque-Bold", size: 13) ?? .boldSystemFont(ofSize: 13), .foregroundColor: white,
        ])
        let size = numeral.size()
        numeral.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
    }

    /// The amber mark above the barrel at which the strength is read.
    private static func makeIndex() -> CALayer {
        let path = UIBezierPath(), mark = CAShapeLayer()
        path.move(to: CGPoint(x: middle.x - 5, y: -6))
        path.addLine(to: CGPoint(x: middle.x + 5, y: -6))
        path.addLine(to: CGPoint(x: middle.x, y: 2))
        path.close()
        mark.path = path.cgPath
        mark.fillColor = UIColor(hex: 0xFFC800).cgColor
        mark.shadowOpacity = 0.6
        mark.shadowRadius = 1
        mark.shadowOffset = CGSize(width: 0, height: 1)
        return mark
    }

    /// On the glass: the shadow of the barrel, a reflection at the upper left, and the coloured edge of a coated lens.
    private static let coating = draw { context in
        circle(inner).addClip()
        radial([(.black.withAlphaComponent(0), 0.88), (.black.withAlphaComponent(0.3), 1)], around: middle, radius: inner, in: context)
        radial([(.white.withAlphaComponent(0.17), 0), (.white.withAlphaComponent(0), 1)],
               around: CGPoint(x: diameter * 0.31, y: diameter * 0.22), radius: inner * 0.6, in: context)
        radial([(UIColor(hex: 0x469678).withAlphaComponent(0), 0.9), (UIColor(hex: 0x469678).withAlphaComponent(0.1), 0.96),
                (UIColor(hex: 0x784696).withAlphaComponent(0.16), 1)], around: middle, radius: inner, in: context)
    }

    private static let plainGlass = draw { context in
        circle(inner).addClip()
        radial([(UIColor(hex: 0xF4F7F6), 0), (UIColor(hex: 0xC9D1CF), 0.58), (UIColor(hex: 0x9AA5A6), 1)],
               around: CGPoint(x: diameter * 0.35, y: diameter * 0.3), radius: inner * 2, in: context)
    }

    private static func radial(_ stops: [(color: UIColor, at: CGFloat)], around point: CGPoint, radius: CGFloat, in context: CGContext) {
        guard let gradient = CGGradient(colorsSpace: nil, colors: stops.map(\.color.cgColor) as CFArray, locations: stops.map(\.at)) else { return }
        context.drawRadialGradient(gradient, startCenter: point, startRadius: 0, endCenter: point, endRadius: radius, options: [])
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
        guard let middle, middle.look != wanted?.look else { return }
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
            let view = UIImageView(), circle = CircleMark()
            view.contentMode = .scaleAspectFit
            view.addSubview(circle)
            images.append((view, circle))
            copies.addSubview(view)
        }
        for (i, copy) in images.enumerated() {
            copy.film.isHidden = i >= slides.count
            guard i < slides.count else { continue }
            let slide = slides[i]
            copy.film.transform = slide.transform
            copy.film.bounds.size = slide.bounds.size
            copy.film.center = slide.center
            copy.film.image = sharp?.frame.look == slide.picture?.look ? sharp?.image : slide.image
            copy.circle.frame = copy.film.bounds
            copy.circle.number = slide.circle.number
        }
    }
}
