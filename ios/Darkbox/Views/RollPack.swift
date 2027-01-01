import SwiftUI

/// A film's small carton with its 135 cassette in front, or its 120 roll, whose film leaves to the right.
/// It lies over the start of the strip and reaches up over the band. It is only a picture: the key below it is part of the strip.
struct RollPack: View {
    var roll: Roll?

    var body: some View {
        let format = roll?.format ?? .f135, place = Place.of(format)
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
            shade.offset(x: place.film.x * place.scale - 1, y: place.film.y * place.scale)
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Color(hex: 0x8C8A84))
                .position(x: place.chevron.x * place.scale, y: place.chevron.y * place.scale)
        }
        .frame(width: Place.side * place.scale, height: Place.side * place.scale)
        .offset(x: Place.margin - place.cartonX * place.scale, y: -place.film.y * place.scale)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// How much of the strip the pack covers, up to where the film leaves it.
    static func width(for roll: Roll?) -> Double {
        let place = Place.of(roll?.format ?? .f135)
        return Place.margin + (place.film.x - place.cartonX) * place.scale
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
            Text(roll?.title ?? tr("新卷")).font(.box(11, .extraBold)).foregroundStyle(Color.filmBlack)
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
            .frame(width: 30, height: StripView.height)
    }
}

/// Where things are in the pictures of one format, in their pixels.
private struct Place {
    /// All pictures are squares of this size.
    static let side = 720.0
    /// From the edge of the screen to the carton, in points.
    static let margin = 5.0

    /// Makes the opening for the film as high as the strip.
    var scale: Double
    var cartonX: Double
    /// The top of the opening.
    var film: CGPoint
    /// The front of the carton.
    var name: CGRect
    var chevron: CGPoint

    static func of(_ format: FilmFormat) -> Place { format == .f120 ? paperRoll : cassette }

    private static let cassette = Place(scale: 0.3039, cartonX: 202.7, film: CGPoint(x: 529, y: 284.3),
                                        name: CGRect(x: 206, y: 374, width: 106, height: 104), chevron: CGPoint(x: 255, y: 347))
    private static let paperRoll = Place(scale: 0.1799, cartonX: 145.6, film: CGPoint(x: 592.3, y: 185),
                                         name: CGRect(x: 152, y: 408, width: 220, height: 122), chevron: CGPoint(x: 256, y: 374))
}
