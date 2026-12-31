import Foundation
import Observation

enum Language: String {
    case chinese = "zh-Hans", english = "en"
    var locale: Locale { Locale(identifier: rawValue) }
}

/// The language of the interface. It can be changed while the app runs, which the system's own lookup cannot do.
@Observable
final class Localization {
    static let shared = Localization()

    /// Kept where iOS keeps it, so that the language in the app's page of the Settings app is the same one.
    var language: Language {
        didSet {
            UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
            bundle = Self.bundle(of: language)
        }
    }
    fileprivate private(set) var bundle: Bundle

    private init() {
        let first: Language = Bundle.main.preferredLocalizations.first.flatMap(Language.init) ?? .english
        language = first
        bundle = Self.bundle(of: first)
    }

    private static func bundle(of language: Language) -> Bundle {
        Bundle.main.path(forResource: language.rawValue, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }
}

/// The Chinese text in the language of the interface. The English is in `Localizable.xcstrings`.
/// A view that calls this is drawn again when the language changes.
func tr(_ text: String.LocalizationValue) -> String { String(localized: text, bundle: Localization.shared.bundle) }

extension Roll {
    // The app gives these names itself. They are stored in Chinese and only translated on the screen.
    static let photos = "导入"              // not translated
    static let scans = "底片"               // not translated
    static let recovered = "找回的照片"      // not translated

    /// The name as it is shown.
    var title: String {
        if name == Self.recovered { return tr("找回的照片") }
        let words = name.split(separator: " ")
        guard words.count == 2, let number = Int(words[1]) else { return name }
        switch words[0] {
        case Self.photos: return tr("导入 \(number)")
        case Self.scans: return tr("底片 \(number)")
        default: return name
        }
    }
}
