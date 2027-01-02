import CoreGraphics
import Foundation

/// Where someone laid a circled picture by hand, measured from the top left of its roll on the viewing table.
struct SlidePlace: Codable, Equatable {
    var frame: UUID
    var x: Double
    var y: Double
}

/// Where everything lies on the viewing table, roll by roll. It has a width of its own, which is scaled to that of the screen.
struct TableLayout: Equatable {
    /// How the pictures of a roll lie there.
    enum Style {
        /// In one row, as far as the table goes: the start of the film.
        case row
        /// All of them, cut into strips like a contact sheet.
        case sheet
        /// Large and one by one, in two columns. These can be laid somewhere else.
        case prints
    }
    struct Slide: Equatable {
        var frame: Frame
        var rect: CGRect
        var style: Style
        /// An upright picture lies on its side in a row.
        var isTurned = false
        var center: CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
        /// Before it is turned.
        var size: CGSize { isTurned ? CGSize(width: rect.height, height: rect.width) : rect.size }
    }
    struct Group: Equatable {
        var roll: Roll
        var style: Style
        var y: CGFloat
        /// When the last picture was taken.
        var date: Date?
        var count: Int
        var circled: Int
        /// Only for what was deleted.
        var daysLeft: Int?
    }
    struct Month: Equatable {
        var date: Date
        var y: CGFloat
    }

    static let width: CGFloat = 400
    static let gap: CGFloat = 14
    static let cell = (width - 3 * gap) / 2
    /// Above large pictures, above strips, and above the film in a row.
    static let printsHeader: CGFloat = 52, sheetHeader: CGFloat = 66, rowHeader: CGFloat = 43
    static let rowHeight: CGFloat = 106, filmHeight: CGFloat = 54
    private static let monthHeight: CGFloat = 30
    /// With more rolls than this, the months are named.
    private static let rollsWithoutMonths = 8

    var mode = TableMode.rolls
    var groups: [Group] = []
    var months: [Month] = []
    /// From the lowest to the topmost.
    var slides: [Slide] = []
    /// The pieces of film of the rows and sheets, which cast a shadow.
    var strips: [CGRect] = []
    var height: CGFloat = 0
    var size: CGSize { CGSize(width: Self.width, height: height) }
    var spreadRoll: UUID? { groups.first { $0.style == .sheet }?.roll.id }

    init() {}

    /// Every roll in a row, and the one that is `spread` as a sheet. `aspect` is the width of a piece of film by its height.
    init(rolls: [Darkroom.ViewedRoll], spread: UUID?, aspect: (Frame) -> Double) {
        var last: DateComponents?
        for viewed in rolls {
            let date = viewed.frames.last?.date, month = date.map { Calendar.current.dateComponents([.year, .month], from: $0) }
            if rolls.count > Self.rollsWithoutMonths, let date, month != last {
                months.append(Month(date: date, y: height))
                height += Self.monthHeight
                last = month
            }
            if viewed.roll.id == spread { addSheet(viewed, aspect: aspect) } else { addRow(viewed, aspect: aspect) }
        }
    }

    /// What was deleted.
    init(deleted rolls: [Darkroom.ViewedRoll], daysLeft: (Roll) -> Int, aspect: (Frame) -> Double) {
        mode = .bin
        for viewed in rolls {
            addRow(viewed, aspect: aspect)
            groups[groups.count - 1].daysLeft = daysLeft(viewed.roll)
        }
    }

    /// Circled pictures. `places` are in the order in which they were laid down, the topmost last.
    init(circled rolls: [Darkroom.ViewedRoll], places: [SlidePlace]) {
        mode = .circled
        let step = Self.cell + Self.gap, moved = Set(places.map(\.frame))
        var homes: [UUID: (frame: Frame, y: CGFloat)] = [:]
        for viewed in rolls {
            add(viewed, .prints)
            // The place of a moved picture stays empty.
            for (i, frame) in viewed.frames.enumerated() {
                if moved.contains(frame.id) {
                    homes[frame.id] = (frame, height)
                } else {
                    slides.append(Self.print(frame, at: CGPoint(x: Self.gap + Self.cell / 2 + CGFloat(i % 2) * step,
                                                                y: height + Self.printsHeader + Self.cell / 2 + CGFloat(i / 2) * step)))
                }
            }
            height += Self.printsHeader + CGFloat((viewed.frames.count + 1) / 2) * step
        }
        for place in places {
            guard let home = homes[place.frame] else { continue }
            slides.append(Self.print(home.frame, at: Self.clamped(CGPoint(x: Self.gap + place.x, y: home.y + place.y))))
        }
        height = max(height, (slides.map(\.rect.maxY).max() ?? 0) + Self.gap)
    }

    private mutating func add(_ viewed: Darkroom.ViewedRoll, _ style: Style) {
        var roll = viewed.roll
        roll.lastFrame = nil        // the table stays the same while one looks at its pictures
        groups.append(Group(roll: roll, style: style, y: height, date: viewed.frames.last?.date, count: viewed.frames.count,
                            circled: viewed.frames.filter(\.isCircled).count))
    }

    private mutating func addRow(_ viewed: Darkroom.ViewedRoll, aspect: (Frame) -> Double) {
        add(viewed, .row)
        let start = PackPlace.onTable(viewed.roll.format, style: .row).filmX - 4
        var x = start
        for frame in viewed.frames where x < Self.width {
            let aspect = aspect(frame), isTurned = aspect < 1 / Self.upright
            let length = Self.filmHeight * (isTurned ? 1 / aspect : aspect)
            slides.append(Slide(frame: frame, rect: CGRect(x: x, y: height + Self.rowHeader, width: length, height: Self.filmHeight),
                                style: .row, isTurned: isTurned))
            x += length
        }
        strips.append(CGRect(x: start, y: height + Self.rowHeader, width: x - start, height: Self.filmHeight))
        height += Self.rowHeight
    }

