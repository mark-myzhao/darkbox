import SwiftUI

/// What is printed on a film's box besides its name.
struct CartonPrint {
    var title: String, speed: String
    var iso: Int
    var process: String, kind: String
    var isTungsten: Bool

    init(_ film: FilmStock) {
        switch film.id {
        case "fujifilm_c200": (title, speed) = ("FUJICOLOR", "C200")
        case "fujifilm_xtra_400": (title, speed) = ("SUPERIA", "X-TRA 400")
        default:
            let words = film.name.split(separator: " ").dropFirst()
            (title, speed) = (words.dropLast().joined(separator: " ").uppercased(), String(words.last ?? ""))
        }
        iso = Int(speed.split { !$0.isNumber }.last ?? "") ?? 100
        isTungsten = speed.hasSuffix("T")
        let isCinema = film.use == .cinema
        process = film.id.contains("kodachrome") ? "K-14" : !film.isNegative ? "E-6" : isCinema ? "ECN-2" : "C-41"
        kind = !film.isNegative ? tr("彩色反转片") : isCinema ? tr("电影负片") : tr("彩色负片")
    }

    var din: Int { Int((10 * log10(Double(iso))).rounded()) + 1 }
}

/// A film box standing on the table: the front, and the lid and the end that go back from it at an angle.
struct Carton: View {
    /// How high the tallest box is.
    static let height = Shape.of(.f135).size.height

    private struct Shape {
        var front: CGSize, depth: CGSize
        var titleSize: Double, speedSize: Double, bandHeight: Double, barcodeHeight: Double
        var pushKeySize: Double, pushAlignment: Alignment, pushInsets: EdgeInsets
        var size: CGSize { CGSize(width: front.width + depth.width, height: front.height + depth.height) }

        /// 120 comes in a slim box that is square at the end.
        static func of(_ format: FilmFormat) -> Shape {
            switch format {
            case .f135: Shape(front: CGSize(width: 246, height: 164), depth: CGSize(width: 54, height: 30),
                        titleSize: 47, speedSize: 44, bandHeight: 34, barcodeHeight: 20, pushKeySize: 32,
                        pushAlignment: .bottomTrailing, pushInsets: EdgeInsets(top: 0, leading: 0, bottom: 43, trailing: 10))
            case .f120: Shape(front: CGSize(width: 258, height: 100), depth: CGSize(width: 50, height: 27.8),
                        titleSize: 34, speedSize: 32, bandHeight: 26, barcodeHeight: 15, pushKeySize: 24,
                        pushAlignment: .topTrailing, pushInsets: EdgeInsets(top: 3, leading: 0, bottom: 0, trailing: 34))
            }
        }
    }

    var film: FilmStock
    var format = FilmFormat.f135
    /// How far the film is pushed. Nil if that cannot be chosen here.
    var push: Binding<Int>?
    /// Turns the box to its other format. Nil if there is none.
    var turn: (() -> Void)?

    private var shape: Shape { .of(format) }
    private var isSlim: Bool { format == .f120 }
    private var print: CartonPrint { CartonPrint(film) }
    private var color: Color { Sleeve.color(film.id) }

    var body: some View {
        let slope = shape.depth.height / shape.depth.width
        ZStack(alignment: .topLeading) {
            shadow
            lid.frame(width: shape.front.width, height: shape.depth.height)
                .transformEffect(CGAffineTransform(a: 1, b: 0, c: -1 / slope, d: 1, tx: shape.depth.width, ty: 0))
            Button { turn?() } label: { end }
                .buttonStyle(PlainPress())
                .disabled(turn == nil)
                .frame(width: shape.depth.width, height: shape.front.height)
                .transformEffect(CGAffineTransform(a: 1, b: -slope, c: 0, d: 1, tx: 0, ty: 0))
                .offset(x: shape.front.width, y: shape.depth.height)
                .accessibilityLabel(tr("画幅 \(format.rawValue)，\(format.capacity) 张"))
            face.frame(width: shape.front.width, height: shape.front.height).offset(y: shape.depth.height)
        }
        .frame(width: shape.size.width, height: shape.size.height, alignment: .topLeading)
        .foregroundStyle(Color.filmBlack)
    }

