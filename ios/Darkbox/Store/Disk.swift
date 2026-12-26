import Foundation

/// Everything the app keeps lives in Application Support/Darkbox on the phone. Nothing is uploaded.
struct Disk: Sendable {
    let root: URL

    init(root: URL? = nil) {
        self.root = root ?? URL.applicationSupportDirectory.appending(path: "Darkbox")
        for d in [frames, shots, stats] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }

    var frames: URL { root.appending(path: "frames") }
    var shots: URL { root.appending(path: "shots") }
    var stats: URL { root.appending(path: "stats") }
    var index: URL { root.appending(path: "library.json") }

    func frame(_ file: String) -> URL { frames.appending(path: file) }
    func shot(_ file: String) -> URL { shots.appending(path: file) }
    func stat(_ id: UUID) -> URL { stats.appending(path: "\(id.uuidString).rgba") }

    func remove(_ frame: Frame) {
        try? FileManager.default.removeItem(at: self.frame(frame.file))
        try? FileManager.default.removeItem(at: stat(frame.id))
    }

    enum LoadResult {
        case nothingSaved
        case loaded(Library)
        /// The file was damaged. It has been moved aside, so a new library can be saved.
        case damaged
    }

    /// Throws if the file cannot be read right now. It must not be overwritten then.
    func load() throws -> LoadResult {
        guard FileManager.default.fileExists(atPath: index.path) else { return .nothingSaved }
        let data = try Data(contentsOf: index)
        if let library = try? JSONDecoder().decode(Library.self, from: data) { return .loaded(library) }
        let aside = root.appending(path: "library-damaged-\(Int(Date.now.timeIntervalSince1970)).json")
        try FileManager.default.moveItem(at: index, to: aside)
        return .damaged
    }

    func save(_ library: Library) throws {
        try JSONEncoder().encode(library).write(to: index, options: .atomic)
    }
}
