import SwiftUI
import UIKit

/// Colours and type from the web version's design. One soft light comes from the upper left: things are told
/// apart by tone and a fine edge, not by outlines.
extension Color {
    private static func pair(_ light: UInt32, _ dark: UInt32, opacity: (light: Double, dark: Double) = (1, 1)) -> Color {
        Color(UIColor {
            $0.userInterfaceStyle == .dark ? UIColor(hex: dark).withAlphaComponent(opacity.dark)
                : UIColor(hex: light).withAlphaComponent(opacity.light)
        })
    }
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }

    static let ink = pair(0x17150F, 0xF1EEE6)          // text, icons, control outlines
    static let paper = pair(0xFBFBFA, 0x1B1B19)        // the panel
    static let card = pair(0xFFFFFF, 0x262623)         // controls lying on it
    static let table = pair(0xECECE8, 0x111110)        // the light table
    static let sheet = pair(0xF1EEE5, 0x1B1A18)        // paper that slides up over the table
    static let sheetLight = pair(0xFBFAF5, 0x2A2926)
    static let edge = pair(0x1E1A0E, 0xFFFAEB, opacity: (0.17, 0.13))          // around keys and cards
    static let edgeLight = pair(0xFFFFFF, 0xFFFFFF, opacity: (0.7, 0.09))      // where their upper edge catches the light
    static let well = pair(0x0E0E0E, 0x000000, opacity: (0.07, 0.28))          // recesses that hold a key
    static let rule = pair(0xD2D2CC, 0x3B3B37)
    static let mute = pair(0x5C5C56, 0xA3A199)
    static let board = Color(hex: 0xF3EEE1)                // unprinted cardboard
    static let warn = Color(hex: 0xD92B0F)
    static let filmBlack = Color(hex: 0x0E0E0E)            // stays black: film, camera, print on coloured boxes
    static let keyBlack = Color(hex: 0x23211D)
    static let cream = Color(hex: 0xF4F1E6)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

extension LinearGradient {
    private static func vertical(_ top: Color, _ bottom: Color) -> LinearGradient {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }
    /// Keys: the dark one is for the main action. In the dark theme the two change places.
    static let mainKey = vertical(Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? 0xFFFFFF : 0x2A2823) }),
                                  Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? 0xF1EEE6 : 0x1C1A16) }))
    static let key = vertical(Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? 0x33312D : 0xFDFCF8) }),
                              Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? 0x292825 : 0xF1EEE4) }))
    /// The same in both themes: on the printed band and the camera.
    static let ivory = vertical(Color(hex: 0xFDFCF8), Color(hex: 0xF0EDE3))
    /// Glass with a lamp behind it, turned down a little in the dark theme.
    static let lamp = vertical(Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? 0xE3E1DA : 0xFCFCFA) }),
                               Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? 0xCFCCC3 : 0xEFEEEA) }))
}

enum Sleeve {
    static let yellow = Color(hex: 0xF2C134)
    static func color(of roll: Roll) -> Color { roll.kind == .negative ? yellow : roll.film.map { color($0) } ?? .cream }

    /// Every film family has its own box colour, as printed ink on cardboard.
    static func color(_ film: String) -> Color {
        if film.contains("gold") || film.contains("ultramax") { return yellow }
        if film.contains("portra") { return Color(hex: 0xC1A9ED) }
        if film.contains("ektar") || film.contains("kodachrome") { return Color(hex: 0xF46743) }
        if film.contains("verita") { return Color(hex: 0xF29EBA) }
        if film.contains("vision3_50d") || film.contains("vision3_250d") { return Color(hex: 0x52CBBC) }
        if film.contains("vision3") || film.contains("ektachrome") { return Color(hex: 0x85AFED) }
        return Color(hex: 0x6FCD89)
    }
}

extension Font {
    /// Only for the app's name: the font file holds no other characters.
    static func display(_ size: CGFloat) -> Font { .custom("ZCOOLQingKeHuangYou-Regular", fixedSize: size) }
    static func latin(_ size: CGFloat, heavy: Bool = false) -> Font {
        .custom(heavy ? "BricolageGrotesque-Bold" : "BricolageGrotesque-Medium", fixedSize: size)
    }
    enum BoxWeight: String { case regular = "Regular", bold = "Bold", extraBold = "ExtraBold" }
    /// Narrow, like the type on a film box.
    static func box(_ size: CGFloat, _ weight: BoxWeight = .bold) -> Font {
        .custom("BricolageGrotesque-Cond" + weight.rawValue, fixedSize: size)
    }
}

extension View {
    /// Type that follows the text size chosen in iOS. What is printed on cameras, boxes and film does not.
    func scaledFont(_ size: CGFloat, _ font: @escaping (CGFloat) -> Font) -> some View { modifier(ScaledFont(size: size, font: font)) }
}

private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let font: (CGFloat) -> Font

    init(size: CGFloat, font: @escaping (CGFloat) -> Font) {
        _size = ScaledMetric(wrappedValue: size)
        self.font = font
    }

    func body(content: Content) -> some View { content.font(font(size)) }
}

extension EnvironmentValues {
    @Entry var sleeve = Sleeve.yellow
    /// A phone as low as the iPhone SE, where the picture needs every point.
    @Entry var isShortScreen = false
}
