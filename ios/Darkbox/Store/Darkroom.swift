import Metal
import Observation
import SwiftUI

enum PanelTab: CaseIterable { case look, border, export }

/// The colour an eyedropper is waiting for.
enum Pick { case base, gray }

/// A picture on its way in. Loading is left until its turn, so only one original is in memory at a time.
struct IncomingPicture {
    var name: String
    var load: () async -> Data?
}

/// The app's state: rolls, frames, what is on the light table, and everything that changes them.
/// Slow work is handed to `Lab`, `TextureCache` and `Renderer`.
@MainActor @Observable
final class Darkroom {
    private(set) var rolls: [Roll] = []
    private(set) var frames: [Frame] = []
    private(set) var workspace = Workspace.digital
    private var openRolls: [Workspace: UUID] = [:]
    private(set) var frameID: UUID?

    /// Saved together with the next change to a roll, or when the app is left.
    var settings = Settings()

    var tab = PanelTab.look
    var isComparing = false
    var showsWholeScan = false
    private(set) var pick: Pick?
    /// What is being worked on. While it is set, the current roll cannot be changed.
    private(set) var progress: String?
    private var developingRoll: UUID?
    /// A short problem to show under the picture.
    var problem: String?

    /// The current frame at full size. Nil while it loads.
    private(set) var image: MTLTexture?

    let playback = Playback()
    let previews: Previews
    let disk: Disk
    let renderer: Renderer?
    @ObservationIgnored private let textures: TextureCache?
    @ObservationIgnored private let borders = BorderCache()
    @ObservationIgnored private var playsWhenLoaded = false
    /// Counts solving runs per roll, so that a slow older run cannot overwrite a newer one.
    @ObservationIgnored private var solveRuns: [UUID: Int] = [:]
    /// While this is false, nothing is saved, so that a library we could not read is never overwritten.
    @ObservationIgnored private var isLoaded = false

    init(disk: Disk = Disk(), renderer: Renderer? = Renderer.shared) {
        self.disk = disk
        self.renderer = renderer
        textures = renderer.map { TextureCache(disk: disk, renderer: $0) }
        previews = Previews(disk: disk, renderer: renderer)
    }

    // MARK: Looking things up

    var roll: Roll? { openRolls[workspace].flatMap(roll(_:)) }
    var frame: Frame? { frameID.flatMap(frame(_:)) }
    var rollsHere: [Roll] { rolls.filter { $0.workspace == workspace } }
    /// The frames of the open roll.
    var strip: [Frame] { roll.map(frames(in:)) ?? [] }
    var isShooting: Bool { roll.map { !$0.isDeveloped } ?? false }
    /// The film of a camera roll cannot be changed after it was loaded.
    var isLocked: Bool { roll?.kind == .shot }
    var isBusy: Bool { progress != nil }
    var isDeveloping: Bool { developingRoll != nil }

    private func roll(_ id: UUID) -> Roll? { rolls.first { $0.id == id } }
    private func frame(_ id: UUID) -> Frame? { frames.first { $0.id == id } }
    func frames(in roll: Roll) -> [Frame] { frames.filter { $0.roll == roll.id } }

    func number(of frame: Frame) -> Int {
        (frames.filter { $0.roll == frame.roll }.firstIndex { $0.id == frame.id } ?? 0) + 1
    }

    /// The film name printed on the edge.
    func label(of frame: Frame) -> String {
        if let simulation = frame.simulation { return FilmCatalog.shared.film(simulation.film).label }
        return roll(frame.roll)?.isGold == true && !frame.ownColour ? "GOLD 200" : "C-41"
    }

    // MARK: Loading and saving

    /// Reads the saved library. If that fails for now, it can be called again.
    func start() {
        guard !isLoaded else { return }
        guard renderer != nil else {
            problem = "这台设备不能渲染画面"
            return
        }
        do {
            let result = try disk.load()
            isLoaded = true
            switch result {
            case .nothingSaved: break
            case .loaded(let library): restore(library)
            case .damaged: problem = "以前的卷读不出来，原来的文件已经另外留好"
            }
        } catch {
            problem = Self.notLoaded
        }
    }

