import Foundation

struct FilmStock: Codable, Identifiable {
    var id, name, label, type: String
    var base: [Double]?
    /// Size of the grain in micrometres.
    var grain: Double
    /// How much light the film base scatters back into the red layer.
    var halo: Double
    var isNegative: Bool { type == "neg" }
    /// "Kodak Portra 400" on a small tile is "Portra 400".
    var short: String {
        name.split(separator: " ").dropFirst().joined(separator: " ").replacingOccurrences(of: "Vision3 ", with: "")
    }

    enum Use: CaseIterable { case everyday, portrait, landscape, cinema }

    /// What the film is mostly bought for.
    var use: Use {
        if id.contains("vision3") || id.contains("verita") { return .cinema }
        if id.contains("portra") || id.contains("pro_400h") { return .portrait }
        return !isNegative || id.contains("ektar") ? .landscape : .everyday
    }

    /// The formats the maker sold it in. Motion picture stock and some everyday films never came as 120.
    var formats: [FilmFormat] {
        use == .cinema || ["kodak_ultramax_400", "fujifilm_c200"].contains(id) ? [.f135] : [.f135, .f120]
    }
    func format(wanted: FilmFormat) -> FilmFormat { formats.contains(wanted) ? wanted : .f135 }

    /// Cinema film is printed on cinema stock, everything else on Portra Endura. Reversal film needs no paper.
    var defaultPaper: String { use == .cinema ? "kodak_2383" : "kodak_portra_endura" }

    /// Portra 800 can be developed longer. Each push is a film of its own in the data.
    static let pushes = ["kodak_portra_800", "kodak_portra_800_push1", "kodak_portra_800_push2"]
    var push: Int? { Self.pushes.firstIndex(of: id) }
    /// The film whose box this one comes in.
    var box: FilmStock { push == nil ? self : FilmCatalog.shared.film(Self.pushes[0]) }
}

struct PrintPaper: Codable, Identifiable {
    var id, name: String
    /// Print film for the cinema, not paper.
    var isFilm: Bool { id.hasPrefix("kodak_23") }
    var maker: String { id.hasPrefix("fujifilm") ? "Fujifilm" : "Kodak" }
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
    /// One box per film to choose from, sorted by use. Pushes are a setting on the box.
    var boxes: [FilmStock] {
        FilmStock.Use.allCases.flatMap { use in films.filter { $0.use == use && ($0.push ?? 0) == 0 } }
    }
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
    static let exposures = -2.0...1.5
    var film: String
    var paper: String
    var exposure = defaultExposure
    /// Nil in older libraries.
    private var scan: Bool?
    /// The picture is a scan of this very film, so apart from its exposure it is shown as it is.
    var isScan: Bool { scan ?? false }
    var neutralExposure: Double { isScan ? 0 : Self.defaultExposure }

    /// Real reversal film that was scanned.
    static func scan(of film: String) -> Simulation {
        var simulation = Simulation(film: film, exposure: 0)
        simulation.scan = true
        return simulation
    }

    init(film: String, paper: String? = nil, exposure: Double = defaultExposure) {
        self.film = film
        self.paper = paper ?? FilmCatalog.shared.film(film).defaultPaper
        self.exposure = exposure
    }
}

/// The film for a new roll, as chosen from its box.
struct FilmChoice {
    var film: String
    var format = FilmFormat.f135
}

struct Roll: Codable, Identifiable, Equatable {
    /// Scans of real film are `negative` or `reversal`, by the kind of film.
    enum Kind: String, Codable { case negative, reversal, imported, shot }
    var id = UUID()
    var kind: Kind
    var name: String
    /// Negative rolls from older versions could be set to Gold 200, which has a measured profile. All others are worked
    /// out from the whole roll.
    var isGold = false
    /// Fixed for good. Nil for negatives of an unknown film, and for photos that each have their own: those imported in
    /// older versions, recovered, or first taken for negatives.
    var film: String?
    var format: FilmFormat = .f135
    // Only for shot rolls.
    var paper: String?
    /// Exposed but undeveloped pictures, as file names. Empty once the roll is developed.
    var shots: [String] = []
    /// How much of the camera's picture belongs to each shot, by file name. Shots that are not listed use all of it.
    var shotScales: [String: Double]?
    var focalLength: Int?
    /// Exposure compensation, in stops: what the camera is set to, and what each shot was taken with, by file name.
    var compensation: Double?
    var shotCompensations: [String: Double]?
    var isDeveloped = true
    var lastFrame: UUID?
    /// A few own words on its label. Nil if there are none.
    var note: String?
    static let longestNote = 12

