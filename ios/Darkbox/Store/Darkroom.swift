import Metal
import Observation
import SwiftUI

enum PanelTab: CaseIterable { case look, border, export }

/// What lies on the viewing table: every roll, only the circled pictures, or what was deleted.
enum TableMode { case rolls, circled, bin }

/// A short message over the screen, and the deletion that can be taken back.
struct Notice: Equatable {
    var id = UUID()
    var text: String
    var deletion: Deletion.ID?
}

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
    private var openRoll: UUID?
    private(set) var frameID: UUID?

    /// Saved together with the next change to a roll, or when the app is left.
    var settings = Settings()

    var tab = PanelTab.look
    var isComparing = false
    var showsWholeScan = false
    /// Whether the finished picture fills the screen.
    var isEnlarged = false
    /// Whether the pictures are laid out on the viewing table. The open roll stays as it is meanwhile.
    private(set) var isViewing = false
    private(set) var tableMode = TableMode.rolls
    /// The one roll whose pictures are all laid out there.
    private(set) var spreadRoll: UUID?
    /// The pictures of that roll that were chosen. Nil while tapping a picture opens it.
    private(set) var chosen: Set<UUID>?
    /// Circled pictures that were moved there, the topmost last.
    private(set) var slidePlaces: [SlidePlace] = []
    private(set) var pick: Pick?
    /// What is being worked on. While it is set, the current roll cannot be changed.
    private(set) var progress: String?
    private var developingRoll: UUID?
    /// A short problem to show under the picture.
    var problem: String?
    var notice: Notice?
    /// What was deleted lately, the latest last.
    private(set) var bin: [Deletion] = []

    /// The current frame at full size. Nil while it loads.
    private(set) var image: MTLTexture?

    let playback = Playback()
    let previews: Previews
    @ObservationIgnored private let slides: Slides
    let disk: Disk
    let renderer: Renderer?
    @ObservationIgnored private let textures: TextureCache?
    @ObservationIgnored private let borders = BorderCache()
    @ObservationIgnored private var playsWhenLoaded = false
    /// The size of every picture that lay on the viewing table, by file name.
    @ObservationIgnored private var pixelSizes: [String: (width: Int, height: Int)] = [:]
    /// Counts solving runs per roll, so that a slow older run cannot overwrite a newer one.
    @ObservationIgnored private var solveRuns: [UUID: Int] = [:]
    /// While this is false, nothing is saved, so that a library we could not read is never overwritten.
    @ObservationIgnored private var isLoaded = false

    init(disk: Disk = Disk(), renderer: Renderer? = Renderer.shared) {
        self.disk = disk
        self.renderer = renderer
        textures = renderer.map { TextureCache(disk: disk, renderer: $0) }
        previews = Previews(disk: disk, renderer: renderer)
        slides = Slides(disk: disk, renderer: renderer)
    }

    // MARK: What only the animations need

    /// The roll that was just put into the camera, until that was shown.
    var loadedRoll: UUID?
    /// The negatives that are finished while their roll is being developed.
    private(set) var finishedNegatives: [Frame] = []
    /// Which way the film moved to the picture that is shown: 1 to a later one, -1 to an earlier one, 0 if it is another film.
    private(set) var filmDirection = 0

    // MARK: Looking things up

    var roll: Roll? { openRoll.flatMap(roll(_:)) }
    var frame: Frame? { frameID.flatMap(frame(_:)) }
    /// The frames of the open roll.
    var strip: [Frame] { roll.map(frames(in:)) ?? [] }
    var isShooting: Bool { roll.map { !$0.isDeveloped } ?? false }
    /// Whether the open roll holds real negatives, which are inverted instead of put on film.
    var hasNegatives: Bool { roll?.kind == .negative }
    /// Whether the open roll was shot in the app, which then holds the only copy of its pictures.
    var isCameraRoll: Bool { roll?.kind == .shot }
    /// Whether the pictures have the film of their roll, which cannot be changed.
    var isLocked: Bool { roll?.film != nil && !hasNegatives }
    var isBusy: Bool { progress != nil }
    var isDeveloping: Bool { developingRoll != nil }

    private func roll(_ id: UUID) -> Roll? { rolls.first { $0.id == id } }
    private func frame(_ id: UUID) -> Frame? {
        if let developed = frames.first(where: { $0.id == id }) { return developed }
        for roll in rolls {
            if let file = roll.shots.first(where: { ShotName(file: $0)?.id == id }) { return exposedFrame(file, on: roll) }
        }
        return nil
    }
    func frames(in roll: Roll) -> [Frame] { frames.filter { $0.roll == roll.id } }

    private func exposedFrames(on roll: Roll) -> [Frame] { roll.shots.compactMap { exposedFrame($0, on: roll) } }

    /// An undeveloped picture. Nil for one from the first versions, whose names hold no id.
    private func exposedFrame(_ shot: String, on roll: Roll) -> Frame? {
        guard let id = ShotName(file: shot)?.id, let simulation = roll.simulation(of: shot) else { return nil }
        return Frame(id: id, roll: roll.id, name: roll.name, file: shot, date: disk.date(of: disk.shot(shot)),
                     number: (roll.shots.firstIndex(of: shot) ?? 0) + 1, exposure: roll.exposure(of: shot), simulation: simulation)
    }

    func number(of frame: Frame) -> Int { frame.number ?? 1 }

    /// Gives every frame that has none the next number of its roll.
    private func numberFrames() {
        var last: [UUID: Int] = [:]
        for frame in frames + bin.flatMap(\.frames) { last[frame.roll] = max(last[frame.roll] ?? 0, frame.number ?? 0) }
        for i in frames.indices where frames[i].number == nil {
            last[frames[i].roll, default: 0] += 1
            frames[i].number = last[frames[i].roll]
        }
    }

    /// The film name printed on the edge.
    func label(of frame: Frame) -> String {
        if let simulation = frame.simulation { return FilmCatalog.shared.film(simulation.film).label }
        let roll = self.roll(frame.roll) ?? bin.last { $0.roll.id == frame.roll }?.roll
        if let film = roll?.film { return FilmCatalog.shared.film(film).label }
        return roll?.isGold == true && !frame.ownColour ? "GOLD 200" : "C-41"
    }

    // MARK: Loading and saving

    /// Reads the saved library. If that fails for now, it can be called again.
    func start() {
        guard !isLoaded else { return }
        guard renderer != nil else {
            problem = tr("这台设备不能渲染画面")
            return
        }
        do {
            let result = try disk.load()
            isLoaded = true
            var hasLibrary = false
            if case .loaded(let library) = result {
                restore(library)
                hasLibrary = true
            }
            let foundShots = recoverShots()
            let foundFrames = recoverFrames(hasLibrary: hasLibrary)
            // Saved only once: a library with half of the pictures would make the others look like leftovers.
            if foundShots || foundFrames { save() }
            rolls.removeAll { $0.isUnused && $0.id != roll?.id }
            emptyOldBin()
            if case .damaged = result { problem = tr("以前的卷读不出来，照片都在「\(tr("找回的照片"))」里") }
        } catch {
            problem = Self.notLoaded
        }
    }

    private static var notSaved: String { tr("没有存下来，手机空间可能不够") }
    private static var notLoaded: String { tr("以前的卷还读不出来，请离开暗盒再回来试试") }

    private func restore(_ library: Library) {
        rolls = library.rolls
        frames = library.frames
        settings = library.settings
        bin = library.bin ?? []
        if library.version ?? 0 >= 3 { slidePlaces = library.slidePlaces ?? [] }
        for i in frames.indices where frames[i].date == nil { frames[i].date = disk.date(of: disk.frame(frames[i].file)) }
        numberFrames()
        if library.version == nil, settings.border.filmWidth == 0.8 {       // the old default
            settings.border.filmWidth = BorderSettings().filmWidth
        }
        openRoll = library.lastOpenRoll
        open(roll ?? latestRoll)
        // An import that was cut short leaves negatives without a solution.
        for id in Set(frames.filter { $0.simulation == nil && $0.solution == nil }.map(\.roll)) {
            Task { await solve(id) }
        }
    }

    /// Finds exposed pictures that the library does not know, because the app was stopped before it could be saved or
    /// because the library was damaged. They go back to their own roll, or to a new one if that is gone.
    /// Returns whether there were any.
    private func recoverShots() -> Bool {
        let listed = Set((rolls + bin.map(\.roll)).flatMap(\.shots))
        var found = false
        let lost = UUID()       // the roll for pictures from versions that did not put the roll into the name
        for file in disk.files(in: disk.shots) where !listed.contains(file) {
            let origin = ShotName(file: file)
            let rollID = origin?.roll ?? lost
            if let roll = roll(rollID) ?? binnedRoll(rollID) {
                if roll.isDeveloped {
                    try? FileManager.default.removeItem(at: disk.shot(file))    // the developed picture is safely stored
                    continue
                }
                change(rollID) { $0.shots.append(file) }
            } else {
                rolls.append(Roll(id: rollID, kind: .shot, name: Roll.recovered, film: settings.lastFilm,
                                  format: origin?.format ?? .f135, paper: Simulation(film: settings.lastFilm).paper,
                                  shots: [file], isDeveloped: false))
            }
            found = true
        }
        return found
    }

    /// Finds developed and imported pictures that the library does not know. Returns whether there were any.
    private func recoverFrames(hasLibrary: Bool) -> Bool {
        let listed = Set((frames + bin.flatMap(\.frames)).map(\.file))
        var lost = disk.files(in: disk.frames).filter { !listed.contains($0) }
        if hasLibrary {
            // Developing was cut short. The exposed pictures are still on their roll.
            for file in lost where !file.hasSuffix(Frame.importedSuffix) { try? FileManager.default.removeItem(at: disk.frame(file)) }
            lost.removeAll { !$0.hasSuffix(Frame.importedSuffix) }
        }
        guard !lost.isEmpty else { return false }
        let new = Roll(kind: .imported, name: Roll.recovered)
        rolls.append(new)
        for (i, file) in lost.enumerated() {
            frames.append(Frame(roll: new.id, name: "Darkbox_\(i + 1)", file: file, date: disk.date(of: disk.frame(file)),
                                simulation: Simulation(film: settings.lastFilm)))
        }
        if roll == nil { open(new) }
        return true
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
        numberFrames()
        do {
            try disk.save(Library(version: Library.currentVersion, rolls: rolls, frames: frames, settings: settings, openRoll: openRoll,
                                  slidePlaces: slidePlaces, bin: bin))
            return true
        } catch {
            problem = Self.notSaved
            return false
        }
    }

    // MARK: Rolls

    /// The latest roll with finished pictures.
    private var latestRoll: Roll? { rolls.last { $0.isDeveloped && !frames(in: $0).isEmpty } }
    /// The latest roll that is still in the camera.
    var unfinishedRoll: Roll? { rolls.last { !$0.isDeveloped && !$0.isUnused } }

    /// Puts the camera aside with the film in it. Without a finished roll to show, no roll is open then.
    func leaveCamera() {
        guard isShooting, !isBusy else { return }
        openRoll = nil
        rolls.removeAll(where: \.isUnused)
        open(latestRoll)
        save()
    }

    /// Shows `picture`, or without one what was shown of the roll the last time.
    func open(_ roll: Roll?, showing picture: Frame? = nil) {
        guard !isBusy else { return }
        if let roll { openRoll = roll.id }
        let here = strip
        select(picture ?? here.first { $0.id == roll?.lastFrame } ?? here.first)
    }

    /// Loads a camera roll. Film and format stay as chosen here for good.
    func loadCamera(film: String, format: FilmFormat) {
        guard isLoaded else {
            problem = Self.notLoaded
            return
        }
        settings.lastFilm = film
        let new = Roll(kind: .shot, name: FilmCatalog.shared.film(film).label, film: film, format: format,
                       paper: Simulation(film: film).paper, isDeveloped: false)
        rolls.append(new)
        loadedRoll = new.id
        open(new)
        save()
    }

    /// A roll is named after its film if that is known.
    private func addRoll(_ kind: Roll.Kind, choice: FilmChoice? = nil) -> Roll {
        var new = Roll(kind: kind, name: "")
        if let choice {
            new.film = choice.film
            new.format = choice.format
            new.name = FilmCatalog.shared.film(choice.film).label
        } else {
            func name(_ n: Int) -> String { "\(kind == .negative ? Roll.scans : Roll.photos) \(n)" }
            var number = 1
            while rolls.contains(where: { $0.name == name(number) }) { number += 1 }
            new.name = name(number)
        }
        rolls.append(new)
        return new
    }

    /// Where pictures of an unknown film go: the open roll if it takes this kind, otherwise the latest that does,
    /// otherwise a new one.
    private func rollForPictures(_ kind: Roll.Kind) -> Roll {
        if let roll, roll.kind == kind { return roll }
        return rolls.last { $0.kind == kind && $0.film == nil } ?? addRoll(kind)
    }

    // MARK: Shooting

    /// Puts an exposed picture on a roll, whether or not that roll is still the open one.
    /// `scale` is how much of the picture the finder showed, and `compensation` what the exposure wheel was set to.
    func addShot(_ data: Data, to rollID: UUID, scale: Double? = nil, compensation: Double? = nil) {
        // The roll may have been deleted while the picture was on its way. It can still be put back.
        guard let roll = roll(rollID) ?? binnedRoll(rollID), !roll.isDeveloped, !roll.isFull else { return }
        problem = nil
        guard developingRoll != rollID else {
            problem = tr("正在冲扫，这一张没有加进去")
            return
        }
        let file = ShotName(roll: rollID, format: roll.format).file
        do {
            try data.write(to: disk.shot(file), options: .atomic)
        } catch {
            problem = tr("这一张没有存下来，手机空间可能不够")
            return
        }
        change(rollID) {
            $0.shots.append(file)
            if let scale { $0.shotScales = ($0.shotScales ?? [:]).merging([file: scale]) { $1 } }
            if let compensation { $0.shotCompensations = ($0.shotCompensations ?? [:]).merging([file: compensation]) { $1 } }
        }
        save()
    }

    private func binnedRoll(_ id: UUID) -> Roll? { bin.last { $0.roll.id == id }?.roll }

    /// Changes a roll, or the one in the bin if it was deleted.
    private func change(_ id: UUID, _ change: (inout Roll) -> Void) {
        if let i = rolls.firstIndex(where: { $0.id == id }) {
            change(&rolls[i])
        } else if let i = bin.lastIndex(where: { $0.roll.id == id }) {
            change(&bin[i].roll)
        }
    }

    func setLens(_ focalLength: Int) {
        setCamera { $0.focalLength = focalLength }
        save()
    }

    /// Saved with the next shot, or when the app is left: the wheel passes many steps in one turn.
    func setCompensation(_ stops: Double) { setCamera { $0.compensation = stops } }

    private func setCamera(_ change: (inout Roll) -> Void) {
        guard let i = rolls.firstIndex(where: { $0.id == openRoll }) else { return }
        change(&rolls[i])
    }

    /// Develops the open roll. If the pictures or the library cannot be written, the roll stays as it was and can be
    /// tried again. The exposed pictures are only thrown away once the developed ones are safely stored.
    /// It ends no sooner than `scene`, which shows something to look at.
    func develop(waitingFor scene: () async -> Void = {}) async {
        guard let exposed = roll, !exposed.isDeveloped, !exposed.shots.isEmpty, !isBusy else { return }
        problem = nil
        developingRoll = exposed.id
        previews.pause()
        textures?.empty()
        let background = BackgroundTime()
        defer { background.end() }
        let result = await makeFrames(from: exposed)
        await scene()
        developingRoll = nil
        finishedNegatives = []
        progress = nil
        guard let result, let i = rolls.firstIndex(where: { $0.id == exposed.id }) else {
            problem = tr("没有冲出来，手机空间可能不够。卷还在，可以再试一次")
            return
        }
        guard !result.frames.isEmpty else {
            problem = tr("这一卷的照片都打不开")
            return
        }
        frames += result.frames
        spreadRoll = exposed.id
        rolls[i].shots = []
        rolls[i].isDeveloped = true
        guard save() else {
            frames.removeAll { $0.roll == exposed.id }
            rolls[i] = exposed
            for frame in result.frames { discard(frame) }
            return
        }
        for shot in exposed.shots {
            if result.damagedShots.contains(shot) {
                disk.setAside(shot: shot)
            } else {
                try? FileManager.default.removeItem(at: disk.shot(shot))
            }
        }
        open(rolls[i])
        play()
        if !result.damagedShots.isEmpty { problem = tr("有 \(result.damagedShots.count) 张坏了，没有冲出来") }
    }

    /// Returns nil if a picture could not be written. A damaged shot is left out, so that it cannot hold up the others.
    private func makeFrames(from roll: Roll) async -> (frames: [Frame], damagedShots: [String])? {
        var made: [Frame] = [], damaged: [String] = []
        let prefix = roll.name.replacingOccurrences(of: " ", with: ""), disk = disk
        for (i, shot) in roll.shots.enumerated() {
            progress = tr("冲扫 \(i + 1)/\(roll.shots.count)")
            let id = ShotName(file: shot)?.id ?? UUID()     // so that it keeps its place on the viewing table
            let frame = Frame(id: id, roll: roll.id, name: prefix + String(format: "_%02d", i + 1),
                              file: UUID().uuidString + ".jpg", date: disk.date(of: disk.shot(shot)), number: i + 1, isSaved: false,
                              simulation: roll.simulation(of: shot))
            do {
                try await Task.detached(priority: .userInitiated) {
                    try Lab.develop(shot: shot, exposure: roll.exposure(of: shot), to: frame.file, disk: disk)
                }.value
                made.append(frame)
                if let negative = exposedFrame(shot, on: roll) { finishedNegatives.append(negative) }
            } catch DarkboxError.unreadableImage {
                damaged.append(shot)
            } catch {
                for frame in made + [frame] { discard(frame) }
                finishedNegatives = []
                return nil
            }
        }
        return (made, damaged)
    }

    // MARK: Importing

    /// With a choice of film, the pictures go on a new roll of it, otherwise to the ones that are there.
    func importPictures(_ pictures: [IncomingPicture], as kind: Roll.Kind, onNewRollOf choice: FilmChoice?) async {
        guard !pictures.isEmpty, !isBusy else { return }
        guard isLoaded else {
            problem = Self.notLoaded
            return
        }
        if kind == .imported, let choice { settings.lastFilm = choice.film }
        playback.stop()
        problem = nil
        let background = BackgroundTime()
        defer { background.end() }
        var target: Roll?, first: Frame?, failures = 0, isDiskFull = false
        for (i, picture) in pictures.enumerated() {
            progress = tr("正在载入 \(i + 1)/\(pictures.count)")
            let id = UUID(), file = id.uuidString + Frame.importedSuffix, disk = disk
            let analysis: NegativeMath.Analysis?        // nil for a digital photo
            let date: Date?
            do {
                guard let data = await picture.load() else { throw DarkboxError.unreadableImage }
                (analysis, date) = try await Task.detached(priority: .userInitiated) {
                    (try Lab.takeIn(data, id: id, file: file, isNegative: kind == .negative, disk: disk),
                     ImageLoading.dateTaken(at: disk.frame(file)))
                }.value
            } catch DarkboxError.unreadableImage {
                failures += 1
                continue
            } catch {
                isDiskFull = true
                break
            }
            // Made only now, so that no empty roll stays behind.
            let roll = target ?? (choice == nil ? rollForPictures(kind) : addRoll(kind, choice: choice))
            target = roll
            var frame = Frame(id: id, roll: roll.id, name: picture.name, file: file, date: date ?? .now)
            frame.analysis = analysis
            if analysis == nil {
                let film = roll.film ?? settings.lastFilm
                frame.simulation = kind == .reversal ? .scan(of: film) : Simulation(film: film)
            }
            frames.append(frame)
            first = first ?? frame
            save()
        }
        if let target { await solve(target.id) }
        progress = nil
        if let first, let target {
            open(target, showing: first)
            tab = .look
            play()
        }
        if !save() || isDiskFull {
            problem = Self.notSaved
        } else if failures > 0 {
            problem = tr("有 \(failures) 张打不开")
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

    // MARK: The viewing table

    /// A roll and its pictures, in the order of the film.
    struct ViewedRoll {
        var roll: Roll
        var frames: [Frame]
    }

    /// Every roll with pictures, the latest first. A full one lies there as negatives until it is developed.
    /// One that is still being shot stays in the camera, so its pictures are not shown at all.
    var viewedRolls: [ViewedRoll] {
        rolls.reversed().filter { $0.isDeveloped || $0.isFull }
            .map { ViewedRoll(roll: $0, frames: $0.isDeveloped ? frames(in: $0) : exposedFrames(on: $0)) }
            .filter { !$0.frames.isEmpty }
    }

    /// The circled pictures of every roll.
    var circledRolls: [ViewedRoll] {
        viewedRolls.map { ViewedRoll(roll: $0.roll, frames: $0.frames.filter(\.isCircled)) }.filter { !$0.frames.isEmpty }
    }

    /// What was deleted, by roll.
    var deletedRolls: [ViewedRoll] {
        var ids: [UUID] = []
        for deletion in bin.reversed() where !ids.contains(deletion.roll.id) { ids.append(deletion.roll.id) }
        return ids.compactMap { id in
            let deletions = bin.filter { $0.roll.id == id }
            guard let roll = deletions.last?.roll else { return nil }
            let frames = deletions.flatMap(\.frames).sorted { number(of: $0) < number(of: $1) }
            return ViewedRoll(roll: roll, frames: frames + exposedFrames(on: roll))
        }
    }

    func startViewing() {
        guard !isBusy else { return }
        playback.stop()
        emptyOldBin()
        tableMode = .rolls
        isViewing = true
    }

    /// Lays something else on the table.
    func showOnTable(_ mode: TableMode) {
        chosen = nil
        tableMode = mode
    }

    /// From what was deleted back to the rolls, from there back to the open roll.
    func stepBack() {
        if tableMode == .bin { showOnTable(.rolls) } else { stopViewing() }
    }

    /// Lays out the pictures of one roll, or of none.
    func spread(_ roll: UUID?) {
        chosen = nil
        spreadRoll = roll
    }

    func startChoosing() { chosen = [] }
    func stopChoosing() { chosen = nil }
    func choose(_ frame: Frame) { chosen?.formSymmetricDifference([frame.id]) }
    var chosenFrames: [Frame] { frames.filter { chosen?.contains($0.id) ?? false } }

    /// Circles the pictures, or takes the circles away if all of them have one.
    func circle(_ marked: [Frame]) {
        let ids = Set(marked.map(\.id)), isCircled = !marked.allSatisfy(\.isCircled)
        for i in frames.indices where ids.contains(frames[i].id) { frames[i].isCircled = isCircled }
        save()
    }

    /// Writes on the label of a roll.
    func setNote(_ note: String, on rollID: UUID) {
        guard let i = rolls.firstIndex(where: { $0.id == rollID }) else { return }
        let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
        rolls[i].note = words.isEmpty ? nil : String(words.prefix(Roll.longestNote))
        save()
    }

    func markSaved(_ id: UUID) {
        guard let i = frames.firstIndex(where: { $0.id == id }) else { return }
        frames[i].isSaved = true
        save()
    }

    /// The shape of a picture with its film edges on the viewing table, width by height. Known without drawing it.
    func filmAspect(of frame: Frame) -> Double {
        let size = pixelSizes[frame.file] ?? Lab.size(of: frame, disk: disk)
        pixelSizes[frame.file] = size
        return Lab.slideGeometry(of: frame, width: size.width, height: size.height).screenAspect
    }

    /// Goes back to the open roll.
    func stopViewing() {
        isViewing = false
        chosen = nil
        open(roll ?? latestRoll)
    }

    /// Shows a picture from the viewing table on the whole screen, without opening its roll.
    func view(_ frame: Frame) {
        select(frame)
        isEnlarged = true
    }

    /// The picture as a piece of film for the viewing table.
    func slide(of frame: Frame, longEdge: Int = Slides.longEdge) async -> CGImage? {
        await slides.picture(of: frame, label: label(of: frame), number: number(of: frame), longEdge: longEdge)
    }

    var lampLevel: Double {
        get { settings.lampLevel ?? 1 }
        set { settings.lampLevel = newValue }
    }

    /// A bright table dazzles in the dark.
    var darkLampLevel: Double {
        get { settings.darkLampLevel ?? 0.5 }
        set { settings.darkLampLevel = newValue }
    }

    /// Lays a picture somewhere else on the viewing table, on top of the others.
    func lay(_ place: SlidePlace) {
        slidePlaces.removeAll { $0.frame == place.frame || self.frame($0.frame) == nil }
        slidePlaces.append(place)
        save()
    }

    var hasMovedSlides: Bool { slidePlaces.contains { frame($0.frame) != nil } }

    /// Puts all moved pictures back in line.
    func tidyTable() {
        slidePlaces = []
        save()
    }

    /// Leaves the viewing table for the roll of the picture that is shown.
    func workOnViewedFrame() {
        guard let frame, let roll = roll(frame.roll) else { return }
        isEnlarged = false
        isViewing = false
        chosen = nil
        open(roll)
    }

    // MARK: The frame on the table

    func select(_ new: Frame?) {
        scrub(to: 1)
        pick = nil
        showsWholeScan = false
        problem = nil
        playsWhenLoaded = false
        if frameID != new?.id {
            previews.clearTiles()
            let here = strip
            if let old = here.firstIndex(where: { $0.id == frameID }), let next = here.firstIndex(where: { $0.id == new?.id }) {
                filmDirection = (next - old).signum()
            } else {
                filmDirection = 0
            }
        }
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
            if frameID == frame.id { problem = tr("这张图片打不开") }
        }
    }

    /// What a swipe goes through: one roll, or the circled pictures if they lie on the viewing table.
    private var browsed: [Frame] {
        guard isViewing else { return strip }
        if tableMode == .circled {       // with the one that is shown, if its circle was just taken away
            return viewedRolls.flatMap(\.frames).filter { $0.isCircled || $0.id == frameID }
        }
        return viewedRolls.first { $0.roll.id == frame?.roll }?.frames ?? []
    }

    /// Returns false at the end.
    @discardableResult
    func step(_ offset: Int) -> Bool {
        let here = browsed
        guard let i = here.firstIndex(where: { $0.id == frameID }), here.indices.contains(i + offset) else { return false }
        select(here[i + offset])
        return true
    }

    /// Changes the current frame. Call `finishEdit` once the change is complete, such as when a slider is let go.
    func edit(_ change: (inout Frame) -> Void) {
        guard let i = frames.firstIndex(where: { $0.id == frameID }) else { return }
        scrub(to: 1)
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
            if let neutral = $0.simulation?.neutralExposure { $0.simulation?.exposure = neutral }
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
        edit { $0.simulation = Simulation(film: film, exposure: $0.simulation?.exposure ?? Simulation.defaultExposure) }
        finishEdit()
    }

    func setPaper(_ paper: String) {
        edit { $0.simulation?.paper = paper }
        finishEdit()
    }

    /// Moves a picture that was taken for the wrong kind to a roll of the other kind.
    func switchKind() async {
        guard var moved = frame, !isLocked, !isBusy else { return }
        progress = tr("正在重新载入")
        let oldRoll = moved.roll, disk = disk
        let source = moved
        moved = Frame(id: source.id, roll: source.roll, name: source.name, file: source.file, date: source.date,
                      circled: source.circled, isSaved: source.isSaved)
        if source.simulation == nil {
            moved.simulation = Simulation(film: settings.lastFilm)
        } else {
            moved.analysis = await Task.detached { try? Lab.analyse(source.file, id: source.id, disk: disk) }.value
        }
        guard moved.simulation != nil || moved.analysis != nil else {
            progress = nil
            problem = tr("换不过来")
            return
        }
        moved.roll = rollForPictures(moved.simulation == nil ? .negative : .imported).id
        frames.removeAll { $0.id == source.id }
        frames.append(moved)
        numberFrames()
        textures?.forget(source.id)
        previews.forget(source.id)
        frameID = nil
        await solve(oldRoll)
        await solve(moved.roll)
        progress = nil
        open(roll(moved.roll), showing: frame(moved.id))
        save()
    }

    private func discard(_ frame: Frame) {
        disk.remove(frame)
        previews.forget(frame.id)
        textures?.forget(frame.id)
    }

    // MARK: Deleting

    /// Deletes pictures of one roll. They can be put back for some time.
    func delete(_ gone: [Frame]) {
        guard let first = gone.first, let roll = roll(first.roll) else { return }
        delete(gone, of: roll, notice: gone.count == 1 ? tr("删了第 \(number(of: first)) 张") : tr("删了 \(gone.count) 张"))
    }

    func deleteRoll(_ roll: Roll) { delete(frames(in: roll), of: roll, notice: tr("删了「\(roll.title)」")) }

    private func delete(_ gone: [Frame], of asked: Roll, notice text: String) {
        // Shots may have been added to the roll since it was asked for.
        guard !isBusy, let roll = roll(asked.id) else { return }
        let ids = Set(gone.map(\.id)), here = browsed
        let i = here.firstIndex { $0.id == frameID } ?? 0
        let next = (here.dropFirst(i) + here.prefix(i).reversed()).first { !ids.contains($0.id) }
        let isShown = frameID.map(ids.contains) ?? false
        let deletion = Deletion(roll: roll, position: rolls.firstIndex { $0.id == roll.id } ?? rolls.count, frames: gone)
        frames.removeAll { ids.contains($0.id) }
        if frames(in: roll).isEmpty { rolls.removeAll { $0.id == roll.id } }
        if deletion.count > 0 {
            bin.append(deletion)
            notice = Notice(text: text, deletion: deletion.id)
        }
        chosen = nil
        if isViewing {
            if isShown { select(next) }
        } else if self.roll == nil {
            open(latestRoll)
        } else if isShown {
            select(next)
        }
        if frame == nil { isEnlarged = false }
        save()
        Task { await solve(roll.id) }
    }

    /// Takes the deletion back that the notice is about, and shows its picture where one was shown.
    func undoDeletion() {
        guard !isBusy, let deletion = bin.first(where: { $0.id == notice?.deletion }) else { return }
        takeFromBin([deletion])
        let first = deletion.frames.first.flatMap { frame($0.id) }
        if !isViewing {
            open(roll(deletion.roll.id), showing: first)
        } else if isEnlarged, let first {
            select(first)
        }
        save()      // last, so that the picture does not take a problem off the screen
    }

    func putBack(_ deletions: [Deletion]) {
        guard !isBusy else { return }
        takeFromBin(deletions)
        save()
    }

    private func takeFromBin(_ deletions: [Deletion]) {
        for deletion in deletions {
            // Another deletion may know the roll as it was later.
            if roll(deletion.roll.id) == nil, let latest = bin.last(where: { $0.roll.id == deletion.roll.id }) {
                rolls.insert(latest.roll, at: min(latest.position, rolls.count))
            }
            for frame in deletion.frames {
                let next = frames.firstIndex { $0.roll == frame.roll && number(of: $0) > number(of: frame) }
                frames.insert(frame, at: next ?? frames.count)
            }
        }
        forget(deletions)
        for id in Set(deletions.map(\.roll.id)) { Task { await solve(id) } }
    }

    /// Deletes for good.
    func purge(_ deletions: [Deletion]) {
        let before = bin
        forget(deletions)
        guard save() else {     // keep the files as long as the saved library names them
            bin = before
            return
        }
        for deletion in deletions {
            for frame in deletion.frames { discard(frame) }
            for shot in deletion.roll.shots { try? FileManager.default.removeItem(at: disk.shot(shot)) }
        }
    }

    private func forget(_ deletions: [Deletion]) {
        let ids = Set(deletions.map(\.id))
        bin.removeAll { ids.contains($0.id) }
        if let id = notice?.deletion, ids.contains(id) { notice = nil }
        if bin.isEmpty, tableMode == .bin { tableMode = .rolls }
    }

    private func emptyOldBin() {
        let old = bin.filter { $0.daysLeft == 0 }
        if !old.isEmpty { purge(old) }
    }

    // MARK: Eyedroppers

    /// Turns an eyedropper on, or off if it was already on.
    func togglePick(_ new: Pick) { setPick(pick == new ? nil : new) }

    func setPick(_ new: Pick?) {
        pick = new
        showsWholeScan = new == .base       // the film base is outside the picture
        scrub(to: new == .base ? Timeline.negative : 1)
        problem = nil
    }

    /// `x` and `y` are 0...1 on the picture.
    func pickColour(x: Double, y: Double) {
        guard let picked = pick, let renderer, let job = tableJob() else { return }
        let colour = renderer.sample(job, x: x, y: y, brightest: picked == .base)
        if picked == .base, (colour.max() ?? 0) < 90 {
            problem = tr("这里是黑边，请点橙色的地方")
            return
        }
        setPick(nil)
        editColour { if picked == .base { $0.pickedBase = colour } else { $0.pickedGray = colour } }
    }

    /// A picture at full size that is not on the table, for exporting. It is not kept.
    func texture(for frame: Frame) async throws -> MTLTexture {
        guard let renderer else { throw DarkboxError.noGPU }
        if let cached = textures?.cached(frame) { return cached }
        let disk = disk
        return try await Task.detached(priority: .userInitiated) {
            try autoreleasepool { try renderer.texture(from: Lab.image(of: frame, disk: disk)) }
        }.value
    }

    /// Lets go of everything that can be made again.
    func freeMemory() { textures?.empty() }

    // MARK: Drawing

    func play() {
        guard image != nil else {
            playsWhenLoaded = frame != nil
            return
        }
        isComparing = false
        playback.play(from: settings.video.fromNegative ? Timeline.negative : 0, duration: settings.video.duration)
    }

    func enlarge() {
        guard image != nil, !isBusy else { return }
        scrub(to: 1)
        isEnlarged = true
    }

    /// Shows a moment of the development, and no longer the original.
    func scrub(to time: Double) {
        isComparing = false
        playback.scrub(to: time)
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
        guard let frame, let image else { return nil }
        return finishedJob(for: frame, image: image)
    }

    /// The picture on the whole screen: finished, or a moment of its development while that plays.
    func enlargedJob() -> RenderJob? {
        guard var job = finishedJob() else { return nil }
        if job.frame.exposure == nil { job.time = playback.time }
        return job
    }

    func finishedJob(for frame: Frame, image: MTLTexture) -> RenderJob? {
        guard let renderer else { return nil }
        // A negative always has its edges. The chosen border is for prints.
        let film = borders.border(for: frame, image: image, settings: frame.exposure == nil ? settings.border : BorderSettings(),
                                  filmName: label(of: frame), number: number(of: frame), renderer: renderer)
        return RenderJob(frame: frame, image: image, border: film, time: frame.finalTime, dissolve: settings.video.dissolve)
    }

    private func refreshTiles() {
        guard let frame, let image, !isViewing else { return }
        previews.refreshTiles(for: RenderJob(frame: frame, image: image, dissolve: settings.video.dissolve), isLocked: isLocked)
    }
}
