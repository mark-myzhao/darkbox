import UIKit

/// A whole roll as one picture: its strips on white paper, with the name, the note and the date above them.
enum ContactSheetPicture {
    private static let margin: CGFloat = 14, head: CGFloat = 34
    /// Pixels per point of the viewing table.
    private static let scale: CGFloat = 6

    /// How the roll is cut, and how many pixels the longest edge of its largest picture has.
    static func layout(aspects: [Double]) -> (sheet: ContactSheet, longEdge: CGFloat) {
        let sheet = ContactSheet(aspects: aspects, width: TableLayout.width - 2 * margin)
        return (sheet, (sheet.pictures.map { max($0.width, $0.height) }.max() ?? 0) * scale)
    }

    static func draw(_ pictures: [CGImage?], on sheet: ContactSheet, of roll: Roll, date: Date?) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        let size = CGSize(width: TableLayout.width, height: (sheet.height + head + 2 * margin).rounded(.up))
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(hex: 0xF8F6F0).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let ink = UIColor(hex: 0x1B1A17)
            let title = NSAttributedString(string: [roll.title, roll.note].compactMap { $0 }.joined(separator: "  "),
                                           attributes: [.font: UIFont.systemFont(ofSize: 13, weight: .heavy), .foregroundColor: ink])
            title.draw(at: CGPoint(x: margin, y: 24 - title.size().height / 2))
            if let date {
                let day = Date.VerbatimFormatStyle(format: "\(year: .defaultDigits).\(month: .defaultDigits).\(day: .defaultDigits)",
                                                   timeZone: .current, calendar: .current).format(date)
                let stamp = NSAttributedString(string: day, attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: ink])
                stamp.draw(at: CGPoint(x: size.width - margin - stamp.size().width, y: 24 - stamp.size().height / 2))
            }
            for (picture, place) in zip(pictures, sheet.pictures) {
                guard let picture else { continue }
                UIImage(cgImage: picture).draw(in: place.offsetBy(dx: margin, dy: margin + head))
            }
        }
        guard let drawn = image.cgImage else { throw DarkboxError.cannotRender }
        return drawn
    }
}
