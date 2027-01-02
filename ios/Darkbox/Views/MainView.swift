import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What a sheet shows.
enum Sheet: String, Identifiable {
    case rolls, loadFilm, settings
    var id: String { rawValue }
}

struct MainView: View {
    @Environment(Darkroom.self) private var room
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @State private var sheet: Sheet?
    /// One sheet has to leave before the next can come.
    @State private var afterSheet: (() -> Void)?
    @State private var isPicking = false
    @State private var picks: [PhotosPickerItem] = []
    /// What the photo picker was opened for, and what the new roll is, if there is to be one.
    @State private var importKind = Roll.Kind.imported
    @State private var importChoice: FilmChoice?
    @State private var isShortScreen = false
    /// Whether the viewing table shows nothing but pictures.
    @State private var isPureViewing = false

    private var sleeve: Color {
        if room.hasNegatives { return Sleeve.yellow }
        return Sleeve.color(room.frame?.simulation?.film ?? room.roll?.film ?? room.settings.lastFilm)
    }

    var body: some View {
        ZStack(alignment: .top) {
            if room.isViewing {
                // It lies under the band, so that it does not move when the band goes away.
                ViewingTable(isPure: $isPureViewing).onDisappear { isPureViewing = false }
            } else {
                rollPage
            }
            if !isPureViewing { Band(sheet: $sheet).transition(.move(edge: .top)) }
        }
        .overlay(alignment: .topLeading) {
            if !room.isShooting, !room.isViewing { RollPack(roll: room.roll).padding(.top, Band.height) }       // over the band
        }
        .accessibilityHidden(room.isEnlarged)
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
        .overlay { if room.isEnlarged { LargeView().transition(.opacity) } }
        .animation(.easeInOut(duration: 0.2), value: room.isEnlarged)
        .overlay(alignment: .bottom) { if sheet == nil { NoticeView().padding(.bottom, 76) } }      // above the keys
        .photosPicker(isPresented: $isPicking, selection: $picks, maxSelectionCount: 36, selectionBehavior: .ordered,
                      matching: .images, preferredItemEncoding: .current)
        .onChange(of: appearance, initial: true) { appearance.apply() }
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
            case .loadFilm: LoadFilmSheet(last: room.settings.lastFilm, importPictures: { kind, choice in
                closeSheet { startImport(kind, on: choice) }
            })
            case .settings: SettingsView()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)     // keys that stand side by side have no room for more
    }

    /// The open roll: the camera it is in, or its pictures.
    private var rollPage: some View {
        VStack(spacing: 0) {
            if room.isShooting {
                ShootView(sheet: $sheet)        // needs the room of the strip; its film label opens the rolls
            } else {
                StripView(sheet: $sheet, importMore: { startImport(room.roll?.kind ?? .imported, on: nil) })
                table
            }
        }
        .padding(.top, Band.height)
    }

    @ViewBuilder private var table: some View {
        if room.frame != nil {
            TableView()
            PanelView()
        } else {
            EmptyTable(sheet: $sheet)
        }
    }

    private func closeSheet(then next: @escaping () -> Void) {
        afterSheet = next
        sheet = nil
    }

    private func startImport(_ kind: Roll.Kind, on choice: FilmChoice?) {
        importKind = kind
        importChoice = choice
        isPicking = true
    }

    private func load(_ items: [PhotosPickerItem]) {
        let date = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.omitted))
        let pictures = items.enumerated().map { i, item in
            IncomingPicture(name: "Darkbox_\(date)_\(i + 1)") { try? await item.loadTransferable(type: Data.self) }
        }
        Task { await room.importPictures(pictures, as: importKind, onNewRollOf: importChoice) }
    }
}
