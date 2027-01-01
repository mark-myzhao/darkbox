import SwiftUI

/// The film runs back into its cassette before it is developed, while the counter runs down.
struct Rewind {
    var frames: Int
    private let start = Date.now

    init(frames: Int) { self.frames = frames }

    /// In seconds.
    static func duration(frames: Int) -> Double { min(1.1, 0.7 + 0.02 * Double(frames)) }

    /// 0...1, slower at both ends.
    func progress(at time: Date) -> Double {
        let t = min(1, max(0, time.timeIntervalSince(start) / Self.duration(frames: frames)))
        return t * t * (3 - 2 * t)
    }

    func framesLeft(at time: Date) -> Int { Int((Double(frames) * (1 - progress(at: time))).rounded()) }
}

/// What the finder shows while a roll is developed: its pack, the film that still has to go in, and then how far it is.
struct DevelopingRoll: View {
    var roll: Roll
    /// Nil once all film is in the cassette.
    var rewind: Rewind?
    var progress: String

    var body: some View {
        GeometryReader { finder in
            let place = PackPlace.of(roll.format), size = finder.size
            let scale = (roll.format == .f120 ? 0.3 : 0.4) * size.width / 374
            let lip = CGPoint(x: size.width * 0.46, y: size.height * 0.44), filmHeight = place.filmHeight * scale
            ZStack(alignment: .topLeading) {
                if let rewind {
                    TimelineView(.animation) { time in
                        let length = size.width * 1.5
                        ExposedFilm(format: roll.format, length: length, pulledIn: length * rewind.progress(at: time.date))
                    }
                    .overlay(alignment: .leading) { LipShade().frame(width: 28) }
                    .frame(width: size.width - lip.x, height: filmHeight)
                    .offset(x: lip.x, y: lip.y - filmHeight / 2)
                }
                PackPicture(roll: roll, scale: scale)
                    .offset(x: lip.x - place.filmX * scale, y: lip.y - place.middleY * scale)
                    .accessibilityHidden(true)
                if rewind == nil {
                    Text(progress).font(.system(size: 22, weight: .bold)).foregroundStyle(Color.cream).monospacedDigit()
                        .position(x: size.width / 2, y: size.height * 0.8)
                }
            }
        }
    }
}

/// Film with pictures on it that cannot be seen yet.
private struct ExposedFilm: View {
    var format: FilmFormat
    var length: Double
    /// How much of it is in the cassette already.
    var pulledIn: Double

    var body: some View {
        Canvas { context, size in
            let h = Double(size.height), width = Double(size.width), isSmall = format == .f135
            guard h > 0 else { return }
            context.clip(to: Path(CGRect(x: 0, y: 0, width: max(0, length - pulledIn), height: h)))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x110E0C)))
            let pitch = h * (isSmall ? 1.086 : 0.99), gap = h * 0.056, pictureHeight = h * (isSmall ? 0.686 : 0.91)
            for x in stride(from: -pulledIn.truncatingRemainder(dividingBy: pitch), to: width, by: pitch) {
                let picture = CGRect(x: x + gap / 2, y: (h - pictureHeight) / 2, width: pitch - gap, height: pictureHeight)
                context.fill(Path(picture), with: .color(Color(hex: 0x3A2A20)))
            }
            guard isSmall else { return }       // 120 film has no perforations
            let step = pitch / 8
            for x in stride(from: -pulledIn.truncatingRemainder(dividingBy: step), to: width, by: step) {
                for y in [0.055, 0.86] {
                    context.fill(Path(roundedRect: CGRect(x: x, y: h * y, width: step * 0.52, height: h * 0.085), cornerRadius: 1.5),
                                 with: .color(Color(hex: 0x3A120B)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
