import SwiftUI

/// The paper form under the table: look, border, export.
struct PanelView: View {
    @Environment(Darkroom.self) private var room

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
                .padding(.vertical, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .containerRelativeFrame(.vertical) { height, _ in min(216, height * 0.28) }       // leaves small phones a larger picture
            tabs
        }
        .background(Color.paper.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Color.rule).frame(height: 1) }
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
                let on = room.tab == t
                Button { room.tab = t; room.setPick(nil) } label: {
                    Text(title(t))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(on ? Color.ink : Color.mute)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .overlay(alignment: .top) { if on { Rectangle().fill(Color.ink).frame(width: 46, height: 5) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Color.ink).frame(height: 2) }
    }
}

struct LabeledRow<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 15, weight: .medium)).frame(width: 46, alignment: .leading)
            content
        }
    }
}