    private mutating func addSheet(_ viewed: Darkroom.ViewedRoll, aspect: (Frame) -> Double) {
        add(viewed, .sheet)
        let sheet = ContactSheet(aspects: viewed.frames.map(aspect), width: Self.width - 2 * Self.gap), top = height + Self.sheetHeader
        slides += zip(viewed.frames, sheet.pictures).map {
            Slide(frame: $0, rect: $1.offsetBy(dx: Self.gap, dy: top), style: .sheet)
        }
        strips += sheet.strips.map { $0.offsetBy(dx: Self.gap, dy: top) }
        height = top + sheet.height + Self.gap
    }

    private static func print(_ frame: Frame, at center: CGPoint) -> Slide {
        Slide(frame: frame, rect: CGRect(x: center.x - cell / 2, y: center.y - cell / 2, width: cell, height: cell), style: .prints)
    }

    /// A picture that can be touched.
    func slide(at point: CGPoint) -> Slide? { slides.last { $0.style != .row && $0.rect.contains(point) } }

    /// The roll whose row or label is touched.
    func group(at point: CGPoint) -> Group? {
        groups.first {
            switch $0.style {
            case .row: ($0.y..<$0.y + Self.rowHeight).contains(point.y)
            case .sheet: ($0.y..<$0.y + Self.sheetHeader).contains(point.y)
            case .prints: false
            }
        }
    }

    /// Keeps the centre of a picture on the table, which can only grow downwards.
    static func clamped(_ center: CGPoint) -> CGPoint {
        CGPoint(x: min(width - cell / 2, max(cell / 2, center.x)), y: max(cell / 2, center.y))
    }

    /// What to save for a picture that was laid down with its centre at `point`.
    func place(of frame: Frame, at point: CGPoint) -> SlidePlace? {
        guard let group = groups.first(where: { $0.roll.id == frame.roll }) else { return nil }
        return SlidePlace(frame: frame.id, x: point.x - Self.gap, y: point.y - group.y)
    }

    /// From here on a picture counts as upright, height by width. Square film is a little higher than wide.
    static let upright = 1.05
}

/// The pictures of a whole roll, cut into strips that fit on one sheet.
struct ContactSheet {
    private(set) var pictures: [CGRect] = []
    private(set) var strips: [CGRect] = []
    private(set) var height: CGFloat = 0
    private static let gap: CGFloat = 5

    /// `aspects` are the widths of the pieces of film by their heights.
    init(aspects: [Double], width: CGFloat) {
        let uprights = aspects.filter { $0 < 1 / TableLayout.upright }.count, isShort = aspects.count <= 12
        if aspects.isEmpty { return }
        if uprights == aspects.count {
            addStandingStrips(aspects, width: width, length: isShort ? 3 : 6, columns: isShort ? 4 : 6)
        } else if uprights > 0 {
            addSquares(aspects, width: width)
        } else {
            addLyingStrips(aspects, width: width, length: aspects[0] < 1.05 ? 3 : isShort ? 4 : 6)
        }
    }

    /// Strips of upright pictures stand side by side, and go on below when the width is used up.
    private mutating func addStandingStrips(_ aspects: [Double], width: CGFloat, length: Int, columns: Int) {
        let w = (width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)
        var top: CGFloat = 0
        for (i, start) in stride(from: 0, to: aspects.count, by: length).enumerated() {
            if i > 0, i % columns == 0 { top = height + Self.gap }
            let x = CGFloat(i % columns) * (w + Self.gap)
            var y = top
            for aspect in aspects[start..<min(start + length, aspects.count)] {
                pictures.append(CGRect(x: x, y: y, width: w, height: w / aspect))
                y += w / aspect
            }
            strips.append(CGRect(x: x, y: top, width: w, height: y - top))
            height = max(height, y)
        }
    }

    /// Upright and sideways pictures together: one by one, each in the middle of its square.
    private mutating func addSquares(_ aspects: [Double], width: CGFloat) {
        let columns = 5, cell = width / CGFloat(columns)
        for (i, aspect) in aspects.enumerated() {
            let w = (cell - 6) * min(1, aspect), h = (cell - 6) * min(1, 1 / aspect)
            pictures.append(CGRect(x: CGFloat(i % columns) * cell + (cell - w) / 2, y: CGFloat(i / columns) * cell + (cell - h) / 2,
                                   width: w, height: h))
        }
        strips = pictures
        height = CGFloat((aspects.count + columns - 1) / columns) * cell
    }

    /// Strips of sideways or square pictures, all of one height. The widest fills the sheet.
    private mutating func addLyingStrips(_ aspects: [Double], width: CGFloat, length: Int) {
        let rows = stride(from: 0, to: aspects.count, by: length).map { Array(aspects[$0..<min($0 + length, aspects.count)]) }
        // A short strip must not get higher than a full one of its pictures would be.
        let widest = max(rows.map { $0.reduce(0, +) }.max() ?? 1, Double(length) * (aspects.min() ?? 1))
        let h = width / widest
        for row in rows {
            var x: CGFloat = 0
            for aspect in row {
                pictures.append(CGRect(x: x, y: height, width: h * aspect, height: h))
                x += h * aspect
            }
            strips.append(CGRect(x: 0, y: height, width: x, height: h))
            height += h + Self.gap
        }
        height -= Self.gap
    }
}
