import SwiftUI

/// Paper grain and cardboard fibres, drawn once and repeated.
private enum PaperTexture {
    static let grain = tile(width: 360, height: 360, isWhite: false) { random, width, height in
        let noise = (0..<width * height).map { _ in random.next() }
        return (0..<width * height).map { i in
            let x = i % width, y = i / width, right = (x + 1) % width, below = (y + 1) % height * width
            let soft = (noise[i] + noise[y * width + right] + noise[below + x] + noise[below + right]) / 4
            return 0.34 * soft - 0.11
        }
    }

    /// Streaks along the board.
    static let fibre = tile(width: 480, height: 240, isWhite: true) { random, width, height in
        (0..<height).flatMap { _ in
            let knots = (0..<4).map { _ in random.next() }
            return (0..<width).map { x in
                let at = Double(x) / Double(width) * 4, i = Int(at), t = at - Double(i), smooth = t * t * (3 - 2 * t)
                return 0.17 * (knots[i] * (1 - smooth) + knots[(i + 1) % 4] * smooth) - 0.055
            }
        }
    }

    struct Random {
        private var state: UInt64 = 7
        mutating func next() -> Double {        // SplitMix64
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
    }

    private static func tile(width: Int, height: Int, isWhite: Bool,
                             opacity: (inout Random, Int, Int) -> [Double]) -> Image {
        var random = Random()
        let bytes = opacity(&random, width, height).flatMap { value -> [UInt8] in
            let alpha = UInt8(max(0, min(1, value)) * 255), colour = isWhite ? alpha : 0
            return [colour, colour, colour, alpha]
        }
        guard let data = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return Image(systemName: "square") }
        return Image(decorative: image, scale: 2).resizable(resizingMode: .tile)
    }
}

/// Lies over a surface to make it paper.
struct Grain: View {
    var strength = 0.4
    var body: some View { PaperTexture.grain.opacity(strength).allowsHitTesting(false) }
}

/// Printed cardboard, lit from above.
struct Board: View {
    var color: Color
    var body: some View {
        ZStack {
            color
            LinearGradient(stops: [.init(color: .white.opacity(0.2), location: 0), .init(color: .clear, location: 0.46),
                                   .init(color: .black.opacity(0.1), location: 1)], startPoint: .top, endPoint: .bottom)
            PaperTexture.fibre
            Grain(strength: 1)
        }
        .allowsHitTesting(false)
    }
}

/// The paper of a sheet, brightest in the middle.
struct SheetPaper: View {
    var body: some View {
        ZStack {
            Color.sheet
            RadialGradient(colors: [.sheetLight, .clear], center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: 330)
            Grain()
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// A fine edge that catches the light on top, and a soft shadow on what lies below.
    func raised<S: InsettableShape>(_ shape: S, isPressed: Bool = false) -> some View {
        overlay {
            shape.strokeBorder(Color.edge, lineWidth: 1)
            shape.inset(by: 1).strokeBorder(LinearGradient(colors: [.edgeLight, .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
        }
        .background {
            shape.fill(.black.opacity(0.2)).blur(radius: 1).offset(y: 1)
            shape.fill(.black.opacity(isPressed ? 0 : 0.2)).padding(.horizontal, 2).blur(radius: 4).offset(y: 4)
        }
    }

    /// A shallow recess.
    func sunken<S: InsettableShape>(_ shape: S) -> some View {
        background {
            shape.fill(Color.well.shadow(.inner(color: .black.opacity(0.16), radius: 1.5, y: 1)))
            shape.strokeBorder(Color.edge, lineWidth: 1)
        }
    }
}
