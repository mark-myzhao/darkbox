import Foundation

/// Everything the app keeps lives in Application Support/Darkbox on the phone. Nothing is uploaded.
struct Disk: Sendable {
    let root: URL

    init(root: URL? = nil) {
        self.root = root ?? URL.applicationSupportDirectory.appending(path: "Darkbox")
        for d in [frames, shots, stats, damaged] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }

    var frames: URL { root.appending(path: "frames") }
    var shots: URL { root.appending(path: "shots") }
    var stats: URL { root.appending(path: "stats") }
    /// Shots that could not be developed. They are kept in case they can still be repaired.
    var damaged: URL { root.appending(path: "damaged") }
    var index: URL { root.appending(path: "library.json") }

    func frame(_ file: String) -> URL { frames.appending(path: file) }
    func shot(_ file: String) -> URL { shots.appending(path: file) }
    func date(of file: URL) -> Date? { try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
    func stat(_ id: UUID) -> URL { stats.appending(path: "\(id.uuidString).rgba") }

    /// How much all of it takes, in bytes.
    func size() -> Int {
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        return (files?.allObjects as? [URL] ?? []).reduce(0) {
            $0 + ((try? $1.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
    }

    func remove(_ frame: Frame) {
        try? FileManager.default.removeItem(at: self.frame(frame.file))
        try? FileManager.default.removeItem(at: stat(frame.id))
    }

    /// Moves a shot that cannot be read out of the way.
    func setAside(shot: String) {
        try? FileManager.default.moveItem(at: self.shot(shot), to: damaged.appending(path: shot))
    }

    /// Names in a folder, oldest first.
    func files(in folder: URL) -> [String] {
        let keys: [URLResourceKey] = [.creationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: Set(keys)).creationDate) ?? .distantPast }
        return urls.sorted { date($0) < date($1) }.map(\.lastPathComponent)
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
