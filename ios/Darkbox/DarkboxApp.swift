import SwiftUI

@main
struct DarkboxApp: App {
    @State private var room = Darkroom()
    @State private var exporter = Exporter()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            MainView()
                .environment(room)
                .environment(exporter)
                .onChange(of: phase) { if phase == .active { room.start() } else { room.leave() } }
        }
    }
}
