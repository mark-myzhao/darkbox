import SwiftUI

/// A film's small carton with its 135 cassette in front, or its 120 roll, whose film leaves to the right.
/// It lies over the start of the strip and reaches a little over the band. It is only a picture: the key below it is part of the strip.
struct RollPack: View {
    var roll: Roll?

    var body: some View {
        let format = roll?.format ?? .f135, place = Place.of(format)
        let top = StripView.height / 2 - place.middleY * place.scale
        ZStack(alignment: .topLeading) {
            Group {
                if let printed = roll?.film.flatMap({ Self.picture(of: $0, format: format) }) {
                    Image(uiImage: printed).resizable()
                } else {
                    plain(format, place)
                }
            }
            .compositingGroup()     // one shadow for all of it
            .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1.5)
            .shadow(color: .black.opacity(0.22), radius: 7, y: 5)
            shade.offset(x: place.filmX * place.scale - 1, y: -top)
            chevron.position(x: place.cartonTop.x * place.scale, y: place.cartonTop.y * place.scale - 12.5)      // just over the carton
        }
        .frame(width: Place.side * place.scale, height: Place.side * place.scale)
        .offset(x: Place.margin - place.cartonX * place.scale, y: top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// How much of the strip the pack covers, up to where the film leaves it.
    static func width(for roll: Roll?) -> Double {
        let place = Place.of(roll?.format ?? .f135)
        return Place.margin + (place.filmX - place.cartonX) * place.scale
    }

    /// Nil if the film was never sold in this format.
    static func picture(of film: String, format: FilmFormat) -> UIImage? {
        picture("\(FilmCatalog.shared.film(film).box.id)_\(format.rawValue)")
    }

    private static func picture(_ name: String) -> UIImage? { UIImage(named: name + ".webp") }

    /// For a roll without a film of its own: in its colour, with its name on the carton.
    private func plain(_ format: FilmFormat, _ place: Place) -> some View {
        ZStack(alignment: .topLeading) {
            if let pack = Self.picture("plain_\(format.rawValue)"), let label = Self.picture("plain_\(format.rawValue)_label") {
                // The render is see-through where the pack is printed.
                (roll.map(Sleeve.color(of:)) ?? .cream).overlay(Color(hex: 0x8A7F68).opacity(0.06)).mask { Image(uiImage: label).resizable() }
                Image(uiImage: pack).resizable()
            }
            Text(roll?.title ?? tr("新卷")).font(.box(8, .extraBold)).foregroundStyle(Color.filmBlack)
                .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                .frame(width: place.name.width * place.scale, height: place.name.height * place.scale)
                .offset(x: place.name.minX * place.scale, y: place.name.minY * place.scale)
        }
    }

    /// The shade of the pack on the film that leaves it.
    private var shade: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0.78), location: 0), .init(color: .black.opacity(0.42), location: 0.22),
                               .init(color: .black.opacity(0.12), location: 0.6), .init(color: .clear, location: 1)],
                       startPoint: .leading, endPoint: .trailing)
            .frame(width: 22, height: StripView.height)
    }

    /// Says that there is a list to open.
    private var chevron: some View {
        Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(Color.cream)
            .frame(width: 15, height: 15)
            .background(Color(hex: 0x1B1A17), in: Circle())
            .background { Circle().stroke(.white.opacity(0.16), lineWidth: 2) }        // a fine edge around the badge
            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
    }
}

/// Where things are in the pictures of one format, in their pixels.
private struct Place {
    /// All pictures are squares of this size.
    static let side = 720.0
    /// From the edge of the screen to the carton, in points.
    static let margin = 5.0

    /// Points per pixel.
    var scale: Double
    var cartonX: Double
    /// Where the film leaves the pack.
    var filmX: Double
    /// The middle of the cassette or roll, which lies in the middle of the strip.
    var middleY: Double
    /// The middle of the carton's front, at its upper edge.
    var cartonTop: CGPoint
    /// The room for the name on the carton.
    var name: CGRect

    static func of(_ format: FilmFormat) -> Place { format == .f120 ? paperRoll : cassette }

    private static let cassette = Place(scale: 0.183, cartonX: 202.7, filmX: 529, middleY: 381, cartonTop: CGPoint(x: 258, y: 369.3),
                                        name: CGRect(x: 206, y: 374, width: 106, height: 104))
    private static let paperRoll = Place(scale: 0.133, cartonX: 145.6, filmX: 592.3, middleY: 392, cartonTop: CGPoint(x: 261, y: 402.9),
                                         name: CGRect(x: 152, y: 408, width: 220, height: 122))
}
