import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What a sheet shows.
enum Sheet: String, Identifiable {
    case rolls, newNegative, loadCamera, about
    var id: String { rawValue }
}

struct MainView: View {
    @Environment(Darkroom.self) private var room
    @State private var sheet: Sheet?
    /// One sheet has to leave before the next can come.
    @State private var afterSheet: (() -> Void)?
    @State private var isPicking = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var importsIntoNewRoll = false

    private var sleeve: Color {
        if let film = room.frame?.simulation?.film ?? room.roll?.film { return Sleeve.color(film) }
        return Sleeve.yellow
    }

    var body: some View {
        VStack(spacing: 0) {
            Band(sheet: $sheet)
            StripView(sheet: $sheet, importMore: { startImport(intoNewRoll: false) })
            if room.isShooting {
                ShootView()
            } else if room.frame != nil {
                TableView()
                PanelView()
            } else {
                EmptyTable(sheet: $sheet, importPictures: { startImport(intoNewRoll: false) })
            }
        }
        .background(Color.table.ignoresSafeArea())
        .background(alignment: .top) { sleeve.frame(height: 100).ignoresSafeArea(edges: .top) }
        .foregroundStyle(Color.ink)
        .environment(\.sleeve, sleeve)
        .animation(.linear(duration: 0.18), value: sleeve)
        .photosPicker(isPresented: $isPicking, selection: $picks, maxSelectionCount: 36, selectionBehavior: .ordered,
                      matching: .images, preferredItemEncoding: .current)
        .onChange(of: picks) { if !picks.isEmpty { load(picks); picks = [] } }
        .task {
            room.start()
            #if DEBUG
            sheet = await DebugScene.apply(to: room)
            #endif
        }
        .sheet(item: $sheet, onDismiss: { afterSheet?(); afterSheet = nil }) { shown in
            switch shown {
            case .rolls:
                RollsSheet(open: { next in closeSheet { sheet = next } },
                           importRoll: { closeSheet { startImport(intoNewRoll: true) } })
            case .newNegative: NewNegativeSheet()
            case .loadCamera: LoadCameraSheet()
            case .about: AboutView()
            }
        }
    }

    private func closeSheet(then next: @escaping () -> Void) {
        afterSheet = next
        sheet = nil
    }

    private func startImport(intoNewRoll: Bool) {
        importsIntoNewRoll = intoNewRoll
        isPicking = true
    }

    private func load(_ items: [PhotosPickerItem]) {
        let date = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.omitted))
        let pictures = items.enumerated().map { i, item in
            IncomingPicture(name: "Darkbox_\(date)_\(i + 1)") { try? await item.loadTransferable(type: Data.self) }
        }
        Task { await room.importPictures(pictures, intoNewRoll: importsIntoNewRoll) }
    }
}
