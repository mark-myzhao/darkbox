import SwiftUI

/// The paper form under the table: look, border, export. Its height is fixed, so that the picture above never moves.
/// It scrolls only if a tab holds more than fits.
struct PanelView: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.isShortScreen) private var isShortScreen

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                Group {
                    switch room.tab {
                    case .look:
                        if room.frame?.simulation == nil { NegativeLook() } else { FilmLook() }
                    case .border: BorderPane()
                    case .export: ExportPane()
                    }
                }
                .padding(.top, isShortScreen ? 8 : 10).padding(.bottom, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: isShortScreen ? 196 : 212)
            tabs
        }
        .background {
            ZStack { Color.paper; Grain() }.ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { Rectangle().fill(Color.edge).frame(height: 1) }
        }
    }

    private func title(_ tab: PanelTab) -> String {
        switch tab {
        case .look: room.workspace == .negative ? "调色" : "胶片"
        case .border: "片边"
        case .export: "导出"
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(PanelTab.allCases, id: \.self) { t in
                UnderlinedTab(title: title(t), isOn: room.tab == t, fillsWidth: true) { room.tab = t; room.setPick(nil) }
            }
        }
        .frame(height: 50)
        .overlay(alignment: .top) { Rectangle().fill(Color.edge).frame(height: 1) }
    }
}

struct LabeledRow<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 12) {
            if let title {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.mute).frame(width: 44, alignment: .leading)
            }
            content
        }
    }
}
