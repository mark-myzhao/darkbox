import Foundation

struct FilmStock: Codable, Identifiable {
    var id, name, label, type: String
    var base: [Double]?
    var isNegative: Bool { type == "neg" }
    /// "Kodak Portra 400" on a small tile is "Portra 400".
    var short: String {
        name.split(separator: " ").dropFirst().joined(separator: " ").replacingOccurrences(of: "Vision3 ", with: "")
    }
}

struct PrintPaper: Codable, Identifiable {
    var id, name: String
    var short: String {
        ["kodak_portra_endura": "Portra", "kodak_supra_endura": "Supra", "kodak_ultra_endura": "Ultra",
         "kodak_endura_premier": "Premier", "kodak_ektacolor_edge": "Edge",
         "fujifilm_crystal_archive_typeii": "Crystal", "kodak_2383": "2383", "kodak_2393": "2393"][id] ?? name
    }
}

/// The films and papers that ship with the app (spektrafilm data, CC BY-SA 4.0).
struct FilmCatalog: Codable {
    var n: Int
    var gain: Double
    var papers: [PrintPaper]
    var films: [FilmStock]

    static let shared: FilmCatalog = {
        guard let url = Bundle.main.url(forResource: "luts", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(FilmCatalog.self, from: data)
        else { fatalError("luts.json is missing from the app bundle") }
        return catalog
    }()

    func film(_ id: String) -> FilmStock { films.first { $0.id == id } ?? films[0] }
    func paper(_ id: String) -> PrintPaper { papers.first { $0.id == id } ?? papers[0] }
    var negatives: [FilmStock] { films.filter(\.isNegative) }
    var reversals: [FilmStock] { films.filter { !$0.isNegative } }
}

enum FilmFormat: String, Codable, CaseIterable, Hashable {
    case f135 = "135", f120 = "120"
    var capacity: Int { self == .f135 ? 36 : 12 }
}

struct Adjustments: Codable, Equatable {
    var exposure = 0.0, contrast = 0.0, warmth = 0.0, tint = 0.0, saturation = 0.0
}

struct Simulation: Codable, Equatable {
    static let defaultExposure = 0.5
    var film: String
    var paper: String
    var exposure = defaultExposure
}

struct Roll: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case negative, imported, shot }
    var id = UUID()
    var kind: Kind
    var name: String
    /// Negative rolls: Gold 200 has a measured profile, anything else is worked out from the whole roll.
    var isGold = false
    // Shot rolls: fixed when the film is loaded.
    var film: String?
    var paper: String?
    var format: FilmFormat = .f135
    /// Exposed but undeveloped pictures, as file names. Empty once the roll is developed.
    var shots: [String] = []
    var isDeveloped = true
    var lastFrame: UUID?

    var workspace: Workspace { kind == .negative ? .negative : .digital }
    var isFull: Bool { shots.count >= format.capacity }
}

/// Shooting and film simulation come first; converting negatives is the second side.
enum Workspace: String, Codable, CaseIterable { case digital, negative }

struct Frame: Codable, Identifiable, Equatable {
    var id = UUID()
    var roll: UUID
    var name: String
    var file: String
    var rotation = 0
    var flipped = false
    var simulation: Simulation?         // nil for a negative
    var adjustments = Adjustments()
    var ownColour = false               // work out colour from this frame alone, not from the roll
    var pickedBase: [Double]?
    var pickedGray: [Double]?
    var analysis: NegativeMath.Analysis?
    var solution: NegativeMath.Solution?       // nil until the roll was solved

    var crop: [Double] { simulation == nil ? analysis?.crop ?? [0, 0, 1, 1] : [0, 0, 1, 1] }
    var isReversal: Bool { simulation.map { !FilmCatalog.shared.film($0.film).isNegative } ?? false }
}

struct BorderSettings: Codable, Equatable {
    enum Style: String, Codable, CaseIterable { case none, thin, film }
    enum Format: String, Codable, CaseIterable { case auto, f135, f120 }
    enum Face: String, Codable, CaseIterable { case pixel, wide }
    var style = Style.film
    var format = Format.auto
    var face = Face.pixel
    var label = ""
    var thinWidth = 0.35
    var filmWidth = 0.8
    var width: Double {
        get { style == .thin ? thinWidth : filmWidth }
        set { if style == .thin { thinWidth = newValue } else { filmWidth = newValue } }
    }
}

struct VideoSettings: Codable, Equatable {
    var duration = 3.0
    var longEdge = 2160
    var dissolve = false
    var fromNegative = false
}

/// Choices that apply to the whole app.
struct Settings: Codable, Equatable {
    var border = BorderSettings()
    var video = VideoSettings()
    var jpegLongEdge = 4096
    /// What a new camera roll or photo starts with.
    var lastFilm = "kodak_portra_400"
    var lastPaper = "kodak_portra_endura"
}

/// Everything that is saved, in one file. Libraries of released versions must stay readable: give new fields an
/// optional type, and keep `testOldLibraryStillOpens` passing.
struct Library: Codable {
    var rolls: [Roll]
    var frames: [Frame]
    var settings: Settings
    var workspace: Workspace
    var openDigitalRoll: UUID?
    var openNegativeRoll: UUID?
}
