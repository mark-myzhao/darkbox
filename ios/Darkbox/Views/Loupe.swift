import UIKit

/// A magnifier in a black barrel. It enlarges the pictures below it, and gets the one in its middle in full sharpness.
final class LoupeView: UIView {
    private static let diameter: CGFloat = 210
    private static let rim: CGFloat = 11
    private let glass = UIView()
    /// Holds copies of the slides in the table's coordinates, whose origin lies in the middle of the glass.
    private let copies = UIView()
    private var images: [UIImageView] = []
    private let closeKey = LoupeView.makeKey(), strengthKey = LoupeView.makeKey()
    private var sharp: (frame: Frame, image: UIImage)?
    private var wanted: Frame?
    private var loading: Task<Void, Never>?
    var onLoad: () -> Void = {}
    var onClose: () -> Void = {}
    var onChange: () -> Void = {}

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
        addSubview(UIImageView(image: Self.barrel))
        let cross = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        closeKey.setImage(cross, for: .normal)
        closeKey.addAction(UIAction { [weak self] _ in self?.onClose() }, for: .touchUpInside)
        strengthKey.addAction(UIAction { [weak self] _ in self?.onChange() }, for: .touchUpInside)
        addSubview(closeKey)
        addSubview(strengthKey)
        placeKeys(onLeft: false)
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 9)
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        hypot(point.x - bounds.midX, point.y - bounds.midY) <= bounds.width / 2
            || closeKey.frame.contains(point) || strengthKey.frame.contains(point)
    }

    /// The keys sit on the right of the barrel, or on its left where they would be off the screen.
    func placeKeys(onLeft: Bool) {
        let side: CGFloat = onLeft ? -1 : 1, x = cos(CGFloat.pi / 5) * Self.diameter / 2, y = sin(CGFloat.pi / 5) * Self.diameter / 2
        closeKey.center = CGPoint(x: bounds.midX + side * x, y: bounds.midY - y)
        strengthKey.center = CGPoint(x: bounds.midX + side * x, y: bounds.midY + y)
    }

    func setStrength(_ times: Int) { strengthKey.setTitle("\(times)×", for: .normal) }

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

    /// The knurled ring around the glass, the chrome that holds the glass, and the shadow they throw on it.
    private static let barrel: UIImage = {
        let size = CGSize(width: diameter, height: diameter), middle = CGPoint(x: diameter / 2, y: diameter / 2)
        let outer = diameter / 2, inner = outer - rim
        func circle(_ radius: CGFloat) -> UIBezierPath {
            UIBezierPath(arcCenter: middle, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
        }
        func gradient(_ stops: [(white: CGFloat, alpha: CGFloat, at: CGFloat)]) -> CGGradient? {
            CGGradient(colorsSpace: nil, colors: stops.map { UIColor(white: $0.white, alpha: $0.alpha).cgColor } as CFArray,
                       locations: stops.map { $0.at })
        }
        return UIGraphicsImageRenderer(size: size).image { renderer in
            let context = renderer.cgContext
            if let shadow = gradient([(0, 0, 0), (0, 0.4, 1)]) {
                context.drawRadialGradient(shadow, startCenter: middle, startRadius: inner - 14, endCenter: middle, endRadius: inner, options: [])
            }
            context.saveGState()
            let ring = circle(outer)
            ring.append(circle(inner))
            ring.usesEvenOddFillRule = true
            ring.addClip()
            UIColor(hex: 0x161512).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(hex: 0x45423B).setStroke()
            let ridges = 150
            for i in 0..<ridges {
                let angle = CGFloat(i) / CGFloat(ridges) * 2 * .pi, ridge = UIBezierPath()
                ridge.move(to: CGPoint(x: middle.x + cos(angle) * (inner + 2), y: middle.y + sin(angle) * (inner + 2)))
                ridge.addLine(to: CGPoint(x: middle.x + cos(angle) * (outer - 1), y: middle.y + sin(angle) * (outer - 1)))
                ridge.lineWidth = 1.6
                ridge.stroke()
            }
            // Light from the upper left.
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
    }()

    /// `point` is the middle of the glass on the table, and `scale` how much larger than the table it shows the pictures.
    func show(_ slides: [SlideView], around point: CGPoint, scale: CGFloat, load: @escaping (Frame) async -> CGImage?) {
        let reach = glass.bounds.width / 2 / scale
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