    private static let notSaved = "没有存下来，手机空间可能不够"
    private static let notLoaded = "以前的卷还读不出来，请离开暗盒再回来试试"

    private func restore(_ library: Library) {
        rolls = library.rolls
        frames = library.frames
        settings = library.settings
        openRolls = [.digital: library.openDigitalRoll, .negative: library.openNegativeRoll].compactMapValues { $0 }
        workspace = library.workspace
        open(roll)
        // An import that was cut short leaves negatives without a solution.
        for id in Set(frames.filter { $0.simulation == nil && $0.solution == nil }.map(\.roll)) {
            Task { await solve(id) }
        }
    }

    /// Called when the app goes to the background.
    func leave() {
        playback.stop()
        if isLoaded { save() }
    }

    /// Returns false, and says so on screen, if the library could not be written.
    @discardableResult
    func save() -> Bool {
        guard isLoaded else {
            problem = Self.notLoaded
            return false
        }
        do {
            try disk.save(Library(rolls: rolls, frames: frames, settings: settings, workspace: workspace,
                                  openDigitalRoll: openRolls[.digital], openNegativeRoll: openRolls[.negative]))
            return true
        } catch {
            problem = Self.notSaved
            return false
        }
    }

    // MARK: Rolls

    func setWorkspace(_ new: Workspace) {
        guard new != workspace, !isBusy else { return }
        workspace = new
        open(roll ?? rollsHere.last)
    }

    func open(_ roll: Roll?) {
        guard !isBusy else { return }
        if let roll {
            workspace = roll.workspace
            openRolls[workspace] = roll.id
        }
        let here = strip
        select(here.first { $0.id == roll?.lastFrame } ?? here.first)
    }

    func newNegativeRoll(isGold: Bool) {
        open(addRoll(.negative, isGold: isGold))
        save()
    }

    /// Loads a camera roll. Film, paper and format stay as chosen here for good.
    func loadCamera(film: String, paper: String, format: FilmFormat) {
        guard isLoaded else {
            problem = Self.notLoaded
            return
        }
        settings.lastFilm = film
        settings.lastPaper = paper
        let new = Roll(kind: .shot, name: FilmCatalog.shared.film(film).label, film: film, paper: paper,
                       format: format, isDeveloped: false)
        rolls.append(new)
        open(new)
        save()
    }

    func deleteRoll(_ roll: Roll) {
        guard !isBusy else { return }
        let gone = frames(in: roll)
        frames.removeAll { $0.roll == roll.id }
        rolls.removeAll { $0.id == roll.id }
        if openRolls[roll.workspace] == roll.id { openRolls[roll.workspace] = nil }
        open(self.roll ?? rollsHere.last)
        guard save() else { return }        // keep the files as long as the saved library names them
        for frame in gone { discard(frame) }
        for shot in roll.shots { try? FileManager.default.removeItem(at: disk.shot(shot)) }
    }

    private func addRoll(_ kind: Roll.Kind, isGold: Bool = false) -> Roll {
        func name(_ n: Int) -> String { kind == .negative ? "第 \(n) 卷" : "导入 \(n)" }
        var number = 1
        while rolls.contains(where: { $0.name == name(number) }) { number += 1 }
        let new = Roll(kind: kind, name: name(number), isGold: isGold)
        rolls.append(new)
        return new
    }

    /// Where new pictures go: the open roll if it takes this kind, otherwise the latest that does, otherwise a new one.
    private func rollForPictures(_ kind: Roll.Kind) -> Roll {
        let open = roll.map { [$0] } ?? []
        return (open + rolls.reversed()).first { $0.kind == kind } ?? addRoll(kind)
    }

    // MARK: Shooting

