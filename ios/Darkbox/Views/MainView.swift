import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What a sheet shows.
enum Sheet: String, Identifiable {
    case rolls, loadFilm, about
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
    @State private var isShortScreen = false

    private var sleeve: Color {
        if let film = room.frame?.simulation?.film ?? room.roll?.film { return Sleeve.color(film) }
        return room.workspace == .digital ? Sleeve.color(room.settings.lastFilm) : Sleeve.yellow
    }

    var body: some View {
        VStack(spacing: 0) {
            Band(sheet: $sheet)
            if room.isViewing {
                ViewingTable()
            } else if room.isShooting {
                ShootView(sheet: $sheet)        // needs the room of the strip; its film label opens the rolls
            } else {
                StripView(sheet: $sheet, importMore: { startImport(intoNewRoll: false) })
                table
            }
        }
        .background {
            Color.table
                .onGeometryChange(for: Bool.self) { $0.size.height < 700 } action: { isShortScreen = $0 }
                .ignoresSafeArea()
        }
        .foregroundStyle(Color.ink)
        .environment(\.sleeve, sleeve)
        .environment(\.isShortScreen, isShortScreen)
        .animation(.linear(duration: 0.18), value: sleeve)
        .animation(.easeInOut(duration: 0.2), value: room.isViewing)
        .fullScreenCover(isPresented: Bindable(room).isEnlarged) { LargeView() }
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
                RollsSheet(open: { next in closeSheet { sheet = next } })
            case .loadFilm: LoadFilmSheet(last: room.settings.lastFilm, importPictures: { closeSheet { startImport(intoNewRoll: true) } })
            case .about: AboutView()
            }
        }
    }

    @ViewBuilder private var table: some View {
        if room.frame != nil {
            TableView()
            PanelView()
        } else {
            EmptyTable(sheet: $sheet, importPictures: { startImport(intoNewRoll: false) })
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
