import SwiftUI

/// The paper form under the table: look, border, export. Its height is fixed, so that the picture above never moves.
/// It scrolls only if a tab holds more than fits.
struct PanelView: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.isShortScreen) private var isShortScreen
    @Environment(\.sleeve) private var sleeve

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
        case .look: room.hasNegatives ? tr("调色") : tr("胶片")
        case .border: tr("片边")
        case .export: tr("导出")
        }
    }

    private var tabs: some View {
        Segments(options: PanelTab.allCases.map { ($0, title($0)) },
                 selection: Binding { room.tab } set: { room.tab = $0; room.setPick(nil) }, mark: sleeve)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .overlay(alignment: .top) { Rectangle().fill(Color.edge).frame(height: 1) }
    }
}

/// A setting: its name, and what it is set with.
struct LabeledRow<Content: View>: View {
    var title: String?
    /// How wide the longest name of the rows that stand together is.
    var titleWidth = (chinese: 44.0, english: 64.0)
    var titleSize = 14.0
    var titleColor = Color.mute
    @ViewBuilder var content: Content
    @ScaledMetric private var scale = 1.0

    var body: some View {
        RowOrColumn(spacing: 12) {
            if let title {
                Text(title).font(.system(size: titleSize * scale, weight: .medium)).foregroundStyle(titleColor).lineLimit(1).fixedSize()
                    .frame(width: (Localization.shared.language == .chinese ? titleWidth.chinese : titleWidth.english) * scale, alignment: .leading)
                    .accessibilityHidden(true)      // the name of the group below
            }
            HStack(spacing: 12) { content }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(title ?? "")
        }
    }
}

/// A row, or a column where the text is so large that it needs the whole width.
struct RowOrColumn<Content: View>: View {
    var spacing: Double
    var alignment = VerticalAlignment.center
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}