    /// Puts an exposed picture on a roll, whether or not that roll is still the open one.
    func addShot(_ data: Data, to rollID: UUID) {
        guard let i = rolls.firstIndex(where: { $0.id == rollID }), !rolls[i].isDeveloped, !rolls[i].isFull else { return }
        problem = nil
        guard developingRoll != rollID else {
            problem = "正在冲扫，这一张没有加进去"
            return
        }
        guard ImageLoading.isPicture(data) else {
            problem = "这一张不是图片"
            return
        }
        let file = UUID().uuidString + ".jpg"
        do {
            try data.write(to: disk.shot(file), options: .atomic)
        } catch {
            problem = "这一张没有存下来，手机空间可能不够"
            return
        }
        rolls[i].shots.append(file)
        save()
    }

    /// Develops the open roll. If the pictures or the library cannot be written, the roll stays as it was and can be
    /// tried again. The exposed pictures are only thrown away once the developed ones are safely stored.
    func develop() async {
        guard let exposed = roll, !exposed.isDeveloped, !exposed.shots.isEmpty, !isBusy,
              let film = exposed.film, let paper = exposed.paper else { return }
        problem = nil
        developingRoll = exposed.id
        let result = await makeFrames(from: exposed, simulation: Simulation(film: film, paper: paper))
        developingRoll = nil
        progress = nil
        guard let result, let i = rolls.firstIndex(where: { $0.id == exposed.id }) else {
            problem = "没有冲出来，手机空间可能不够。卷还在，可以再试一次"
            return
        }
        guard !result.frames.isEmpty else {
            problem = "这一卷的照片都打不开"
            return
        }
        frames += result.frames
        rolls[i].shots = []
        rolls[i].isDeveloped = true
        guard save() else {
            frames.removeAll { $0.roll == exposed.id }
            rolls[i] = exposed
            for frame in result.frames { discard(frame) }
            return
        }
        for shot in exposed.shots where !result.damagedShots.contains(shot) {
            try? FileManager.default.removeItem(at: disk.shot(shot))
        }
        open(rolls[i])
        play()
        if !result.damagedShots.isEmpty { problem = "有 \(result.damagedShots.count) 张坏了，没有冲出来" }
    }

    /// Returns nil if a picture could not be written. A damaged shot is left out, so that it cannot hold up the others.
    private func makeFrames(from roll: Roll, simulation: Simulation) async -> (frames: [Frame], damagedShots: [String])? {
        var made: [Frame] = [], damaged: [String] = []
        let prefix = roll.name.replacingOccurrences(of: " ", with: ""), disk = disk
        for (i, shot) in roll.shots.enumerated() {
            progress = "冲扫 \(i + 1)/\(roll.shots.count)"
            let id = UUID()
            let frame = Frame(id: id, roll: roll.id, name: prefix + String(format: "_%02d", i + 1),
                              file: id.uuidString + ".jpg", simulation: simulation)
            do {
                try await Task.detached(priority: .userInitiated) {
                    try Lab.develop(shot: shot, format: roll.format, to: frame.file, disk: disk)
                }.value
                made.append(frame)
            } catch DarkboxError.unreadableImage {
                damaged.append(shot)
            } catch {
                for frame in made + [frame] { discard(frame) }
                return nil
            }
        }
        return (made, damaged)
    }

    // MARK: Importing

    /// On the negative side, pictures without an orange mask or a bright film edge are taken as digital photos.
    func importPictures(_ pictures: [IncomingPicture], intoNewRoll: Bool) async {
        guard !pictures.isEmpty, !isBusy else { return }
        guard isLoaded else {
            problem = Self.notLoaded
            return
        }
        playback.stop()
        problem = nil
        let detectNegative = workspace == .negative
        var targets: [Roll.Kind: UUID] = [:], first: Frame?, failures = 0, isDiskFull = false
        for (i, picture) in pictures.enumerated() {
            progress = "正在载入 \(i + 1)/\(pictures.count)"
            let id = UUID(), file = id.uuidString + ".img", disk = disk
            let analysis: NegativeMath.Analysis?        // nil for a digital photo
            do {
                guard let data = await picture.load() else { throw DarkboxError.unreadableImage }
                analysis = try await Task.detached(priority: .userInitiated) {
                    try Lab.takeIn(data, id: id, file: file, detectNegative: detectNegative, disk: disk)
                }.value
            } catch DarkboxError.unreadableImage {
                failures += 1
                continue
            } catch {
                isDiskFull = true
                break
            }
            let kind: Roll.Kind = analysis == nil ? .imported : .negative
            let roll = targets[kind] ?? (intoNewRoll ? addRoll(kind) : rollForPictures(kind)).id
            targets[kind] = roll
            var frame = Frame(id: id, roll: roll, name: picture.name, file: file)
            frame.analysis = analysis
            if analysis == nil { frame.simulation = Simulation(film: settings.lastFilm, paper: settings.lastPaper) }
            frames.append(frame)
            first = first ?? frame
            save()
        }
        if let id = targets[.negative] { await solve(id) }
        progress = nil
        if let first, let roll = roll(first.roll) {
            open(roll)
            select(first)
            tab = .look
            play()
        }
        if !save() || isDiskFull {
            problem = Self.notSaved
        } else if failures > 0 {
            problem = "有 \(failures) 张打不开"
        }
    }

