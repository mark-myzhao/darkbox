import SwiftUI
import UIKit

/// Colours and type from the web version's "light table and film box" design.
extension Color {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }

    static let ink = pair(0x0E0E0E, 0xF1EFE8)          // text, icons, control outlines
    static let paper = pair(0xFBFBFA, 0x1B1B19)        // the panel
    static let card = pair(0xFFFFFF, 0x262623)         // controls lying on it
    static let table = pair(0xECECE8, 0x111110)        // the light table
    static let rule = pair(0xD2D2CC, 0x3B3B37)
    static let mute = pair(0x5C5C56, 0xA3A199)
    static let warn = Color(hex: 0xD92B0F)
    static let filmBlack = Color(hex: 0x0E0E0E)            // stays black: film, camera, print on coloured boxes
    static let cream = Color(hex: 0xF4F1E6)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

enum Sleeve {
    static let yellow = Color(hex: 0xFFC800)
    /// Every film family has its own box colour.
    static func color(_ film: String) -> Color {
        if film.contains("gold") || film.contains("ultramax") { return yellow }
        if film.contains("portra") { return Color(hex: 0xC6ABFF) }
        if film.contains("ektar") || film.contains("kodachrome") { return Color(hex: 0xFF5A36) }
        if film.contains("verita") { return Color(hex: 0xFF9EC4) }
        if film.contains("vision3_50d") || film.contains("vision3_250d") { return Color(hex: 0x2ED3C6) }
        if film.contains("vision3") || film.contains("ektachrome") { return Color(hex: 0x7FB2FF) }
        return Color(hex: 0x5FD68B)
    }
}

extension Font {
    /// The display face only holds the fixed words it is used for. Never below 20 pt.
    static func display(_ size: CGFloat) -> Font { .custom("ZCOOLQingKeHuangYou-Regular", fixedSize: size) }
    static func latin(_ size: CGFloat, heavy: Bool = false) -> Font {
        .custom(heavy ? "BricolageGrotesque-Bold" : "BricolageGrotesque-Medium", fixedSize: size)
    }
    /// Narrow, like the type on a film box.
    static func box(_ size: CGFloat, extra: Bool = false) -> Font {
        .custom(extra ? "BricolageGrotesque-CondExtraBold" : "BricolageGrotesque-CondBold", fixedSize: size)
    }
}

extension EnvironmentValues {
    @Entry var sleeve = Sleeve.yellow
}
