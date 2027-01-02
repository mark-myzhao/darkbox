#if DEBUG
import Foundation

/// Puts the app into a known state for `scripts/screenshots.sh`. Launch arguments: `-scene <name> -fixtures <folder>`.
enum DebugScene {
    /// Returns the sheet to show.
    @MainActor static func apply(to room: Darkroom) async -> Sheet? {
        let arguments = UserDefaults.standard
        guard let scene = arguments.string(forKey: "scene"), let folder = arguments.string(forKey: "fixtures") else { return nil }
        func picture(_ name: String) -> Data? { try? Data(contentsOf: URL(filePath: folder).appending(path: name + ".png")) }
        func importPictures(_ names: [String], as kind: Roll.Kind, film: String = "kodak_portra_400") async {
            await room.importPictures(names.map { name in IncomingPicture(name: name) { picture(name) } }, as: kind, onNewRollOf: FilmChoice(film: film))
            while room.image == nil { try? await Task.sleep(for: .milliseconds(100)) }      // the animation starts by itself then
            room.playback.scrub(to: 1)
        }
        func shoot(_ count: Int, format: FilmFormat) {
            room.loadCamera(film: "kodak_ektar_100", format: format)
            guard let roll = room.roll, let photo = picture("photo") else { return }
            for _ in 0..<count { room.addShot(photo, to: roll.id) }
        }

        switch scene {
        case "load": return .loadFilm
        case "settings":
            await importPictures(["photo"], as: .imported)
            room.delete(room.frames)        // so that the bin can be emptied
            return .settings
        case "shoot":
            shoot(3, format: .f135)
            room.setCompensation(0.7)
        case "continue":
            shoot(3, format: .f135)
            room.leaveCamera()
        case "ready": shoot(12, format: .f120)
        case "developed":
            shoot(3, format: .f135)
            await room.develop()
            room.playback.scrub(to: 1)
        case "viewing", "viewed", "circled", "choosing", "bin":
            await importPictures(["photo"], as: .imported)
            shoot(5, format: .f135)
            await room.develop()
            if let roll = room.roll { room.setNote("海边", on: roll.id) }       // not translated
            room.circle([room.strip[1], room.strip[2]])
            shoot(12, format: .f120)
            room.startViewing()
            if scene == "circled" { room.showOnTable(.circled) }
            if scene == "choosing" {
                room.startChoosing()
                room.choose(room.frames[2])
            }
            if scene == "bin" {
                room.delete([room.frames[2]])
                room.showOnTable(.bin)
            }
            if scene == "viewed", let latest = room.viewedRolls.first?.frames.first { room.view(latest) }
        case "large":
            await importPictures(["photo"], as: .imported)
            room.enlarge()
        case "reversal": await importPictures(["photo"], as: .reversal, film: "fujifilm_provia_100f")
        case "film": await importPictures(["photo"], as: .imported)
        case "rolls":
            await importPictures(["neg1", "neg2"], as: .negative)
            await importPictures(["photo"], as: .imported)
            shoot(3, format: .f135)
            return .rolls
        case "negative", "developing", "border", "export":
            await importPictures(["neg1", "neg2"], as: .negative)
            if scene == "developing" { room.playback.scrub(to: 0.76) }
            if scene == "border" { room.tab = .border }
            if scene == "export" { room.tab = .export }
        default: break
        }
        return nil
    }
}
#endif
