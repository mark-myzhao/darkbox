#if DEBUG
import Foundation

/// Puts the app into a known state for `scripts/screenshots.sh`. Launch arguments: `-scene <name> -fixtures <folder>`.
enum DebugScene {
    /// Returns the sheet to show.
    @MainActor static func apply(to room: Darkroom) async -> Sheet? {
        let arguments = UserDefaults.standard
        guard let scene = arguments.string(forKey: "scene"), let folder = arguments.string(forKey: "fixtures") else { return nil }
        func picture(_ name: String) -> Data? { try? Data(contentsOf: URL(filePath: folder).appending(path: name + ".png")) }
        func importPictures(_ names: [String], into workspace: Workspace) async {
            room.setWorkspace(workspace)
            await room.importPictures(names.map { name in IncomingPicture(name: name) { picture(name) } }, intoNewRoll: true)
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
        case "about": return .about
        case "shoot": shoot(3, format: .f135)
        case "ready": shoot(12, format: .f120)
        case "developed":
            shoot(3, format: .f135)
            await room.develop()
            room.playback.scrub(to: 1)
        case "viewing", "viewed":
            await importPictures(["photo"], into: .digital)
            shoot(3, format: .f135)
            await room.develop()
            shoot(3, format: .f120)
            room.startViewing()
            if scene == "viewed", let latest = room.viewingDays.first?.frames.first { room.view(latest) }
        case "large":
            await importPictures(["photo"], into: .digital)
            room.enlarge()
        case "film": await importPictures(["photo"], into: .digital)
        case "rolls":
            await importPictures(["photo"], into: .digital)
            shoot(3, format: .f135)
            return .rolls
        case "negative", "developing", "border", "export":
            await importPictures(["neg1", "neg2"], into: .negative)
            if scene == "developing" { room.playback.scrub(to: 0.76) }
            if scene == "border" { room.tab = .border }
            if scene == "export" { room.tab = .export }
        default: break
        }
        return nil
    }
}
#endif
