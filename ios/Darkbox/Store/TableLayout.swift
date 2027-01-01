import CoreGraphics
import Foundation

/// Where someone laid a picture by hand, measured from the top left of its roll on the viewing table.
struct SlidePlace: Codable, Equatable {
    var frame: UUID
    var x: Double
    var y: Double
}

/// Where everything lies on the viewing table: two columns, roll by roll.
/// It has a width of its own, which is scaled to that of the screen.
struct TableLayout: Equatable {
    struct Slide: Equatable {
        var frame: Frame
        var center: CGPoint
        var rect: CGRect { CGRect(x: center.x - TableLayout.cell / 2, y: center.y - TableLayout.cell / 2,
                                        width: TableLayout.cell, height: TableLayout.cell) }
    }
    struct Group: Equatable {
        var roll: UUID
        var name: String
        var film: String?
        /// When the last picture was taken.
        var date: Date?
        var origin: CGPoint
    }

    static let width: CGFloat = 400
    static let gap: CGFloat = 14
    static let cell = (width - 3 * gap) / 2
    static let headerHeight: CGFloat = 52

    var groups: [Group] = []
    /// From the lowest to the topmost.
    var slides: [Slide] = []
    var size = CGSize.zero

    /// `places` are in the order in which they were laid down, the topmost last.
    init(rolls: [Darkroom.ViewedRoll] = [], places: [SlidePlace] = []) {
        let step = Self.cell + Self.gap
        var y: CGFloat = 0, origins: [UUID: CGPoint] = [:], frames: [UUID: Frame] = [:]
        let moved = Set(places.map(\.frame))
        for viewed in rolls {
            let origin = CGPoint(x: Self.gap, y: y)
            groups.append(Group(roll: viewed.roll.id, name: viewed.roll.title, film: viewed.roll.film, date: viewed.frames.last?.date, origin: origin))
            // The place of a moved picture stays empty.
            for (i, frame) in viewed.frames.enumerated() {
                if moved.contains(frame.id) {
                    (origins[frame.id], frames[frame.id]) = (origin, frame)
                } else {
                    slides.append(Slide(frame: frame, center: CGPoint(x: origin.x + Self.cell / 2 + CGFloat(i % 2) * step,
                                                                      y: y + Self.headerHeight + Self.cell / 2 + CGFloat(i / 2) * step)))
                }
            }
            y += Self.headerHeight + CGFloat((viewed.frames.count + 1) / 2) * step
        }
        for place in places {
            guard let origin = origins[place.frame], let frame = frames[place.frame] else { continue }
            slides.append(Slide(frame: frame, center: Self.clamped(CGPoint(x: origin.x + place.x, y: origin.y + place.y))))
        }
        size = CGSize(width: Self.width, height: max(y, (slides.map(\.rect.maxY).max() ?? 0) + Self.gap))
    }

    func slide(at point: CGPoint) -> Slide? { slides.last { $0.rect.contains(point) } }

    /// Keeps the centre of a picture on the table, which can only grow downwards.
    static func clamped(_ center: CGPoint) -> CGPoint {
        CGPoint(x: min(width - cell / 2, max(cell / 2, center.x)), y: max(cell / 2, center.y))
    }

    /// What to save for a picture that was laid down with its centre at `point`.
    func place(of frame: Frame, at point: CGPoint) -> SlidePlace? {
        guard let group = groups.first(where: { $0.roll == frame.roll }) else { return nil }
        return SlidePlace(frame: frame.id, x: point.x - group.origin.x, y: point.y - group.origin.y)
    }
}
