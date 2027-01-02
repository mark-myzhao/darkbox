@testable import Darkbox
import AVFoundation
import XCTest

@MainActor
final class DarkroomTests: XCTestCase {
    private var root: URL!
    private var disk: Disk { Disk(root: root) }

    override func setUp() async throws {
        root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        Localization.shared.language = .chinese
    }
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
        room.loadCamera(film: "kodak_ektar_100", format: format)
        let id = try XCTUnwrap(room.roll?.id), photo = try picture("photo")
        for _ in 0..<count { room.addShot(photo, to: id) }
        return try XCTUnwrap(room.roll)
    }

    private func blockSaving() throws {
        try FileManager.default.removeItem(at: disk.index)
        try FileManager.default.createDirectory(at: disk.index, withIntermediateDirectories: false)
    }

    func testStartsEmpty() {
        let room = openDarkroom()
        XCTAssertTrue(room.rolls.isEmpty)
        XCTAssertNil(room.problem)
    }

    func testTextsFollowTheChosenLanguage() {
        let imported = Roll(kind: .imported, name: "导入 2"), shot = Roll(kind: .shot, name: "EKTAR 100")
        XCTAssertEqual(tr("继续拍 \(3)/\(36)"), "继续拍 3/36")
        XCTAssertEqual(imported.title, "导入 2")
        Localization.shared.language = .english
        XCTAssertEqual(tr("继续拍 \(3)/\(36)"), "Continue 3/36")
        XCTAssertEqual(tr("画幅 \("135")，\(36) 张"), "Format 135, 36 frames")
        XCTAssertEqual(imported.title, "Import 2")
        XCTAssertEqual(shot.title, "EKTAR 100")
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
        XCTAssertEqual(room.frame?.simulation, Simulation(film: "kodak_ektar_100", paper: "kodak_portra_endura"))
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
        XCTAssertEqual(room.strip.map(room.number(of:)), [1, 3])
        XCTAssertEqual(room.problem, "有 1 张坏了，没有冲出来")
        XCTAssertEqual(shots.map { exists(disk.shot($0)) }, [false, false, false])
        XCTAssertEqual(disk.files(in: disk.damaged), [shots[1]])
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
        _ = try shoot(1, in: room)
        room.addShot(try picture("photo"), to: roll.id)
        XCTAssertEqual(room.rolls.first { $0.id == roll.id }?.shots.count, 2)
    }

    func testShotsAreCutToTheLensTheyWereTakenWith() async throws {
        let room = openDarkroom()
        room.loadCamera(film: "kodak_ektar_100", format: .f135)
        let id = try XCTUnwrap(room.roll?.id), photo = try picture("photo")
        room.addShot(photo, to: id)
        room.addShot(photo, to: id, scale: 0.5)
        await room.develop()
        let widths = try room.strip.map { try ImageLoading.image(at: disk.frame($0.file), rawValues: false).width }
        XCTAssertEqual(Double(widths[1]), Double(widths[0]) / 2, accuracy: 1)
    }

    func testAHalfShotRollCanBePutAside() async throws {
        let room = openDarkroom()
        room.loadCamera(film: "kodak_gold_200", format: .f135)
        room.leaveCamera()
        XCTAssertTrue(room.rolls.isEmpty)       // nothing was shot on it
        let roll = try shoot(2, in: room)
        room.leaveCamera()
        XCTAssertNil(room.roll)
        XCTAssertEqual(room.unfinishedRoll?.id, roll.id)

        let later = openDarkroom()
        XCTAssertNil(later.roll)
        XCTAssertEqual(later.unfinishedRoll?.shots, roll.shots)
        try await later.importPictures(incoming("photo"), as: .imported, onNewRollOf: nil)
        later.open(later.unfinishedRoll)
        XCTAssertTrue(later.isShooting)
        later.leaveCamera()
        XCTAssertEqual(later.roll?.kind, .imported)
    }

    func testRollStopsAtItsCapacity() throws {
        let room = openDarkroom()
        XCTAssertEqual(try shoot(14, format: .f120, in: room).shots.count, 12)
    }

    func testShotsAreCroppedToTheFormat() throws {
        for (format, aspect) in [(FilmFormat.f120, 1.0), (.f135, 1.5)] {
            let photo = try ImageLoading.image(at: EngineTests.url("photo"), rawValues: false)
            let image = try ImageLoading.crop(photo, to: format)
            XCTAssertEqual(Double(image.width) / Double(image.height), aspect, accuracy: 0.01)
        }
    }

    func testDevelopedPictureShowsItsStages() async throws {
        let room = openDarkroom()
        _ = try shoot(1, in: room)
        await room.develop()
        room.playback.stop()
        try await wait { room.previews.stages.count == Timeline.stops.count }
    }

    func testThePictureIsNoLongerComparedOnceItChanges() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), as: .imported, onNewRollOf: FilmChoice(film: "kodak_portra_400"))
        try await wait { room.image != nil }
        room.isComparing = true
        room.edit { $0.simulation?.exposure = 1 }
        XCTAssertFalse(room.isComparing)
        room.isComparing = true
        room.play()
        XCTAssertFalse(room.isComparing)
        room.playback.stop()
    }

    // MARK: The viewing table

    func testTheLampDoesNotFlashTooOften() {
        // More than three flashes in one second could harm people who are sensitive to light.
        var time = 0, flashes: [Int] = [], last = 0.0
        for step in LampStart.steps {
            XCTAssertLessThanOrEqual(step.light, 1)
            if step.light > last + 0.1 { flashes.append(time) }
            (time, last) = (time + step.pause, step.light)
        }
        for start in flashes { XCTAssertLessThanOrEqual(flashes.filter { (start..<start + 1000).contains($0) }.count, 3) }
    }

    func testARollThatIsNotFullShowsItsPicturesOnlyOnceItIsDeveloped() async throws {
        let room = openDarkroom()
        XCTAssertEqual(try shoot(2, in: room).shots.count, 2)
        XCTAssertTrue(room.viewedRolls.isEmpty)
        await room.develop()
        XCTAssertEqual(room.viewedRolls.flatMap(\.frames).count, 2)
    }

    func testAFullRollLiesOnTheViewingTableAsNegativesUntilItIsDeveloped() async throws {
        let room = openDarkroom()
        let roll = try shoot(12, format: .f120, in: room)
        let negatives = room.viewedRolls.flatMap(\.frames)
        XCTAssertEqual(negatives.map(\.file), roll.shots)
        XCTAssertEqual(negatives.map(room.number(of:)), Array(1...12))
        XCTAssertTrue(negatives.allSatisfy { $0.finalTime == Timeline.negative })
        let picture = try Lab.image(of: negatives[0], disk: disk)
        XCTAssertEqual(picture.width, picture.height)

        await room.develop()
        room.playback.stop()
        let developed = room.viewedRolls.flatMap(\.frames)
        XCTAssertEqual(developed.map(\.date), negatives.map(\.date))
        XCTAssertTrue(developed.allSatisfy { $0.finalTime == 1 })
    }

    func testFramesOfOldLibrariesGetTheDateOfTheirFile() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), as: .imported, onNewRollOf: FilmChoice(film: "kodak_portra_400"))
        let frame = try XCTUnwrap(room.frame)
        room.edit { $0.date = nil }
        room.save()
        XCTAssertEqual(openDarkroom().frames.first?.date, disk.date(of: disk.frame(frame.file)))
    }

    func testLookingAtPicturesLeavesTheOpenRollAlone() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), as: .imported, onNewRollOf: FilmChoice(film: "kodak_portra_400"))
        let imported = try XCTUnwrap(room.frame)
        let roll = try shoot(12, format: .f120, in: room)
        room.startViewing()
        let all = room.viewedRolls.flatMap(\.frames)
        XCTAssertEqual(all.map(\.roll), Array(repeating: roll.id, count: 12) + [imported.roll])     // the latest roll comes first
        room.view(all[10])
        XCTAssertTrue(room.step(1))
        XCTAssertFalse(room.step(1))        // not from one roll to the next
        XCTAssertEqual(room.roll?.id, roll.id)
        room.stopViewing()
        XCTAssertTrue(room.isShooting)
        XCTAssertNil(room.frame)

        room.startViewing()
        room.view(imported)
        room.workOnViewedFrame()
        XCTAssertFalse(room.isViewing)
        XCTAssertEqual(room.roll?.id, imported.roll)
        XCTAssertEqual(room.frame?.id, imported.id)
    }

    func testMovedPicturesKeepTheirPlace() async throws {
        let room = openDarkroom()
        _ = try shoot(4, format: .f120, in: room)
        await room.develop()
        room.playback.stop()
        room.circle(room.strip)
        func layout(_ room: Darkroom) -> TableLayout { TableLayout(circled: room.circledRolls, places: room.slidePlaces) }
        let before = layout(room), moved = before.slides[1], target = CGPoint(x: 120, y: 500)
        XCTAssertEqual(before.slide(at: moved.center), moved)
        room.lay(try XCTUnwrap(before.place(of: moved.frame, at: target)))

        let again = openDarkroom(), after = layout(again)
        XCTAssertEqual(after.slides.last?.frame.id, moved.frame.id)
        XCTAssertEqual(after.slides.last?.center, target)
        XCTAssertEqual(after.slides[0].center, before.slides[0].center)     // the others stay in line
        XCTAssertEqual(after.slides[1].center, before.slides[2].center)
        again.tidyTable()
        XCTAssertEqual(layout(again).slides.map(\.center), before.slides.map(\.center))
    }

    func testOnlyOneRollIsSpreadAndTheOthersLieInRows() async throws {
        let room = openDarkroom()
        for _ in 0..<2 {
            _ = try shoot(3, in: room)
            await room.develop()
            room.playback.stop()
        }
        XCTAssertEqual(room.spreadRoll, room.rolls[1].id)       // the one that was developed last
        let layout = TableLayout(rolls: room.viewedRolls, spread: room.spreadRoll, aspect: room.filmAspect)
        XCTAssertEqual(layout.groups.map(\.style), [.sheet, .row])
        XCTAssertEqual(layout.spreadRoll, room.spreadRoll)
        XCTAssertTrue(layout.months.isEmpty)
        let inRow = try XCTUnwrap(layout.slides.last)
        XCTAssertNil(layout.slide(at: inRow.center))            // touching a row spreads it
        XCTAssertEqual(layout.group(at: inRow.center)?.roll.id, room.rolls[0].id)
        XCTAssertEqual(layout.slide(at: layout.slides[0].center)?.frame.id, room.frames(in: room.rolls[1])[0].id)
    }

    func testManyRollsAreSortedByMonth() {
        let days = [0, 1, 40, 41, 42, 80, 81, 82, 83].map { Date(timeIntervalSince1970: 1_700_000_000 - Double($0) * 86400) }
        let rolls = days.map { day in
            let roll = Roll(kind: .imported, name: "roll")
            return Darkroom.ViewedRoll(roll: roll, frames: [Frame(roll: roll.id, name: "", file: "", date: day)])
        }
        XCTAssertEqual(TableLayout(rolls: rolls, spread: nil) { _ in 1.5 }.months.count, 3)
        XCTAssertEqual(TableLayout(rolls: Array(rolls.prefix(8)), spread: nil) { _ in 1.5 }.months.count, 0)
    }

    func testAContactSheetStaysWithinItsWidth() {
        let upright = 0.7, square = 1.0, sideways = 1.4
        let rolls = [[sideways], Array(repeating: sideways, count: 36), Array(repeating: upright, count: 40), Array(repeating: square, count: 12),
                     [sideways, upright, sideways], Array(repeating: upright, count: 7), []]
        for aspects in rolls {
            let sheet = ContactSheet(aspects: aspects, width: 372)
            XCTAssertEqual(sheet.pictures.count, aspects.count)
            for (place, aspect) in zip(sheet.pictures, aspects) {
                XCTAssertEqual(place.width / place.height, aspect, accuracy: 0.001)
                XCTAssertGreaterThanOrEqual(place.minX, 0)
                XCTAssertLessThanOrEqual(place.maxX, 372.01)
                XCTAssertLessThanOrEqual(place.maxY, sheet.height + 0.01)
            }
            for (i, place) in sheet.pictures.enumerated() {
                for other in sheet.pictures.dropFirst(i + 1) { XCTAssertFalse(place.insetBy(dx: 0.1, dy: 0.1).intersects(other)) }
            }
        }
    }

    /// The table is laid out before its pictures are drawn.
    func testTheShapeOfAPieceOfFilmIsKnownBeforeItIsDrawn() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo", "photo"), as: .imported, onNewRollOf: nil)
        room.playback.stop()
        room.rotate()
        for frame in room.strip {
            let drawn = await room.slide(of: frame), picture = try XCTUnwrap(drawn)
            XCTAssertEqual(room.filmAspect(of: frame), Double(picture.width) / Double(picture.height), accuracy: 0.01)
        }
    }

    func testCirclesAndNotesAreKept() async throws {
        let room = openDarkroom()
        _ = try shoot(3, in: room)
        await room.develop()
        room.playback.stop()
        let roll = try XCTUnwrap(room.roll), picture = room.strip[1]
        room.circle([picture])
        room.setNote("  海边的周末，还有很长很长的说明 ", on: roll.id)
        let again = openDarkroom()
        XCTAssertEqual(again.circledRolls.flatMap(\.frames).map(\.id), [picture.id])
        XCTAssertEqual(again.roll?.note, "海边的周末，还有很长很长")
        XCTAssertEqual(again.frames[1].look, room.frames[1].look)
        again.circle(again.strip)               // not all of them have a circle, so all get one
        XCTAssertEqual(again.circledRolls.first?.frames.count, 3)
        again.circle(again.strip)
        XCTAssertTrue(again.circledRolls.isEmpty)
        again.setNote(" ", on: roll.id)
        XCTAssertNil(again.roll?.note)
    }

    func testAContactSheetCanBeDrawn() async throws {
        let room = openDarkroom()
        _ = try shoot(2, in: room)
        await room.develop()
        room.playback.stop()
        let (sheet, longEdge) = ContactSheetPicture.layout(aspects: room.strip.map(room.filmAspect))
        XCTAssertGreaterThan(longEdge, 300)
        let drawn = await room.slide(of: room.strip[0])
        let picture = try ContactSheetPicture.draw([drawn, nil], on: sheet, of: try XCTUnwrap(room.roll), date: .now)
        XCTAssertEqual(picture.width, 2400)
    }

    func testTakingACircleAwayKeepsTheWayToTheOthers() async throws {
        let room = openDarkroom()
        _ = try shoot(3, in: room)
        await room.develop()
        room.playback.stop()
        room.circle(room.strip)
        room.startViewing()
        room.showOnTable(.circled)
        let all = room.frames
        room.view(all[1])
        room.circle([all[1]])
        XCTAssertTrue(room.step(1))
        XCTAssertEqual(room.frameID, all[2].id)
        XCTAssertTrue(room.step(-1))
        XCTAssertEqual(room.frameID, all[0].id)     // it is no longer among them
    }

    /// The label ends before the count, in both languages and with the longest texts.
    func testLabelsLeaveRoomForTheCount() {
        for language in [Language.chinese, .english] {
            Localization.shared.language = language
            for film in FilmCatalog.shared.films {
                for note in [nil, String(repeating: "海", count: Roll.longestNote)] {
                    for (style, daysLeft) in [(TableLayout.Style.row, nil), (.row, 30), (.sheet, nil)] as [(TableLayout.Style, Int?)] {
                        var roll = Roll(kind: .shot, name: film.label, film: film.id)
                        roll.note = note
                        let group = TableLayout.Group(roll: roll, style: style, y: 0, date: .now, count: 120, circled: 36, daysLeft: daysLeft)
                        let head = RollHead(group, tilt: 0)
                        head.show(group, tilt: 0, menu: style == .sheet || daysLeft != nil ? UIMenu() : nil)
                        guard let label = head.subviews.first(where: { $0 is TapeLabel }), let count = head.subviews.first(where: { $0 is UILabel })
                        else { return XCTFail("no label") }
                        XCTAssertLessThanOrEqual(label.frame.maxX, count.frame.minX + 1, "\(film.label) \(style) \(language)")
                    }
                }
            }
        }
    }

    // MARK: Deleting

    func testADeletedPictureCanBePutBackInItsPlace() async throws {
        let room = openDarkroom()
        _ = try shoot(3, in: room)
        await room.develop()
        room.playback.stop()
        let all = room.strip, gone = all[1]
        room.select(gone)
        room.delete([gone])
        XCTAssertEqual(room.strip.map(room.number(of:)), [1, 3])        // the numbers stay
        XCTAssertEqual(room.frameID, all[2].id)
        XCTAssertTrue(exists(disk.frame(gone.file)))
        XCTAssertEqual(room.notice?.text, "删了第 2 张")

        room.undoDeletion()
        XCTAssertEqual(room.strip, all)
        XCTAssertEqual(room.frameID, gone.id)
        XCTAssertTrue(room.bin.isEmpty)
        XCTAssertNil(room.notice)
        XCTAssertEqual(openDarkroom().strip.map(\.id), all.map(\.id))
    }

    func testADeletedRollSurvivesARestartAndGoesForGoodWithItsFiles() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), as: .imported, onNewRollOf: nil)
        let kept = try XCTUnwrap(room.frame)
        let roll = try shoot(2, in: room)
        await room.develop()
        room.playback.stop()
        let gone = room.strip
        room.deleteRoll(try XCTUnwrap(room.roll))
        XCTAssertEqual(room.rolls.count, 1)
        XCTAssertEqual(room.frameID, kept.id)       // the other roll is open now

        let again = openDarkroom()
        XCTAssertEqual(again.frames.map(\.id), [kept.id])        // what is in the bin is not taken for lost
        XCTAssertEqual(again.deletedRolls.flatMap(\.frames).map(\.id), gone.map(\.id))
        again.putBack(again.bin)
        XCTAssertEqual(again.rolls.map(\.id), [kept.roll, roll.id])
        XCTAssertEqual(again.frames(in: again.rolls[1]).map(\.id), gone.map(\.id))

        again.deleteRoll(again.rolls[1])
        again.purge(again.bin)
        for frame in gone { XCTAssertFalse(exists(disk.frame(frame.file))) }
        XCTAssertTrue(exists(disk.frame(kept.file)))
        XCTAssertTrue(openDarkroom().bin.isEmpty)
    }

    func testAnUndevelopedRollCanBePutBack() throws {
        let room = openDarkroom(), roll = try shoot(2, in: room)
        room.deleteRoll(roll)
        XCTAssertNil(room.roll)
        let again = openDarkroom()
        XCTAssertTrue(again.rolls.isEmpty)
        XCTAssertEqual(again.deletedRolls.first?.frames.count, 2)
        again.putBack(again.bin)
        XCTAssertEqual(again.unfinishedRoll?.shots, roll.shots)
    }

    /// Pictures can still be on their way to a roll while it is being deleted.
    func testNoShotIsLostWhenItsRollIsDeleted() async throws {
        let room = openDarkroom(), asked = try shoot(1, in: room), photo = try picture("photo")
        room.addShot(photo, to: asked.id)       // while the question is open
        room.deleteRoll(asked)
        room.addShot(photo, to: asked.id)       // after the answer
        room.deleteRoll(asked)                  // nothing is left to delete
        XCTAssertEqual(room.bin.map(\.count), [3])
        try photo.write(to: disk.shot(ShotName(roll: asked.id, format: .f135).file))     // written, but the app was stopped

        let again = openDarkroom()
        XCTAssertTrue(again.rolls.isEmpty)
        XCTAssertEqual(again.bin.map(\.count), [4])
        again.putBack(again.bin)
        again.open(again.unfinishedRoll)
        await again.develop()
        again.playback.stop()
        XCTAssertEqual(again.strip.count, 4)
        XCTAssertEqual(openDarkroom().strip.count, 4)
    }

    /// Pictures of one roll that were deleted one after the other bring the roll back with what was last written on it.
    func testARollComesBackAsItWasLast() async throws {
        let room = openDarkroom()
        _ = try shoot(2, in: room)
        await room.develop()
        room.playback.stop()
        let roll = try XCTUnwrap(room.roll), all = room.strip
        room.delete([all[1]])
        room.setNote("海边", on: roll.id)
        room.delete([all[0]])
        XCTAssertTrue(room.rolls.isEmpty)
        room.putBack([room.bin[0]])
        XCTAssertEqual(room.rolls.first?.note, "海边")
        room.putBack(room.bin)
        XCTAssertEqual(room.frames.map(\.id), all.map(\.id))
    }

    func testTheBinIsEmptiedAfterThirtyDays() async throws {
        let first = openDarkroom()
        _ = try shoot(2, in: first)
        await first.develop()
        first.playback.stop()
        let all = first.strip
        first.delete([all[0]])
        first.delete([all[1]])
        guard case .loaded(var library) = try disk.load() else { return XCTFail("nothing was saved") }
        library.bin?[0].date = .now.addingTimeInterval(-30.1 * 86400)
        library.bin?[1].date = .now.addingTimeInterval(-28.5 * 86400)
        try disk.save(library)

        let room = openDarkroom()
        XCTAssertEqual(room.bin.map(\.daysLeft), [2])
        XCTAssertFalse(exists(disk.frame(all[0].file)))
        XCTAssertTrue(exists(disk.frame(all[1].file)))
    }

    func testFilesAreKeptIfADeletionCannotBeSaved() async throws {
        let room = openDarkroom(), roll = try shoot(1, in: room)
        room.deleteRoll(roll)
        try blockSaving()
        room.purge(room.bin)
        XCTAssertEqual(room.bin.count, 1)
        XCTAssertTrue(exists(disk.shot(roll.shots[0])))
        XCTAssertNotNil(room.problem)
    }

    /// The app is stopped after a deletion, or its undoing, could not be saved.
    func testNothingIsLostIfTheBinCannotBeSaved() async throws {
        let room = openDarkroom()
        _ = try shoot(2, in: room)
        await room.develop()
        room.playback.stop()
        let all = room.strip
        func failToSave(_ change: () -> Void) throws {
            let saved = try Data(contentsOf: disk.index)
            try blockSaving()
            change()
            XCTAssertNotNil(room.problem)
            try FileManager.default.removeItem(at: disk.index)
            try saved.write(to: disk.index)
        }
        try failToSave { room.delete([all[0]]) }
        XCTAssertEqual(openDarkroom().strip.map(\.id), all.map(\.id))
        room.save()
        try failToSave { room.undoDeletion() }
        let again = openDarkroom()
        XCTAssertEqual(again.strip.map(\.id), [all[1].id])
        again.putBack(again.bin)
        XCTAssertEqual(again.strip.map(\.id), all.map(\.id))
    }

    func testChosenPicturesAreDeletedTogether() async throws {
        let room = openDarkroom()
        _ = try shoot(3, in: room)
        await room.develop()
        room.playback.stop()
        room.startViewing()
        room.startChoosing()
        for frame in [room.strip[0], room.strip[1], room.strip[2], room.strip[1]] { room.choose(frame) }      // the last tap takes one back
        room.delete(room.chosenFrames)
        XCTAssertNil(room.chosen)
        XCTAssertEqual(room.frames.map(room.number(of:)), [2])
        XCTAssertEqual(room.notice?.text, "删了 2 张")
        room.undoDeletion()
        XCTAssertEqual(room.frames.map(room.number(of:)), [1, 2, 3])
    }

    // MARK: Importing

    func testNegativesAndPhotosLieInOneListOfRolls() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("neg1", "neg2"), as: .negative, onNewRollOf: FilmChoice(film: "kodak_portra_400"))
        XCTAssertTrue(room.hasNegatives)
        XCTAssertEqual(room.roll?.name, "PORTRA 400")
        XCTAssertEqual(room.frame.map(room.label(of:)), "PORTRA 400")
        XCTAssertTrue(room.strip.allSatisfy { $0.solution != nil })
        try await room.importPictures(incoming("photo"), as: .imported, onNewRollOf: FilmChoice(film: "kodak_portra_400"))
        room.playback.stop()
        XCTAssertFalse(room.hasNegatives)
        XCTAssertEqual(room.rolls.map(\.kind), [.negative, .imported])
        XCTAssertEqual(openDarkroom().roll?.kind, .imported)
    }

    func testEveryFilmHasAPackInEveryFormat() {
        for film in FilmCatalog.shared.films {
            for format in film.formats { XCTAssertNotNil(PackPicture.picture(of: film.id, format: format), "\(film.id) \(format.rawValue)") }
        }
    }

    func testImportedPhotosKeepTheFilmOfTheirRoll() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), as: .imported, onNewRollOf: FilmChoice(film: "kodak_ektar_100", format: .f120))
        room.playback.stop()
        XCTAssertEqual(room.roll?.name, "EKTAR 100")
        XCTAssertEqual(room.roll?.format, .f120)
        XCTAssertTrue(room.isLocked)
        room.loadCamera(film: "kodak_portra_400", format: .f135)        // the film chosen last is another one now
        room.leaveCamera()
        try await room.importPictures(incoming("photo"), as: .imported, onNewRollOf: nil)
        room.playback.stop()
        XCTAssertEqual(room.rolls.count, 1)
        XCTAssertEqual(room.strip.map(\.simulation), Array(repeating: Simulation(film: "kodak_ektar_100"), count: 2))
    }

    func testPhotosWithoutAFilmForTheirRollCanChangeIt() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), as: .imported, onNewRollOf: nil)
        room.playback.stop()
        XCTAssertFalse(room.isLocked)
        room.setFilm("kodak_ektar_100")
        XCTAssertEqual(room.frame?.simulation?.film, "kodak_ektar_100")
    }

    func testScannedReversalFilmIsShownAsItIs() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), as: .reversal, onNewRollOf: FilmChoice(film: "fujifilm_provia_100f", format: .f120))
        room.playback.stop()
        XCTAssertEqual(room.roll?.film, "fujifilm_provia_100f")
        XCTAssertEqual(room.roll?.format, .f120)
        XCTAssertNotEqual(room.settings.lastFilm, "fujifilm_provia_100f")
        XCTAssertTrue(room.isLocked)
        let simulation = Simulation.scan(of: "fujifilm_provia_100f")
        XCTAssertEqual(room.frame?.simulation, simulation)
        room.edit { $0.simulation?.exposure = 1 }
        room.reset()
        XCTAssertEqual(room.frame?.simulation, simulation)

        try await room.importPictures(incoming("photo"), as: .reversal, onNewRollOf: nil)
        room.playback.stop()
        XCTAssertEqual(room.rolls.count, 1)
        XCTAssertEqual(openDarkroom().frames.map(\.simulation), [simulation, simulation])
    }

    func testCompensationStaysWithEachShot() async throws {
        let room = openDarkroom()
        room.loadCamera(film: "kodak_ektar_100", format: .f135)
        let id = try XCTUnwrap(room.roll?.id), photo = try picture("photo")
        for stops in [nil, 0.7, 1.0, -1.0] { room.addShot(photo, to: id, compensation: stops) }
        await room.develop()
        room.playback.stop()
        XCTAssertEqual(room.strip.compactMap(\.simulation?.exposure), [0.5, 1.2, 1.5, -0.5])
    }

    func testDevelopingEndsNoSoonerThanTheRewind() async throws {
        let room = openDarkroom()
        room.loadCamera(film: "kodak_ektar_100", format: .f135)
        room.addShot(try picture("photo"), to: try XCTUnwrap(room.roll?.id))
        var isRewound = false
        await room.develop {
            XCTAssertEqual(room.finishedNegatives.count, 1)
            try? await Task.sleep(for: .seconds(1))
            XCTAssertTrue(room.isDeveloping)
            XCTAssertEqual(self.disk.files(in: self.disk.shots).count, 1)      // kept, should the app be stopped now
            isRewound = true
        }
        room.playback.stop()
        XCTAssertTrue(isRewound)
        XCTAssertTrue(room.finishedNegatives.isEmpty)
        XCTAssertEqual(room.roll?.isDeveloped, true)
    }

    func testTheFilmMovesTheWayOfTheNextPicture() async throws {
        let room = openDarkroom(), photo = try picture("photo")
        room.loadCamera(film: "kodak_ektar_100", format: .f135)
        for _ in 0..<3 { room.addShot(photo, to: try XCTUnwrap(room.roll?.id)) }
        await room.develop()
        room.select(room.strip[2])
        XCTAssertEqual(room.filmDirection, 1)
        room.step(-1)
        XCTAssertEqual(room.filmDirection, -1)
        room.loadCamera(film: "kodak_ektar_100", format: .f135)
        XCTAssertEqual(room.filmDirection, 0)
        XCTAssertEqual(room.loadedRoll, room.roll?.id)
        room.leaveCamera()
        XCTAssertEqual(room.filmDirection, 0)
    }

    func testRewindCountsDownToZero() {
        let now = Date.now, rewind = Rewind(frames: 36), times = stride(from: 0, through: 1.2, by: 0.1).map { now.addingTimeInterval($0) }
        let counts = times.map(rewind.framesLeft)
        XCTAssertEqual(counts.first, 36)
        XCTAssertEqual(counts.last, 0)
        XCTAssertEqual(counts, counts.sorted(by: >))
    }

    func testCameraSoundIsAPlayableFile() throws {
        let samples = Click.samples(of: [Click(time: 0, pitch: 2600, loudness: 0.4, length: 0.02), Click(time: 0.2, pitch: 900, loudness: 1, length: 0.05)])
        XCTAssertEqual(samples.map(abs).max() ?? 0, 0.6, accuracy: 0.001)
        XCTAssertEqual(try AVAudioPlayer(data: CameraSound.wave(of: samples)).duration, 0.27, accuracy: 0.01)
    }

    func testUnreadableImportIsReportedAndLeavesNothingBehind() async throws {
        let room = openDarkroom()
        let broken = IncomingPicture(name: "broken") { Data("nonsense".utf8) }
        let missing = IncomingPicture(name: "missing") { nil }
        try await room.importPictures([broken, missing] + incoming("photo"), as: .imported, onNewRollOf: nil)
        room.playback.stop()
        XCTAssertEqual(room.strip.map(\.name), ["photo"])
        XCTAssertEqual(room.problem, "有 2 张打不开")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: disk.frames.path).count, 1)
    }

    func testSwitchingKindMovesThePictureAcross() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("neg1"), as: .imported, onNewRollOf: nil)
        XCTAssertFalse(room.hasNegatives)
        room.circle(room.strip)
        await room.switchKind()
        XCTAssertTrue(room.hasNegatives)
        XCTAssertEqual(room.frame?.name, "neg1")
        XCTAssertNotNil(room.frame?.solution)
        XCTAssertEqual(room.frame?.isCircled, true)
        await room.switchKind()
        XCTAssertFalse(room.hasNegatives)
        XCTAssertNotNil(room.frame?.simulation)
    }

    func testThumbnailFollowsAnEdit() async throws {
        let room = openDarkroom()
        try await room.importPictures(incoming("photo"), as: .imported, onNewRollOf: nil)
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

    /// The app can be stopped after a picture was written and before the library was.
    func testShotMissingFromTheLibraryGoesBackToItsRoll() throws {
        let roll = try shoot(1, in: openDarkroom())
        let before = try Data(contentsOf: disk.index)
        let room = openDarkroom()
        room.addShot(try picture("photo"), to: roll.id)
        let shots = room.roll?.shots
        try before.write(to: disk.index)
        XCTAssertEqual(openDarkroom().roll?.shots, shots)
        XCTAssertEqual(shots?.count, 2)
    }

    func testNoPictureIsLostWithTheLibrary() async throws {
        let first = openDarkroom()
        await first.importPictures(try incoming("photo"), as: .imported, onNewRollOf: FilmChoice(film: "kodak_portra_400"))
        let file = try XCTUnwrap(first.frame?.file)
        let shots = try shoot(2, in: first).shots
        try Data("{broken".utf8).write(to: disk.index)
        let room = openDarkroom()
        XCTAssertEqual(room.frames.map(\.file), [file])
        XCTAssertEqual(Set(room.rolls.flatMap(\.shots)), Set(shots))
        XCTAssertEqual(room.rolls.count, 2)
        XCTAssertNotNil(room.problem)
        XCTAssertEqual(openDarkroom().frames.map(\.file), [file])       // the recovered library was saved with everything
    }

    /// If the recovered library cannot be saved either, the next start has to find everything again.
    func testRecoveryIsRepeatedIfItCouldNotBeSaved() async throws {
        let first = openDarkroom()
        await first.importPictures(try incoming("photo"), as: .imported, onNewRollOf: FilmChoice(film: "kodak_portra_400"))
        let roll = try shoot(1, format: .f120, in: first)
        try FileManager.default.removeItem(at: disk.index)
        for _ in 0..<2 {
            let room = openDarkroom()
            XCTAssertEqual(room.frames.count, 1)
            XCTAssertEqual(room.rolls.first { $0.id == roll.id }?.format, .f120)
            XCTAssertEqual(room.rolls.flatMap(\.shots), roll.shots)
            try FileManager.default.removeItem(at: disk.index)
        }
    }

    func testImportMissingFromTheLibraryIsFoundAgain() async throws {
        let room = openDarkroom()
        await room.importPictures(try incoming("photo"), as: .imported, onNewRollOf: FilmChoice(film: "kodak_portra_400"))
        let before = try Data(contentsOf: disk.index)
        await room.importPictures(try incoming("photo"), as: .imported, onNewRollOf: FilmChoice(film: "kodak_portra_400"))
        let files = Set(room.frames.map(\.file))
        try before.write(to: disk.index)
        XCTAssertEqual(Set(openDarkroom().frames.map(\.file)), files)
        XCTAssertEqual(files.count, 2)
    }

    /// Developing that was cut short leaves pictures that no roll lists. The exposed ones are still there.
    func testLeftoversOfDevelopingAreRemoved() throws {
        let shots = try shoot(1, in: openDarkroom()).shots
        try picture("photo").write(to: disk.frame("left.jpg"))
        let room = openDarkroom()
        XCTAssertEqual(disk.files(in: disk.frames), [])
        XCTAssertEqual(room.roll?.shots, shots)
    }

    /// The file is there but cannot be read now. Nothing may be shot or overwritten until it can.
    func testNothingIsShotWhileTheLibraryCannotBeRead() throws {
        try FileManager.default.createDirectory(at: disk.index, withIntermediateDirectories: false)
        let room = openDarkroom()
        room.loadCamera(film: "kodak_ektar_100", format: .f135)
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
        XCTAssertEqual(room.settings.border.filmWidth, 0.9)     // was 0.8, the old default
        room.settings.border.filmWidth = 0.8
        room.save()
        XCTAssertEqual(openDarkroom().settings.border.filmWidth, 0.8)
        XCTAssertEqual(room.frames.first?.simulation, Simulation(film: "kodak_portra_400", paper: "kodak_portra_endura"))
        XCTAssertEqual(room.frames.last?.adjustments.exposure, 40)
        XCTAssertEqual(room.frames.last?.pickedGray, [128, 120, 110])
        XCTAssertEqual(room.frames.last?.solution?.slope, NegativeMath.gold)
    }

    /// Places on the table of earlier versions mean nothing on this one.
    func testPicturesOfEarlierVersionsGetNumbersAndNoPlaces() async throws {
        let first = openDarkroom()
        try await first.importPictures(incoming("photo", "photo"), as: .imported, onNewRollOf: nil)
        first.playback.stop()
        first.lay(SlidePlace(frame: first.frames[0].id, x: 1, y: 1))
        guard case .loaded(var library) = try disk.load() else { return XCTFail("nothing was saved") }
        library.version = 2
        for i in library.frames.indices { library.frames[i].number = nil }
        try disk.save(library)
        let room = openDarkroom()
        XCTAssertEqual(room.strip.map(room.number(of:)), [1, 2])
        XCTAssertFalse(room.hasMovedSlides)
    }

    /// Someone who last looked at an empty negative side must still find a roll open.
    func testOldLibraryWithAnEmptySideOpensARoll() throws {
        let old = try String(contentsOf: EngineTests.url("library-v1", "json"), encoding: .utf8)
        try old.replacingOccurrences(of: "\"workspace\": \"digital\"", with: "\"workspace\": \"negative\"")
            .replacingOccurrences(of: "\"openNegativeRoll\"", with: "\"unused\"").write(to: disk.index, atomically: true, encoding: .utf8)
        XCTAssertNotNil(openDarkroom().roll)
    }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(condition())
    }
}
