import CoreGraphics
import Metal
import UIKit

/// The film rebate around the picture, drawn in millimetres.
/// Channels: red = edge print (exposed film), green = sprocket holes, blue = the rim of the holes.
struct FilmBorder {
    enum Strip: Hashable { case film135, film120, thin }

    var texture: MTLTexture
    var shape: Geometry.BorderShape

    /// The strip that fits a picture of this aspect.
    static func strip(for settings: BorderSettings, aspect: Double) -> Strip {
        if settings.style == .thin { return .thin }
        switch settings.format {
        case .f135: return .film135
        case .f120: return .film120
        case .auto: return (1.42...1.58).contains(max(aspect, 1 / aspect)) ? .film135 : .film120
        }
    }

    static func shape(_ strip: Strip, aspect: Double, width: Double) -> Geometry.BorderShape {
        Layout(strip, aspect: aspect, width: width).shape
    }

    /// `width` is 0...1: how much of the strip beside the picture is shown.
    static func make(_ strip: Strip, aspect: Double, label: String, number: Int, face: BorderSettings.Face,
                     width: Double, renderer: Renderer) throws -> FilmBorder {
        let layout = Layout(strip, aspect: aspect, width: width)
        let image = Pen.draw(layout, face: face) { pen in
            switch strip {
            case .film135: pen.mark135(label: label, number: number)
            case .film120: pen.mark120(label: label, number: number)
            case .thin: break
            }
        }
        guard let picture = image.cgImage else { throw DarkboxError.cannotRender }
        return FilmBorder(texture: try renderer.texture(from: picture), shape: layout.shape)
    }
}

/// Sizes in millimetres.
private struct Layout {
    var length: Double          // of the strip, along the film
    var visible: Double         // of the strip's width, after cutting both edges
    var cut: Double             // taken off each edge
    var scale: Double           // pixels per millimetre
    var shape: Geometry.BorderShape

    init(_ strip: FilmBorder.Strip, aspect: Double, width: Double) {
        let filmWidth, picture, margin, wantedScale: Double
        switch strip {
        case .film135: (filmWidth, picture, margin, wantedScale, cut) = (35, 24, 1, 36, 3.4 * (1 - width))
        case .film120: (filmWidth, picture, margin, wantedScale, cut) = (61.5, 56, 2, 22, 2.3 * (1 - width))
        case .thin:
            let edge = 0.1 + 0.6 * width
            (filmWidth, picture, margin, wantedScale, cut) = (24 + 2 * edge, 24, edge, 6, 0)
        }
        // On 120 film a 6x4.5 picture lies the other way round.
        let is645 = strip == .film120 && max(aspect, 1 / aspect) > 1.3 && max(aspect, 1 / aspect) < 1.42
        let alongX = strip == .thin || (aspect >= 1) != is645
        length = picture * (alongX ? aspect : 1 / aspect) + 2 * margin
        visible = filmWidth - 2 * cut
        // A panorama would make a very long strip, so the scale gives way before the texture limit does.
        scale = min(wantedScale, 8000 / length)
        let side = margin / length, edge = ((filmWidth - picture) / 2 - cut) / visible
        shape = Geometry.BorderShape(window: [side, edge, 1 - side, 1 - edge], aspect: length / visible, alongX: alongX)
    }
}

/// Draws the markings. All positions are in millimetres from the uncut top left corner of the strip.
private struct Pen {
    private let context: CGContext
    private let layout: Layout
    private let font: UIFont
    private static let edgePrint = UIColor(red: 1, green: 0, blue: 0, alpha: 1)

    static func draw(_ layout: Layout, face: BorderSettings.Face, marks: (Pen) -> Void) -> UIImage {
        let size = CGSize(width: max(1, (layout.length * layout.scale).rounded()),
                          height: max(1, (layout.visible * layout.scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            UIColor.black.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            edgePrint.setFill()
            let font = UIFont(name: face == .wide ? "Michroma-Regular" : "Silkscreen-Bold", size: 100)
            marks(Pen(context: renderer.cgContext, layout: layout, font: font ?? .monospacedSystemFont(ofSize: 100, weight: .bold)))
        }
    }

    func mark135(label: String, number: Int) {
        let length = layout.length
        arrow(x: 1.3, y: 1.74, size: 1.05)
        let numberWidth = text("\(number)", x: 2.7, y: 1.76, height: 1.25)
        let labelStart = 2.7 + numberWidth + 2.4
        text(label, x: labelStart, y: 1.76, height: 1.25, maxWidth: max(1, length - labelStart - 1))
        if 0.7 + 17.5 < length {
            text("\(number)", x: 0.7, y: 34.3, height: 1.2, maxWidth: 6)
            edgeCode(x: 7.2, y: 33.04, number: number, isHalf: false)
        }
        if 19.7 + 17.5 < length {
            arrow(x: 19.7, y: 34.28, size: 1)
            text("\(number)A", x: 20.9, y: 34.3, height: 1.2, maxWidth: 4.8)
            edgeCode(x: 26.2, y: 33.04, number: number, isHalf: true)
        }
        for x in stride(from: 1.385, to: length - 0.5, by: 4.75) {
            sprocketHole(x: x, y: 2.01)
            sprocketHole(x: x, y: 30.2)
        }
    }

    func mark120(label: String, number: Int) {
        let length = layout.length
        text(label, x: 4, y: 2.2, height: 1.5, maxWidth: length * 0.45)
        text("\(40 + number)", x: length * 0.72, y: 2.2, height: 1.5)
        arrow(x: 3.2, y: 61.02, size: 1.25)
        text("\(number)", x: 4.8, y: 61.05, height: 1.5)
        if length > 30 {
            arrow(x: length * 0.56, y: 61, size: 1.1)
            text("\(number)A", x: length * 0.56 + 1.4, y: 61.05, height: 1.35)
        }
    }

    private func rect(x: Double, y: Double, width: Double, height: Double) -> CGRect {
        let k = layout.scale
        return CGRect(x: x * k, y: (y - layout.cut) * k, width: width * k, height: height * k)
    }

    /// `y` is the baseline and `height` that of a capital letter. Returns the width drawn.
    @discardableResult
    private func text(_ string: String, x: Double, y: Double, height: Double, maxWidth: Double = .infinity) -> Double {
        let font = font.withSize(height * layout.scale * 100 / font.capHeight)
        let line = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: Self.edgePrint])
        let natural = max(0.001, Double(line.size().width) / layout.scale)
        let squeeze = min(1, max(0.05, maxWidth / natural))
        let start = rect(x: x, y: y, width: 0, height: 0).origin
        context.saveGState()
        context.translateBy(x: start.x, y: start.y)
        context.scaleBy(x: squeeze, y: 1)
        line.draw(at: CGPoint(x: 0, y: -font.ascender))
        context.restoreGState()
        return natural * squeeze
    }

