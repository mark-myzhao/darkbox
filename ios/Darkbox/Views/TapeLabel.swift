import UIKit

/// A strip of paper tape stuck on the viewing table, with torn ends. It names a roll, in the words of its film and some of one's
/// own, and carries the date as a stamp.
/// Its head is printed in the colour of the film.
final class TapeLabel: UIView {
    private static let height: CGFloat = 25
    private static let headWidth: CGFloat = 10
    /// From the left edge to the name, from there to the stamp, and from there to the right edge.
    private static let gaps: (name: CGFloat, stamp: CGFloat, end: CGFloat) = (19, 9, 13)
    private static let stampPadding = CGSize(width: 4, height: 2.5)

    private let name: NSAttributedString
    private let note: NSAttributedString?
    private let noteWidth: CGFloat
    private let stamp: NSAttributedString?
    private let head: UIColor

    /// `tilt` is in degrees: nobody sticks it on quite straight. Without room for everything, the date goes first, and then
    /// the end of the note.
    init(name: String, note: String?, date: Date?, head: UIColor, tilt: Double, maxWidth: CGFloat) {
        self.head = head
        self.name = NSAttributedString(string: name, attributes: [
            .font: UIFont(name: "BricolageGrotesque-CondExtraBold", size: 13.5) ?? .boldSystemFont(ofSize: 13),
            .kern: 0.9, .foregroundColor: UIColor(hex: 0x2A2620),
        ])
        let stamp = date.map {
            let day = Calendar.current.dateComponents([.month, .day], from: $0)
            return NSAttributedString(string: String(format: "%d.%02d", day.month ?? 0, day.day ?? 0), attributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 10.5, weight: .bold), .kern: 0.4, .foregroundColor: UIColor(hex: 0xB23A26),
            ])
        }
        let line = NSMutableParagraphStyle()
        line.lineBreakMode = .byTruncatingTail
        self.note = note.map {
            NSAttributedString(string: $0, attributes: [
                .font: UIFont.systemFont(ofSize: 12.5, weight: .semibold), .foregroundColor: UIColor(hex: 0x2A2620), .paragraphStyle: line,
            ])
        }
        let stampWidth = stamp.map { Self.gaps.stamp + $0.size().width + 2 * Self.stampPadding.width } ?? 0
        let wantedNote = self.note.map { ceil($0.size().width) + 1 } ?? 0, noteGap = note == nil ? 0 : Self.gaps.stamp
        let fixed = Self.gaps.name + self.name.size().width + noteGap + Self.gaps.end
        self.stamp = note == nil || fixed + wantedNote + stampWidth <= maxWidth ? stamp : nil
        let rest = fixed + (self.stamp == nil ? 0 : stampWidth)
        noteWidth = max(0, min(wantedNote, maxWidth - rest))
        super.init(frame: .zero)
        bounds.size = CGSize(width: ceil(rest + noteWidth), height: Self.height)
        layer.anchorPoint = CGPoint(x: 0, y: 0.5)
        transform = CGAffineTransform(rotationAngle: tilt * .pi / 180)
        backgroundColor = .clear
        layer.allowsEdgeAntialiasing = true     // its edges are slanted
        layer.shadowPath = outline.cgPath
        layer.shadowColor = UIColor(hex: 0x281E0A).cgColor
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 1.5
        layer.shadowOffset = CGSize(width: 0, height: 1.5)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var outline: UIBezierPath {
        let depths: [CGFloat] = [0, 1.6, 0.3, 1.9, 0.2, 1.7, 0.4, 1.8, 0.2], step = bounds.height / CGFloat(depths.count - 1)
        let path = UIBezierPath()
        path.move(to: .zero)
        for (i, depth) in depths.enumerated() { path.addLine(to: CGPoint(x: depth, y: CGFloat(i) * step)) }
        for (i, depth) in depths.enumerated().reversed() { path.addLine(to: CGPoint(x: bounds.width - depth, y: CGFloat(i) * step)) }
        path.close()
        return path
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        outline.addClip()
        drawPaper(in: context)
        let middle = bounds.midY, size = name.size()
        name.draw(at: CGPoint(x: Self.gaps.name, y: middle - size.height / 2))
        var x = Self.gaps.name + size.width + Self.gaps.stamp
        if let note {
            let height = note.size().height
            note.draw(with: CGRect(x: x, y: middle - height / 2, width: noteWidth, height: height),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            x += noteWidth + Self.gaps.stamp
        }
        if let stamp { draw(stamp, at: CGPoint(x: x, y: middle), in: context) }
    }

    private func drawPaper(in context: CGContext) {
        UIColor(hex: 0xEFE4C6).setFill()
        context.fill(bounds)
        let light = [UIColor(white: 1, alpha: 0.5), UIColor(white: 1, alpha: 0), UIColor(hex: 0x5A461E).withAlphaComponent(0.1)]
        if let gradient = CGGradient(colorsSpace: nil, colors: light.map(\.cgColor) as CFArray, locations: [0, 0.38, 1]) {
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: bounds.height), options: [])
        }
        UIColor(hex: 0x786032).withAlphaComponent(0.055).setFill()      // the creases of the paper
        for x in stride(from: 2.2, to: bounds.width, by: 3) { context.fill(CGRect(x: x, y: 0, width: 0.8, height: bounds.height)) }
        head.setFill()
        context.fill(CGRect(x: 0, y: 0, width: Self.headWidth, height: bounds.height))
        UIColor(white: 0, alpha: 0.18).setFill()
        context.fill(CGRect(x: Self.headWidth, y: 0, width: 0.6, height: bounds.height))
    }

    /// `place` is the middle of its left edge.
    private func draw(_ stamp: NSAttributedString, at place: CGPoint, in context: CGContext) {
        let size = stamp.size()
        let box = CGRect(x: 0, y: -size.height / 2, width: size.width, height: size.height)
            .insetBy(dx: -Self.stampPadding.width, dy: -Self.stampPadding.height + 1)
        context.saveGState()
        context.setBlendMode(.multiply)
        context.setAlpha(0.82)
        context.translateBy(x: place.x + Self.stampPadding.width, y: place.y)
        context.rotate(by: -2 * .pi / 180)
        stamp.draw(at: CGPoint(x: 0, y: -size.height / 2))
        UIColor(hex: 0xB23A26).setStroke()
        UIBezierPath(roundedRect: box, cornerRadius: 2).stroke()
        context.restoreGState()
    }
}
