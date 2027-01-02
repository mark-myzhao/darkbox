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

/// A roll in the finder: its pack, and the film that leaves it to the right.
struct RollInFinder<Film: View>: View {
    var roll: Roll
    /// Gets the room between the pack and the edge of the finder.
    @ViewBuilder var film: (CGSize) -> Film

    var body: some View {
        GeometryReader { finder in
            let place = PackPlace.of(roll.format), size = finder.size
            let scale = (roll.format == .f120 ? 0.3 : 0.4) * size.width / 374
            let lip = CGPoint(x: size.width * 0.46, y: size.height * 0.44)
            let slot = CGSize(width: size.width - lip.x, height: place.filmHeight * scale)
            ZStack(alignment: .topLeading) {
                film(slot)
                    .frame(width: slot.width, height: slot.height, alignment: .leading)
                    .clipped()
                    .offset(x: lip.x, y: lip.y - slot.height / 2)
                PackPicture(roll: roll, scale: scale)
                    .offset(x: lip.x - place.filmX * scale, y: lip.y - place.middleY * scale)
            }
        }
        .accessibilityHidden(true)
    }
}

/// What the finder shows while a roll is developed: the film that still has to go in, then the negatives that are finished.
struct DevelopingRoll: View {
    var roll: Roll
    /// Nil once all film is in the cassette.
    var rewind: Rewind?
    var negatives: [Frame]
    var progress: String

    var body: some View {
        RollInFinder(roll: roll) { slot in
            if let rewind {
                TimelineView(.animation) { time in
                    let length = slot.width * 2.8
                    FilmLength(format: roll.format, length: length, pulledIn: length * rewind.progress(at: time.date))
                }
                .overlay(alignment: .leading) { LipShade().frame(width: 28) }
            } else {
                FinishedNegatives(negatives: negatives)
            }
        }
        .overlay {
            if rewind == nil {
                GeometryReader { finder in
                    Text(progress).font(.system(size: 22, weight: .bold)).foregroundStyle(Color.cream).monospacedDigit()
                        .position(x: finder.size.width / 2, y: finder.size.height * 0.8)
                }
            }
        }
    }
}

/// Negatives that come out of their pack one after the other, the first in front.
private struct FinishedNegatives: View {
    @Environment(Darkroom.self) private var room
    var negatives: [Frame]
    /// The latest first, no more than can be seen.
    @State private var pieces: [(id: UUID, picture: CGImage)] = []

    var body: some View {
        HStack(spacing: 0) {
            ForEach(pieces, id: \.id) { piece in
                // An upright picture lies on its side on the film.
                Image(decorative: piece.picture, scale: 1, orientation: piece.picture.width < piece.picture.height ? .left : .up)
                    .resizable().scaledToFit()
                    .background(Color(hex: 0xF2E6D2))       // light from behind
                    .transition(.move(edge: .leading))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .overlay(alignment: .leading) { if !pieces.isEmpty { LipShade().frame(width: 28) } }
        .sensoryFeedback(.selection, trigger: pieces.first?.id)
        .task(id: negatives.count) {
            for negative in negatives.suffix(3) where !pieces.contains(where: { $0.id == negative.id }) {
                let picture = await room.slide(of: negative)
                if Task.isCancelled { return }
                guard let picture else { continue }
                withAnimation(.smooth(duration: 0.4)) { pieces = Array(([(id: negative.id, picture: picture)] + pieces).prefix(3)) }
            }
        }
    }
}

/// A piece of film in front of its pack, with pictures that cannot be seen yet, or new.
struct FilmLength: View, Animatable {
    var format: FilmFormat
    var isNew = false
    var length: Double
    /// How much of it is in the pack.
    var pulledIn: Double
    var animatableData: Double { get { pulledIn } set { pulledIn = newValue } }

    var body: some View {
        Canvas { context, size in
            let h = Double(size.height), width = Double(size.width), isSmall = format == .f135
            guard h > 0 else { return }
            context.clip(to: Path(CGRect(x: 0, y: 0, width: max(0, length - pulledIn), height: h)))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: isNew ? 0x4B3C36 : 0x110E0C)))
            let pitch = h * (isSmall ? 1.086 : 0.99), gap = h * 0.056, pictureHeight = h * (isSmall ? 0.686 : 0.91)
            for x in stride(from: -pulledIn.truncatingRemainder(dividingBy: pitch), to: width, by: pitch) where !isNew {
                let picture = CGRect(x: x + gap / 2, y: (h - pictureHeight) / 2, width: pitch - gap, height: pictureHeight)
                context.fill(Path(picture), with: .color(Color(hex: 0x3A2A20)))
            }
            guard isSmall else { return }       // 120 film has no perforations
            let step = pitch / 8
            for x in stride(from: -pulledIn.truncatingRemainder(dividingBy: step), to: width, by: step) {
                for y in [0.055, 0.86] {
                    context.fill(Path(roundedRect: CGRect(x: x, y: h * y, width: step * 0.52, height: h * 0.085), cornerRadius: 1.5),
                                 with: .color(Color(hex: isNew ? 0x1B0B08 : 0x3A120B)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
