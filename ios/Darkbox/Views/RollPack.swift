import SwiftUI

/// The pack of the open roll. It lies over the start of the strip and reaches a little over the band.
/// It is only a picture: the key below it is part of the strip.
struct RollPack: View {
    var roll: Roll?

    var body: some View {
        let place = PackPlace.of(roll?.format ?? .f135)
        let top = StripView.height / 2 - place.middleY * place.stripScale
        ZStack(alignment: .topLeading) {
            PackPicture(roll: roll, scale: place.stripScale)
            LipShade().frame(width: 22, height: StripView.height).offset(x: place.filmX * place.stripScale - 1, y: -top)
            chevron.position(x: place.cartonTop.x * place.stripScale, y: place.cartonTop.y * place.stripScale - 12.5)      // just over the carton
        }
        .frame(width: PackPlace.side * place.stripScale, height: PackPlace.side * place.stripScale)
        .offset(x: PackPlace.margin - place.cartonX * place.stripScale, y: top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// How much of the strip the pack covers, up to where the film leaves it.
    static func width(for roll: Roll?) -> Double {
        let place = PackPlace.of(roll?.format ?? .f135)
        return PackPlace.margin + (place.filmX - place.cartonX) * place.stripScale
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

/// The shade of a pack on the film that leaves it.
struct LipShade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0.78), location: 0), .init(color: .black.opacity(0.42), location: 0.22),
                               .init(color: .black.opacity(0.12), location: 0.6), .init(color: .clear, location: 1)],
                       startPoint: .leading, endPoint: .trailing)
    }
}

/// A film's small carton with its 135 cassette in front, or its 120 roll, whose film leaves to the right.
struct PackPicture: View {
    var roll: Roll?
    /// Points per pixel of the picture.
    var scale: Double

    var body: some View {
        let format = roll?.format ?? .f135
        Group {
            if let printed = roll?.film.flatMap({ Self.picture(of: $0, format: format) }) {
                Image(uiImage: printed).resizable()
            } else {
                plain(format, PackPlace.of(format))
            }
        }
        .compositingGroup()     // one shadow for all of it
        .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1.5)
        .shadow(color: .black.opacity(0.22), radius: 7, y: 5)
        .frame(width: PackPlace.side * scale, height: PackPlace.side * scale)
    }

    /// Nil if the film was never sold in this format.
    static func picture(of film: String, format: FilmFormat) -> UIImage? {
        picture("\(FilmCatalog.shared.film(film).box.id)_\(format.rawValue)")
    }

    private static func picture(_ name: String) -> UIImage? { UIImage(named: name + ".webp") }

    /// For a roll without a film of its own: in its colour, with its name on the carton.
    private func plain(_ format: FilmFormat, _ place: PackPlace) -> some View {
        ZStack(alignment: .topLeading) {
            if let pack = Self.picture("plain_\(format.rawValue)"), let label = Self.picture("plain_\(format.rawValue)_label") {
                // The render is see-through where the pack is printed.
                (roll.map(Sleeve.color(of:)) ?? .cream).overlay(Color(hex: 0x8A7F68).opacity(0.06)).mask { Image(uiImage: label).resizable() }
                Image(uiImage: pack).resizable()
            }
            Text(roll?.title ?? tr("新卷")).font(.box(place.nameSize * scale, .extraBold)).foregroundStyle(Color.filmBlack)
                .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                .frame(width: place.name.width * scale, height: place.name.height * scale)
                .offset(x: place.name.minX * scale, y: place.name.minY * scale)
        }
    }
}

/// Where things are in the pictures of one format, in their pixels.
struct PackPlace {
    /// All pictures are squares of this size.
    static let side = 720.0
    /// From the edge of the screen to the carton, in points.
    static let margin = 5.0

    /// Points per pixel over the strip.
    var stripScale: Double
    var cartonX: Double
    /// Where the film leaves the pack.
    var filmX: Double
    /// The middle of the cassette or roll.
    var middleY: Double
    /// The middle of the carton's front, at its upper edge.
    var cartonTop: CGPoint
    /// The room for the name on the carton.
    var name: CGRect
    var nameSize: Double
    /// How high the film is.
    var filmHeight: Double

    static func of(_ format: FilmFormat) -> PackPlace { format == .f120 ? paperRoll : cassette }

    /// Where the pack of a roll lies on the viewing table, measured from the top left of the roll, and where its film begins.
    static func onTable(_ format: FilmFormat, style: TableLayout.Style) -> (frame: CGRect, filmX: CGFloat) {
        let place = of(format), isRow = style == .row
        let scale = (isRow ? 0.158 : 0.103) * (format == .f120 ? 0.724 : 1), x = isRow ? 6.0 : 8, middle = isRow ? 70.0 : 32
        return (CGRect(x: x, y: middle - place.middleY * scale, width: side * scale, height: side * scale), x + place.filmX * scale)
    }

    private static let cassette = PackPlace(stripScale: 0.183, cartonX: 202.7, filmX: 529, middleY: 381,
                                            cartonTop: CGPoint(x: 258, y: 369.3),
                                            name: CGRect(x: 206, y: 374, width: 106, height: 104), nameSize: 44, filmHeight: 327.6)
    private static let paperRoll = PackPlace(stripScale: 0.133, cartonX: 145.6, filmX: 592.3, middleY: 392,
                                             cartonTop: CGPoint(x: 261, y: 402.9),
                                             name: CGRect(x: 152, y: 408, width: 220, height: 122), nameSize: 60, filmHeight: 452)
}