    private var shadow: some View {
        ZStack {
            Ellipse().fill(.black.opacity(0.45)).frame(width: shape.size.width, height: 26).blur(radius: 10)
                .position(x: shape.size.width / 2, y: shape.size.height)
            Rectangle().fill(.black.opacity(0.6)).frame(width: shape.front.width, height: 4).blur(radius: 2)
                .position(x: shape.front.width / 2, y: shape.size.height)
        }
    }

    private var lid: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Text(print.title + " " + print.speed).font(.box(10, .extraBold)).kerning(0.8).opacity(0.8)
            Spacer()
            HStack(spacing: 1) {
                ForEach([0x1E9CC9, 0xCC2E7A, 0xF0D21C, 0x1B1915] as [UInt32], id: \.self) { Color(hex: $0).frame(width: 6, height: 6) }
            }
            .padding(.bottom, 2)
        }
        .padding(EdgeInsets(top: 0, leading: 14, bottom: 5, trailing: 10))
        .frame(maxHeight: .infinity, alignment: .bottom)
        .background(Board(color: color).overlay(.white.opacity(0.3)))
        .accessibilityHidden(true)
    }

    private var end: some View {
        VStack(spacing: 0) {
            Text(format.rawValue).font(.latin(12, heavy: true)).kerning(0.7)
            Text("\(format.capacity)").font(.box(36, .extraBold)).contentTransition(.numericText())
            Text("EXP").font(.latin(9, heavy: true)).kerning(1.2)
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Color(hex: 0x1B1915)
                LinearGradient(colors: [.white.opacity(0.1), .black.opacity(0.28)], startPoint: .leading, endPoint: .trailing)
                Grain(strength: 1)
            }
        }
        .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.13)).frame(width: 1) }
        .contentShape(Rectangle())
    }

    private var face: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("ISO \(String(print.iso))/\(print.din)°").font(.latin(11, heavy: true)).kerning(0.4)
                Spacer()
                Image(systemName: print.isTungsten ? "lightbulb" : "sun.max").font(.system(size: 12, weight: .semibold))
                    .accessibilityLabel(print.isTungsten ? tr("灯光型") : tr("日光型"))
            }
            .padding(EdgeInsets(top: isSlim ? 9 : 11, leading: 14, bottom: isSlim ? 2 : 4, trailing: 12))
            name {
                Text(print.title).font(.box(shape.titleSize, .extraBold)).minimumScaleFactor(0.6)
                Text(print.speed).font(.box(shape.speedSize, .regular))
            }
            .lineLimit(1)
            .padding(.leading, 13).padding(.trailing, 10)
            Spacer(minLength: 0)
            band
        }
        .background(alignment: .topTrailing) { emblem }
        .background(Board(color: color))
        .overlay(alignment: shape.pushAlignment) {
            if let push { PushLabel(push: push, keySize: shape.pushKeySize).padding(shape.pushInsets) }
        }
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.5)).frame(height: 1) }
        .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.22)).frame(width: 1) }
        .clipped()
    }

    /// One line on the slim box, two on the other.
    private var name: AnyLayout {
        isSlim ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 9)) : AnyLayout(VStackLayout(alignment: .leading, spacing: -9))
    }

    /// The end of a film can, printed very faintly.
    private var emblem: some View {
        ZStack {
            Circle().strokeBorder(lineWidth: 36).frame(width: 116)
            Circle().strokeBorder(lineWidth: 1).frame(width: 142)
        }
        .opacity(0.07)
        .frame(width: 142, height: 142)
        .scaleEffect(isSlim ? 0.7 : 1, anchor: .topTrailing)
        .offset(x: isSlim ? 40 : 54, y: isSlim ? -14 : -12)
    }

    private var band: some View {
        HStack(spacing: 8) {
            Text(print.kind).font(.system(size: 11, weight: .medium))
            Text(print.process).font(.latin(10, heavy: true)).padding(.horizontal, 5).padding(.vertical, 1)
                .overlay(Capsule().strokeBorder(lineWidth: 0.75))
            Spacer()
            Barcode(seed: film.id).frame(width: 54, height: shape.barcodeHeight)
        }
        .foregroundStyle(Color.board)
        .padding(.leading, 14).padding(.trailing, 9)
        .frame(height: shape.bandHeight)
        .background(Color(hex: 0x1B1915))
        .overlay(alignment: .top) { Rectangle().fill(Color.board).frame(height: 2.5).offset(y: -2.5) }
    }
}

