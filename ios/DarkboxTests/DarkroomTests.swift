@testable import Darkbox
import XCTest

@MainActor
final class DarkroomTests: XCTestCase {
    private var root: URL!
    private var disk: Disk { Disk(root: root) }

    override func setUp() async throws { root = URL.temporaryDirectory.appending(path: UUID().uuidString) }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    /// A new `Darkroom` on the same folder is what a restart of the app looks like.
    private func openDarkroom() -> Darkroom {
        let room = Darkroom(disk: disk)
        room.start()
        return room
    }

    private func picture(_ name: String) throws -> Data { try Data(contentsOf: EngineTests.url(name)) }

    private func incoming(_ names: String...) throws -> [IncomingPicture] {
        try names.map { name in
            let data = try picture(name)
            return IncomingPicture(name: name) { data }
        }
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Loads a camera and takes `count` pictures.
    private func shoot(_ count: Int, format: FilmFormat = .f135, in room: Darkroom) throws -> Roll {
        room.loadCamera(film: "kodak_ektar_100", paper: "kodak_2383", format: format)
        let id = try XCTUnwrap(room.roll?.id), photo = try picture("photo")
        for _ in 0..<count { room.addShot(photo, to: id) }
        return try XCTUnwrap(room.roll)
    }

    private func blockSaving() throws {
        try FileManager.default.removeItem(at: disk.index)
        try FileManager.default.createDirectory(at: disk.index, withIntermediateDirectories: false)
    }

    func testStartsEmptyOnTheDigitalSide() {
        let room = openDarkroom()
        XCTAssertEqual(room.workspace, .digital)
        XCTAssertTrue(room.rolls.isEmpty)
        XCTAssertNil(room.problem)
    }

    // MARK: Shooting

    func testUndevelopedRollSurvivesARestartAndDevelops() async throws {
        let shots = try shoot(2, in: openDarkroom()).shots

        let room = openDarkroom()
        XCTAssertTrue(room.isShooting)
        XCTAssertEqual(room.roll?.shots, shots)
        XCTAssertTrue(room.strip.isEmpty)
        await room.develop()
        room.playback.stop()
        XCTAssertFalse(room.isShooting)
        XCTAssertTrue(room.isLocked)
        XCTAssertEqual(room.strip.count, 2)
        XCTAssertEqual(room.frame?.simulation, Simulation(film: "kodak_ektar_100", paper: "kodak_2383"))
        for shot in shots { XCTAssertFalse(exists(disk.shot(shot))) }

        XCTAssertEqual(openDarkroom().strip.count, 2)
    }

    func testRollStaysUndevelopedIfPicturesCannotBeWritten() async throws {
        let room = openDarkroom()
        let roll = try shoot(2, in: room)
        try FileManager.default.removeItem(at: disk.frames)         // makes writing fail
        try Data().write(to: root.appending(path: "frames"))
        await room.develop()
        XCTAssertTrue(room.isShooting)
        XCTAssertEqual(room.roll?.shots, roll.shots)
        XCTAssertTrue(room.frames.isEmpty)
        XCTAssertNotNil(room.problem)
        XCTAssertFalse(room.isBusy)

        try FileManager.default.removeItem(at: root.appending(path: "frames"))
        _ = disk                                                    // creates the folder again
        await room.develop()
        XCTAssertEqual(room.strip.count, 2)
    }

    func testDamagedShotDoesNotHoldUpTheOthers() async throws {
        let room = openDarkroom()
        let shots = try shoot(3, in: room).shots
        try Data("damaged".utf8).write(to: disk.shot(shots[1]))
        await room.develop()
        XCTAssertEqual(room.strip.count, 2)
        XCTAssertEqual(room.problem, "有 1 张坏了，没有冲出来")
        XCTAssertEqual(shots.map { exists(disk.shot($0)) }, [false, true, false])
    }

    func testShotsAreKeptIfTheLibraryCannotBeSaved() async throws {
        let room = openDarkroom()
        let roll = try shoot(2, in: room)
        try blockSaving()
        await room.develop()
        XCTAssertTrue(room.isShooting)
        XCTAssertNotNil(room.problem)
        for shot in roll.shots { XCTAssertTrue(exists(disk.shot(shot))) }
    }

    func testShotGoesToItsOwnRollEvenIfAnotherIsOpen() throws {
        let room = openDarkroom()
        let roll = try shoot(1, in: room)
        room.setWorkspace(.negative)
        room.addShot(try picture("photo"), to: roll.id)
        XCTAssertEqual(room.rolls.first { $0.id == roll.id }?.shots.count, 2)
    }

    func testDeletingARollRemovesItsFilesAndNoOthers() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), intoNewRoll: false)
        let kept = try XCTUnwrap(room.frame)
        _ = try shoot(2, in: room)
        await room.develop()
        let gone = room.strip
        room.deleteRoll(try XCTUnwrap(room.roll))
        XCTAssertEqual(room.frames.map(\.id), [kept.id])
        XCTAssertTrue(exists(disk.frame(kept.file)))
        for frame in gone { XCTAssertFalse(exists(disk.frame(frame.file))) }
    }

    func testRemovingTheLastPictureOfACameraRollRemovesItsFileToo() async throws {
        let room = openDarkroom()
        _ = try shoot(1, in: room)
        await room.develop()
        let file = try XCTUnwrap(room.frame?.file)
        room.removeFrame()
        XCTAssertTrue(room.rolls.isEmpty)
        XCTAssertFalse(exists(disk.frame(file)))
    }

    func testFilesAreKeptIfADeletionCannotBeSaved() async throws {
        let room = openDarkroom()
        let roll = try shoot(1, in: room)
        try blockSaving()
        room.deleteRoll(roll)
        XCTAssertTrue(exists(disk.shot(roll.shots[0])))
        XCTAssertNotNil(room.problem)
    }

    func testRollStopsAtItsCapacity() throws {
        let room = openDarkroom()
        XCTAssertEqual(try shoot(14, format: .f120, in: room).shots.count, 12)
    }

    func testShotsAreCroppedToTheFormat() throws {
        for (format, aspect) in [(FilmFormat.f120, 1.0), (.f135, 1.5)] {
            let url = disk.frame("crop.jpg")
            try ImageLoading.cropShot(at: EngineTests.url("photo"), to: format).write(to: url)
            let image = try ImageLoading.image(at: url, rawValues: false)
            XCTAssertEqual(Double(image.width) / Double(image.height), aspect, accuracy: 0.01)
        }
    }

    // MARK: Importing

    func testNegativeSideSortsNegativesFromPhotos() async throws {
        let room = openDarkroom()
        room.setWorkspace(.negative)
        try await room.importPictures(incoming("neg1", "photo", "neg2"), intoNewRoll: false)
        room.playback.stop()
        XCTAssertEqual(room.workspace, .negative)
        XCTAssertEqual(room.strip.map(\.name), ["neg1", "neg2"])
        XCTAssertTrue(room.strip.allSatisfy { $0.solution != nil })
        room.setWorkspace(.digital)
        XCTAssertEqual(room.strip.map(\.name), ["photo"])
    }

    func testUnreadableImportIsReportedAndLeavesNothingBehind() async throws {
        let room = openDarkroom()
        let broken = IncomingPicture(name: "broken") { Data("nonsense".utf8) }
        let missing = IncomingPicture(name: "missing") { nil }
        try await room.importPictures([broken, missing] + incoming("photo"), intoNewRoll: false)
        room.playback.stop()
        XCTAssertEqual(room.strip.map(\.name), ["photo"])
        XCTAssertEqual(room.problem, "有 2 张打不开")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: disk.frames.path).count, 1)
    }

    func testSwitchingKindMovesThePictureAcross() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("neg1"), intoNewRoll: false)
        XCTAssertEqual(room.workspace, .digital)
        await room.switchKind()
        XCTAssertEqual(room.workspace, .negative)
        XCTAssertEqual(room.frame?.name, "neg1")
        XCTAssertNotNil(room.frame?.solution)
        await room.switchKind()
        XCTAssertEqual(room.workspace, .digital)
        XCTAssertNotNil(room.frame?.simulation)
    }

    func testThumbnailFollowsAnEdit() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), intoNewRoll: false)
        let id = try XCTUnwrap(room.frameID)
        room.previews.refreshThumbnail(of: try XCTUnwrap(room.frame))
        try await wait { room.previews.thumbnails[id]?.width ?? 0 > room.previews.thumbnails[id]?.height ?? 0 }
        room.rotate()
        try await wait { room.previews.thumbnails[id]?.width ?? 0 < room.previews.thumbnails[id]?.height ?? 0 }
    }

    // MARK: The library file

    func testDamagedLibraryIsKeptAndShootingGoesOn() throws {
        try Data("{broken".utf8).write(to: disk.index)
        let room = openDarkroom()
        XCTAssertNotNil(room.problem)
        let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("library-damaged") })
        let shots = try shoot(2, in: room).shots
        XCTAssertEqual(openDarkroom().roll?.shots, shots)
    }

    /// The file is there but cannot be read now. Nothing may be shot or overwritten until it can.
    func testNothingIsShotWhileTheLibraryCannotBeRead() throws {
        try FileManager.default.createDirectory(at: disk.index, withIntermediateDirectories: false)
        let room = openDarkroom()
        room.loadCamera(film: "kodak_ektar_100", paper: "kodak_2383", format: .f135)
        XCTAssertTrue(room.rolls.isEmpty)
        XCTAssertNotNil(room.problem)
        try FileManager.default.removeItem(at: disk.index)
        room.start()
        XCTAssertEqual(try shoot(1, in: room).shots.count, 1)
    }

    /// If this fails, people who update the app lose their rolls. Fix the model, not the fixture.
    func testOldLibraryStillOpens() throws {
        try FileManager.default.copyItem(at: EngineTests.url("library-v1", "json"), to: disk.index)
        let room = openDarkroom()
        XCTAssertNil(room.problem)
        XCTAssertEqual(room.rolls.map(\.kind), [.imported, .negative, .shot])
        XCTAssertTrue(room.isShooting)
        XCTAssertEqual(room.roll?.shots, ["a.jpg"])
        XCTAssertEqual(room.roll?.format, .f120)
        XCTAssertEqual(room.settings.border.style, .thin)
        XCTAssertEqual(room.settings.border.label, "MY ROLL")
        XCTAssertEqual(room.frames.first?.simulation, Simulation(film: "kodak_portra_400", paper: "kodak_portra_endura"))
        XCTAssertEqual(room.frames.last?.adjustments.exposure, 40)
        XCTAssertEqual(room.frames.last?.pickedGray, [128, 120, 110])
        XCTAssertEqual(room.frames.last?.solution?.slope, NegativeMath.gold)
    }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(condition())
    }
}