    /// A triangle that points right. `y` is its lower edge.
    private func arrow(x: Double, y: Double, size: Double) {
        let box = rect(x: x, y: y - size, width: size * 0.85, height: size)
        context.beginPath()
        context.move(to: box.origin)
        context.addLine(to: CGPoint(x: box.maxX, y: box.midY))
        context.addLine(to: CGPoint(x: box.minX, y: box.maxY))
        context.closePath()
        context.fillPath()
    }

    private func sprocketHole(x: Double, y: Double) {
        let path = UIBezierPath(roundedRect: rect(x: x, y: y, width: 1.98, height: 2.79), cornerRadius: 0.5 * layout.scale).cgPath
        context.setBlendMode(.normal)
        context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
        context.addPath(path)
        context.fillPath()
        context.setBlendMode(.plusLighter)
        context.setStrokeColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.setLineWidth(0.075 * layout.scale)
        context.addPath(path)
        context.strokePath()
    }

    /// A two-row bar code in the DX style: clock above, data below. The product code is a placeholder, not a real film's.
    private func edgeCode(x: Double, y: Double, number: Int, isHalf: Bool) {
        let barWidth = 0.38, rowHeight = 0.72
        let product = [0, 1, 1, 0, 1, 0, 1, 0, 0, 1, 0]
        let bits = product + (0..<6).reversed().map { number >> $0 & 1 } + [isHalf ? 1 : 0]
        let parity = bits.reduce(0, ^)

        func hasClockBar(_ i: Int) -> Bool { i <= 5 || i >= 29 || (i >= 7 && i % 2 == 1) }
        func hasDataBar(_ i: Int) -> Bool {
            switch i {
            case ...5: i % 2 == 1                   // start
            case 29...: i != 30                     // stop
            case 6, 14, 26, 28: false
            case 27: parity == 1
            case 7..<14: bits[i - 7] == 1
            default: bits[i - 8] == 1
            }
        }
        for i in 1...31 {
            var bar = rect(x: x + Double(i - 1) * barWidth, y: y, width: barWidth, height: rowHeight)
            bar.size.width += 0.6                   // no hairline between neighbours
            if hasClockBar(i) { context.fill(bar) }
            if hasDataBar(i) { context.fill(bar.offsetBy(dx: 0, dy: bar.height)) }
        }
    }
}

/// Keeps the borders drawn last, because the table asks for one on every redraw.
@MainActor
final class BorderCache {
    private struct Key: Hashable {
        var strip: FilmBorder.Strip
        var label: String, number: Int, face: BorderSettings.Face, width: Double, aspect: Double
    }
    private var borders: [Key: FilmBorder] = [:]

    /// `filmName` is printed on the edge unless the settings have a label of their own.
    func border(for frame: Frame, image: MTLTexture, settings: BorderSettings, filmName: String, number: Int,
                renderer: Renderer) -> FilmBorder? {
        guard settings.style != .none else { return nil }
        let aspect = Geometry.cropAspect(crop: frame.crop, width: image.width, height: image.height)
        let typed = settings.label.trimmingCharacters(in: .whitespaces)
        let key = Key(strip: FilmBorder.strip(for: settings, aspect: aspect), label: (typed.isEmpty ? filmName : typed).uppercased(),
                      number: number, face: settings.face, width: settings.width, aspect: aspect)
        if let border = borders[key] { return border }
        let border = try? FilmBorder.make(key.strip, aspect: aspect, label: key.label, number: number, face: key.face,
                                          width: key.width, renderer: renderer)
        if borders.count >= 6 { borders.removeAll() }
        borders[key] = border
        return border
    }
}
