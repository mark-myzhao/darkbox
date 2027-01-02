import SwiftUI
import UIKit

/// The circle of red wax pencil around a favourite, as on a contact sheet. It never gets into a saved picture.
struct WaxCircle: Shape {
    /// The number of the picture. Circles of neighbours differ a little, like drawn by hand.
    var number: Int
    static let color = UIColor(hex: 0xE02C1B)

    private static let wobbles: [(Double, Double)] = [(0, 0), (2, -2), (-2, 1), (1, 3), (-1, -2)]

    func path(in rect: CGRect) -> Path {
        let (a, b) = Self.wobbles[number % Self.wobbles.count]
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.minX + x / 100 * rect.width, y: rect.minY + y / 80 * rect.height)
        }
        return Path { path in
            path.move(to: point(74 + a, 7 + b))
            path.addCurve(to: point(5 + b, 30 + a), control1: point(50 + b, -1 + a), control2: point(14 + a, 4 + b))
            path.addCurve(to: point(52 + a, 77 + b), control1: point(-3 + a, 58 + b), control2: point(22 + b, 78 + a))
            path.addCurve(to: point(96 + b, 34 + a), control1: point(84 + b, 76 + a), control2: point(100 + a, 56 + b))
            path.addCurve(to: point(34 + a, 6 + b), control1: point(92 + a, 12 + b), control2: point(64 + b, 1 + a))
        }
    }
}

/// The sign on the keys that circle pictures.
struct WaxIcon: View {
    var isOn = false

    var body: some View {
        WaxCircle(number: 0).stroke(isOn ? Color(WaxCircle.color) : .ink, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            .frame(width: 20, height: 16)
    }
}

/// The circle on the viewing table. It lies over its picture and reaches a little beyond.
final class CircleMark: UIView {
    /// The number of the picture. Nil if it is not circled.
    var number: Int? { didSet { if number != oldValue { draw() } } }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        guard let line = layer as? CAShapeLayer else { return }
        line.fillColor = nil
        line.strokeColor = WaxCircle.color.cgColor
        line.lineWidth = 2.6
        line.lineCap = .round
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override class var layerClass: AnyClass { CAShapeLayer.self }

    override func layoutSubviews() {
        super.layoutSubviews()
        draw()
    }

    private func draw() {
        (layer as? CAShapeLayer)?.path = number.map { WaxCircle(number: $0).path(in: bounds.insetBy(dx: -1, dy: -3)).cgPath }
    }

    /// For the count of circled pictures.
    static let icon = UIGraphicsImageRenderer(size: CGSize(width: 15, height: 13)).image { _ in
        let line = UIBezierPath(cgPath: WaxCircle(number: 0).path(in: CGRect(x: 1.5, y: 1.5, width: 12, height: 10)).cgPath)
        line.lineWidth = 1.8
        line.lineCapStyle = .round
        WaxCircle.color.setStroke()
        line.stroke()
    }
}