    private func solve(_ rollID: UUID) async {
        guard let roll = roll(rollID), roll.kind == .negative else { return }
        let run = (solveRuns[rollID] ?? 0) + 1
        solveRuns[rollID] = run
        let list = frames(in: roll), disk = disk
        let solutions = await Task.detached(priority: .userInitiated) { Lab.solve(list, isGold: roll.isGold, disk: disk) }.value
        guard solveRuns[rollID] == run else { return }
        for i in frames.indices {
            guard let solution = solutions[frames[i].id], solution != frames[i].solution else { continue }
            frames[i].solution = solution
            previews.refreshThumbnail(of: frames[i])
        }
        refreshTiles()
        save()
    }

    // MARK: The frame on the table

    func select(_ new: Frame?) {
        playback.scrub(to: 1)
        pick = nil
        showsWholeScan = false
        problem = nil
        isComparing = false
        playsWhenLoaded = false
        if frameID != new?.id { previews.clearTiles() }
        frameID = new?.id
        image = new.flatMap { textures?.cached($0) }
        guard let new else { return }
        if let i = rolls.firstIndex(where: { $0.id == new.roll }) { rolls[i].lastFrame = new.id }
        if image == nil { Task { await loadImage(new) } } else { refreshTiles() }
    }

    private func loadImage(_ frame: Frame) async {
        do {
            let texture = try await textures?.load(frame)
            guard frameID == frame.id else { return }
            image = texture
            refreshTiles()
            if playsWhenLoaded {
                playsWhenLoaded = false
                play()
            }
        } catch is CancellationError {
            // Another picture was chosen meanwhile.
        } catch {
            if frameID == frame.id { problem = "这张图片打不开" }
        }
    }

    func step(_ offset: Int) {
        let here = strip
        guard let i = here.firstIndex(where: { $0.id == frameID }), here.indices.contains(i + offset) else { return }
        select(here[i + offset])
    }

    /// Changes the current frame. Call `finishEdit` once the change is complete, such as when a slider is let go.
    func edit(_ change: (inout Frame) -> Void) {
        guard let i = frames.firstIndex(where: { $0.id == frameID }) else { return }
        playback.scrub(to: 1)
        change(&frames[i])
    }

    func finishEdit() {
        guard let frame else { return }
        previews.refreshThumbnail(of: frame)
        refreshTiles()
        save()
    }

    /// For changes that alter how a negative's colour is worked out.
    func editColour(_ change: (inout Frame) -> Void) {
        edit(change)
        finishEdit()
        if let roll = frame?.roll { Task { await solve(roll) } }
    }

    func reset() {
        editColour {
            $0.adjustments = Adjustments()
            $0.pickedBase = nil
            $0.pickedGray = nil
            $0.flipped = false
            $0.rotation = 0
            $0.simulation?.exposure = Simulation.defaultExposure
        }
    }

    func rotate() {
        edit { $0.rotation = ($0.rotation + 3) % 4 }
        finishEdit()
    }

    func flip() {
        edit { $0.flipped.toggle() }
        finishEdit()
    }

    func setFilm(_ film: String) {
        settings.lastFilm = film
        edit { $0.simulation?.film = film }
        finishEdit()
    }