    /// What the finder shows, in millimetres on 135 film.
    var lens: Int { focalLength ?? Lens.standard }
    func exposure(of shot: String) -> Frame.Exposure { .init(format: format, scale: shotScales?[shot] ?? 1) }
    /// How a shot will look: the film and paper of the roll, and its own exposure.
    func simulation(of shot: String) -> Simulation? {
        guard let film, let paper else { return nil }
        let exposure = Simulation.defaultExposure + (shotCompensations?[shot] ?? 0)
        return Simulation(film: film, paper: paper, exposure: min(Simulation.exposures.upperBound, max(Simulation.exposures.lowerBound, exposure)))
    }
    var isFull: Bool { shots.count >= format.capacity }
    var isScanned: Bool { kind == .negative || kind == .reversal }
    /// Loaded, but nothing was ever shot on it.
    var isUnused: Bool { kind == .shot && !isDeveloped && shots.isEmpty }
}

/// The file name of an exposed picture says where it belongs, so that it finds its way back even without the library.
struct ShotName {
    var roll: UUID
    var format: FilmFormat
    var id = UUID()

    var file: String { "\(roll.uuidString)_\(format.rawValue)_\(id.uuidString).jpg" }
}

extension ShotName {
    /// Nil for files from versions that did not name them like this.
    init?(file: String) {
        let parts = file.split(separator: "_").map(String.init)
        guard parts.count == 3, let roll = UUID(uuidString: parts[0]), let format = FilmFormat(rawValue: parts[1]),
              let id = UUID(uuidString: String(parts[2].prefix(36))) else { return nil }
        self.init(roll: roll, format: format, id: id)
    }
}

struct Frame: Codable, Identifiable, Equatable {
    static let importedSuffix = ".img"

    /// How much of the camera's picture lies on the film.
    struct Exposure: Codable, Equatable {
        var format: FilmFormat
        var scale: Double
    }

    var id = UUID()
    var roll: UUID
    var name: String
    var file: String
    /// When it was taken. Nil in older libraries, and filled in when they are opened.
    var date: Date?
    /// Its number on the film, which it keeps when others are deleted. Nil in older libraries, and filled in as well.
    var number: Int?
    /// Marked as a favourite, with a circle of red wax pencil. Nil in older libraries.
    var circled: Bool?
    /// Whether the finished picture was ever saved to Photos. Nil if that is not known.
    var isSaved: Bool?
    /// Set while the picture still waits on its roll to be developed. Such frames are made from the roll and never saved.
    var exposure: Exposure?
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
    /// Engine time at which this picture is as far as it can get. Undeveloped film shows its negative.
    var finalTime: Double { exposure == nil ? 1 : Timeline.negative }
    var isCircled: Bool {
        get { circled ?? false }
        set { circled = newValue }
    }
    /// The same for two versions of a frame that look alike on film.
    var look: Frame {
        var look = self
        (look.circled, look.isSaved) = (nil, nil)
        return look
    }
    var isReversal: Bool { simulation.map { !FilmCatalog.shared.film($0.film).isNegative } ?? false }
}

/// Pictures of one roll, or a whole roll, that were deleted but can still be put back.
struct Deletion: Codable, Identifiable, Equatable {
    static let days = 30
    var id = UUID()
    var date = Date.now
    /// The roll as it was. An undeveloped one still holds its shots.
    var roll: Roll
    /// Where the roll was among the others.
    var position: Int
    var frames: [Frame]

    var count: Int { frames.count + roll.shots.count }
    var daysLeft: Int { max(0, Int((Double(Self.days) - Date.now.timeIntervalSince(date) / 86400).rounded(.up))) }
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
    /// Narrower borders cut into the print on the film edge, like the mask of a film holder.
    var filmWidth = 0.9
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
    /// How bright the viewing table is, up to 1, in the light and in the dark theme. Nil in older libraries.
    var lampLevel: Double?
    var darkLampLevel: Double?
}

/// Everything that is saved, in one file. Libraries of released versions must stay readable: give new fields an
/// optional type, and keep `testOldLibraryStillOpens` passing.
struct Library: Codable {
    static let currentVersion = 3
    /// Nil in the first versions, whose default film border was too narrow. Before 3, `slidePlaces` belonged to a table
    /// that showed every picture.
    var version: Int?
    var rolls: [Roll]
    var frames: [Frame]
    var settings: Settings
    var openRoll: UUID?
    /// Circled pictures that were moved on the viewing table.
    var slidePlaces: [SlidePlace]?
    /// What was deleted lately, the latest last.
    var bin: [Deletion]?

    /// Versions that kept photos and negatives on two sides had an open roll on each.
    var workspace: String?
    var openDigitalRoll: UUID?
    var openNegativeRoll: UUID?
    var lastOpenRoll: UUID? { openRoll ?? (workspace == "negative" ? openNegativeRoll : openDigitalRoll) }
}