/// Does not dim when disabled: a box that cannot be turned is still a whole box.
private struct PlainPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.8 : 1) }
}

/// A paper label stuck on the box, with one round key per choice.
private struct PushLabel: View {
    @Binding var push: Int
    var keySize: Double

    var body: some View {
        HStack(spacing: 2) {
            Text(tr("增感")).font(.system(size: 11, weight: .bold)).padding(.trailing, 4).accessibilityHidden(true)
            ForEach(FilmStock.pushes.indices, id: \.self) { stops in
                let on = stops == push
                Button { push = stops } label: {
                    Text(stops == 0 ? "0" : "+\(stops)").font(.latin(12, heavy: true))
                        .foregroundStyle(on ? Color.board : Color.filmBlack)
                        .frame(width: keySize, height: keySize)
                        .background {
                            Circle().fill(on ? AnyShapeStyle(Color.filmBlack) : AnyShapeStyle(LinearGradient.ivory))
                                .shadow(color: .black.opacity(on ? 0 : 0.3), radius: 1, y: 1)
                        }
                        .overlay { Circle().strokeBorder(Color.filmBlack.opacity(0.55), lineWidth: 1) }
                        .tallerTouchArea(10)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("增感 \(stops) 档"))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.leading, 9).padding(.trailing, 3)
        .frame(height: keySize + 6)
        .background(Color(hex: 0xF6F2E6), in: RoundedRectangle(cornerRadius: 2))
        .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
        .rotationEffect(.degrees(-1.2))
    }
}

/// Bars that are always the same for the same film.
private struct Barcode: View {
    var seed: String

    var body: some View {
        Canvas { context, size in
            var hash = seed.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            var x = 3.0
            while true {
                hash = (hash ^ (hash >> 13)) &* 1274126177
                let width = Double(1 + hash % 3), gap = Double(1 + (hash >> 4) % 3)
                guard x + width <= size.width - 3 else { break }
                context.fill(Path(CGRect(x: x, y: 2, width: width, height: size.height - 4)), with: .color(.filmBlack))
                x += width + gap
            }
        }
        .background(Color.board)
        .accessibilityHidden(true)
    }
}

/// The box of the loaded film in a tray, on the panel. The film cannot be changed.
struct FilmTray: View {
    /// Such a phone is often narrow too, for example with a zoomed display.
    @Environment(\.isShortScreen) private var isShortScreen
    var film: FilmStock
    var format: FilmFormat

    var body: some View {
        HStack(spacing: 10) {
            Carton(film: film.box, format: format).scaleEffect(isShortScreen ? 0.28 : 0.42)
                .frame(width: isShortScreen ? 96 : 150, height: isShortScreen ? 70 : 96).allowsHitTesting(false).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(film.label).font(.box(24, .extraBold)).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    Image(systemName: "lock").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.mute)
                        .accessibilityLabel(tr("已锁定"))
                }
                HStack(spacing: 8) {
                    Text(film.isNegative ? tr("负片") : tr("反转片")).scaledFont(12) { .system(size: $0, weight: .medium) }
                    Rectangle().fill(Color.edge).frame(width: 1, height: 14)
                    (Text(format.rawValue + " ") + Text("\(format.capacity)").foregroundStyle(Color.ink) + Text(" EXP"))
                        .scaledFont(12) { .latin($0, heavy: true) }
                }
                .foregroundStyle(Color.mute).minimumScaleFactor(0.5)
            }
            .lineLimit(1)
        }
        .padding(EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 14))
        .sunken(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}