    func setPaper(_ paper: String) {
        settings.lastPaper = paper
        edit { $0.simulation?.paper = paper }
        finishEdit()
    }

    func removeFrame() {
        guard let gone = frame, let roll, !isBusy else { return }
        if roll.kind == .shot, strip.count == 1 { return deleteRoll(roll) }
        let i = strip.firstIndex { $0.id == gone.id } ?? 0
        frames.removeAll { $0.id == gone.id }
        let left = strip
        select(left.isEmpty ? nil : left[min(i, left.count - 1)])
        if save() { discard(gone) }
        Task { await solve(roll.id) }
    }

    /// Moves a picture that was taken for the wrong kind to the other side.
    func switchKind() async {
        guard var moved = frame, !isLocked, !isBusy else { return }
        progress = "正在重新载入"
        let oldRoll = moved.roll, disk = disk
        let source = moved
        moved = Frame(id: source.id, roll: source.roll, name: source.name, file: source.file)
        if source.simulation == nil {
            moved.simulation = Simulation(film: settings.lastFilm, paper: settings.lastPaper)
        } else {
            moved.analysis = await Task.detached { try? Lab.analyse(source.file, id: source.id, disk: disk) }.value
        }
        guard moved.simulation != nil || moved.analysis != nil else {
            progress = nil
            problem = "换不过来"
            return
        }
        moved.roll = rollForPictures(moved.simulation == nil ? .negative : .imported).id
        frames.removeAll { $0.id == source.id }
        frames.append(moved)
        textures?.forget(source.id)
        previews.forget(source.id)
        frameID = nil
        await solve(oldRoll)
        await solve(moved.roll)
        progress = nil
        open(roll(moved.roll))
        select(frame(moved.id))
        save()
    }

    private func discard(_ frame: Frame) {
        disk.remove(frame)
        previews.forget(frame.id)
        textures?.forget(frame.id)
    }

    // MARK: Eyedroppers

    /// Turns an eyedropper on, or off if it was already on.
    func togglePick(_ new: Pick) { setPick(pick == new ? nil : new) }

    func setPick(_ new: Pick?) {
        pick = new
        showsWholeScan = new == .base       // the film base is outside the picture
        playback.scrub(to: new == .base ? Timeline.negative : 1)
        problem = nil
    }

    /// `x` and `y` are 0...1 on the picture.
    func pickColour(x: Double, y: Double) {
        guard let picked = pick, let renderer, let job = tableJob() else { return }
        let colour = renderer.sample(job, x: x, y: y, brightest: picked == .base)
        if picked == .base, (colour.max() ?? 0) < 90 {
            problem = "这里是黑边，请点橙色的地方"
            return
        }
        setPick(nil)
        editColour { if picked == .base { $0.pickedBase = colour } else { $0.pickedGray = colour } }
    }

    // MARK: Drawing

    func play() {
        guard image != nil else {
            playsWhenLoaded = frame != nil
            return
        }
        playback.play(from: settings.video.fromNegative ? Timeline.negative : 0, duration: settings.video.duration)
    }

    func togglePlay() { playback.isPlaying ? playback.stop() : play() }

    /// What the table shows right now.
    func tableJob() -> RenderJob? {
        guard var job = finishedJob() else { return nil }
        let isNegative = job.frame.simulation == nil
        if showsWholeScan || pick != nil { job.border = nil }
        job.wholeScan = showsWholeScan
        job.time = isComparing && isNegative ? Timeline.negative : playback.time
        job.showOriginal = isComparing && !isNegative
        return job
    }

    /// The finished picture, as it is exported.
    func finishedJob() -> RenderJob? {
        guard let frame, let image, let renderer else { return nil }
        let film = borders.border(for: frame, image: image, settings: settings.border, filmName: label(of: frame),
                                  number: number(of: frame), renderer: renderer)
        return RenderJob(frame: frame, image: image, border: film, dissolve: settings.video.dissolve)
    }

    private func refreshTiles() {
        guard let frame, let image, !isLocked else { return }
        previews.refreshTiles(for: RenderJob(frame: frame, image: image))
    }
}
