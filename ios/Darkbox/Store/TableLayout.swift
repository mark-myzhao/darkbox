import CoreGraphics
import Foundation

/// Where someone laid a picture by hand, measured from the top left of its day on the viewing table.
struct SlidePlace: Codable, Equatable {
    var frame: UUID
    var x: Double
    var y: Double
}

/// Where everything lies on the viewing table: two columns day by day, with free room on both sides.
/// It has a size of its own, and the screen shows it larger or smaller.
struct TableLayout: Equatable {
    struct Slide: Equatable {
        var frame: Frame
        var center: CGPoint
        var rect: CGRect { CGRect(x: center.x - TableLayout.cell / 2, y: center.y - TableLayout.cell / 2,
                                        width: TableLayout.cell, height: TableLayout.cell) }
    }
    struct Day: Equatable {
        var date: Date
        var origin: CGPoint
    }

    /// The width of the two columns, which fills the screen at first.
    static let columns: CGFloat = 400
    static let side: CGFloat = 300
    static let width = columns + 2 * side
    static let gap: CGFloat = 14
    static let cell = (columns - 3 * gap) / 2
    static let headerHeight: CGFloat = 52

    var days: [Day] = []
    /// From the lowest to the topmost.
    var slides: [Slide] = []
    var size = CGSize.zero

    /// `places` are in the order in which they were laid down, the topmost last.
    init(days: [Darkroom.Day], places: [SlidePlace]) {
        let step = Self.cell + Self.gap
        var y: CGFloat = 0, origins: [UUID: CGPoint] = [:], frames: [UUID: Frame] = [:]
        let moved = Set(places.map(\.frame))
        for day in days {
            let origin = CGPoint(x: Self.side + Self.gap, y: y)
            self.days.append(Day(date: day.id, origin: origin))
            // The place of a moved picture stays empty.
            for (i, frame) in day.frames.enumerated() {
                if moved.contains(frame.id) {
                    (origins[frame.id], frames[frame.id]) = (origin, frame)
                } else {
                    slides.append(Slide(frame: frame, center: CGPoint(x: origin.x + Self.cell / 2 + CGFloat(i % 2) * step,
                                                                      y: y + Self.headerHeight + Self.cell / 2 + CGFloat(i / 2) * step)))
                }
            }
            y += Self.headerHeight + CGFloat((day.frames.count + 1) / 2) * step
        }
        for place in places {
            guard let origin = origins[place.frame], let frame = frames[place.frame] else { continue }
            slides.append(Slide(frame: frame, center: Self.clamped(CGPoint(x: origin.x + place.x, y: origin.y + place.y))))
        }
        size = CGSize(width: Self.width, height: max(y, (slides.map(\.rect.maxY).max() ?? 0) + Self.gap))
    }

    func slide(at point: CGPoint) -> Slide? { slides.last { $0.rect.contains(point) } }

    /// The picture at this point, otherwise the one whose middle is closest, if it is not further away than its
    /// neighbour would be.
    func nearestSlide(to point: CGPoint) -> Slide? {
        if let slide = slide(at: point) { return slide }
        func distance(_ slide: Slide) -> CGFloat { hypot(slide.center.x - point.x, slide.center.y - point.y) }
        return slides.min { distance($0) < distance($1) }.flatMap { distance($0) <= Self.cell ? $0 : nil }
    }

    /// Keeps the centre of a picture on the table, which can only grow downwards.
    static func clamped(_ center: CGPoint) -> CGPoint {
        CGPoint(x: min(width - cell / 2, max(cell / 2, center.x)), y: max(cell / 2, center.y))
    }

    /// What to save for a picture that was laid down with its centre at `point`.
    func place(of frame: Frame, at point: CGPoint) -> SlidePlace? {
        guard let day = days.first(where: { $0.date == frame.day }) else { return nil }
        return SlidePlace(frame: frame.id, x: point.x - day.origin.x, y: point.y - day.origin.y)
    }
}
