import SwiftUI

/// All papers, as small sheets lying in the tray. The chosen one is lifted a little and has a ring.
struct PaperSheets: View {
    @Environment(\.colorScheme) private var scheme
    var selection: String
    var choose: (String) -> Void
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 9) {
            ForEach(FilmCatalog.shared.papers) { paper in
                let isOn = paper.id == selection
                Button { choose(paper.id) } label: {
                    PaperSheet(paper: paper)
                        .colorMultiply(Color(white: scheme == .dark && !isOn ? 0.8 : 1))
                        .overlay { ChoiceRing(isOn: isOn, radius: PaperSheet.radius) }
                        .shadow(color: .black.opacity(isOn ? 0.32 : 0.22), radius: isOn ? 5 : 2, y: isOn ? 5 : 2)
                        .offset(y: isOn ? -2 : 0)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(paper.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.18), value: selection)
    }
}

/// A sheet on top of its pack, or a strip of print film.
private struct PaperSheet: View {
    static let radius: CGFloat = 2.5
    var paper: PrintPaper

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius)
        VStack(alignment: .leading, spacing: 1) {
            Text(paper.short).scaledFont(13) { .box($0) }
            Text(paper.isFilm ? tr("拷贝片") : paper.maker).scaledFont(11) { .latin($0) }.opacity(0.7)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)       // a sheet cannot grow
        .foregroundStyle(paper.isFilm ? Color.cream : Color(hex: 0x221E17))
        .padding(.leading, 9)
        .frame(maxWidth: .infinity, minHeight: 50, maxHeight: 50, alignment: .leading)
        .background { if paper.isFilm { film } else { sheet } }
        .clipShape(shape)
        .background {
            if !paper.isFilm {
                shape.fill(Color(hex: 0xBDB49E)).offset(y: 2)       // the edges of the pack below
                shape.fill(Color(hex: 0xD9D1BD)).offset(y: 1)
            }
        }
    }

    private var sheet: some View {
        LinearGradient(colors: [Color(hex: 0xF7F2E6), Color(hex: 0xE9E2D0)], startPoint: .top, endPoint: .bottom)
            .overlay { LinearGradient(colors: [.white.opacity(0.55), .clear], startPoint: .topLeading, endPoint: .center) }
            .overlay { Grain() }
    }

    private var film: some View {
        LinearGradient(colors: [Color(hex: 0x4A3323), Color(hex: 0x2C1D14)], startPoint: .top, endPoint: .bottom)
            .overlay(alignment: .top) { perforations.padding(.top, 3) }
            .overlay(alignment: .bottom) { perforations.padding(.bottom, 3) }
    }

    private var perforations: some View {
        Canvas { context, size in
            for x in stride(from: 3.0, to: size.width, by: 7) {
                context.fill(Path(roundedRect: CGRect(x: x, y: 0, width: 3.5, height: 3), cornerRadius: 0.8), with: .color(.black.opacity(0.6)))
            }
        }
        .frame(height: 3)
    }
}
