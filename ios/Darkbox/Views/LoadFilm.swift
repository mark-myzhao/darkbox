import SwiftUI

/// Choosing the film for a new roll, one box at a time. It cannot be changed after shooting, like real film.
struct LoadFilmSheet: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.dismiss) private var dismiss
    var importPictures: () -> Void
    /// The box in the middle. Set once the shelf is there, because it does not scroll before that.
    @State private var box: String?
    private let firstBox: String
    @State private var push: Int
    /// What was chosen last. Films that do not come in it are loaded as 135, and the choice stays for the next one.
    @State private var wantedFormat = FilmFormat.f135
    private let boxes = FilmCatalog.shared.boxes

    init(last: String, importPictures: @escaping () -> Void) {
        let film = FilmCatalog.shared.film(last)
        firstBox = film.box.id
        _push = State(initialValue: film.push ?? 0)
        self.importPictures = importPictures
    }

    private var film: FilmStock {
        let film = FilmCatalog.shared.film(box ?? firstBox)
        return film.push == nil ? film : FilmCatalog.shared.film(FilmStock.pushes[push])
    }

    private func format(of film: FilmStock) -> FilmFormat { film.format(wanted: wantedFormat) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("装卷").font(.system(size: 17, weight: .bold))
                Spacer()
                Segments(options: FilmFormat.allCases.map { ($0, $0.rawValue) },
                         selection: Binding { format(of: film) } set: { wantedFormat = $0 },
                         unavailable: Set(FilmFormat.allCases).subtracting(film.formats))
                    .frame(width: 128)
                    .accessibilityElement(children: .contain).accessibilityLabel("画幅")
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.mute)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }
            .padding(.leading, 20).padding(.trailing, 8)
            HStack(spacing: 0) {
                ForEach(FilmStock.Use.allCases, id: \.self) { use in
                    UnderlinedTab(title: use.title, isOn: film.use == use) {
                        if let first = boxes.first(where: { $0.use == use }) { show(first) }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 7)
            shelf
            ticks.padding(.bottom, 22)
            HStack(spacing: 12) {
                Button("导入照片") {
                    room.settings.lastFilm = film.id
                    importPictures()
                }
                .buttonStyle(PrimaryStyle(isFilled: false))
                Button("去拍") {
                    room.loadCamera(film: film.id, format: format(of: film))
                    dismiss()
                }
                .buttonStyle(PrimaryStyle())
            }
            .padding(.horizontal, 20)
        }
        .padding(.top, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Color.ink)
        .background { SheetPaper() }
        .presentationDetents([.height(480)])
        .presentationCornerRadius(20)
        .sensoryFeedback(.selection, trigger: box)
    }

    /// Turns the box to its other format, if there is one.
    private func turn(_ film: FilmStock) {
        guard let other = film.formats.first(where: { $0 != format(of: film) }) else { return }
        withAnimation(.snappy) { wantedFormat = other }
    }

    private func show(_ film: FilmStock) { withAnimation(.snappy) { box = film.id } }

    private var shelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 26) {
                ForEach(boxes) { film in
                    Carton(film: film, format: format(of: film), push: film.push == nil ? nil : $push,
                           turn: film.formats.count > 1 ? { turn(film) } : nil)
                    .containerRelativeFrame(.horizontal)
                    .overlay {
                        if film.id != box { Color.clear.contentShape(Rectangle()).onTapGesture { show(film) } }
                    }
                    .scrollTransition { content, phase in
                        content.scaleEffect(phase.isIdentity ? 1 : 0.94).opacity(phase.isIdentity ? 1 : 0.8)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(film.name)
                }
            }
            .scrollTargetLayout()
            .frame(maxHeight: .infinity)
        }
        .scrollClipDisabled()
        .safeAreaPadding(.horizontal, 45)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: $box, anchor: .center)
        .task { box = firstBox }
        .frame(height: Carton.height + 64)
    }

    /// One tick per film, with a gap between kinds. The current one is long.
    private var ticks: some View {
        HStack(alignment: .bottom, spacing: 16) {
            ForEach(FilmStock.Use.allCases, id: \.self) { use in
                HStack(alignment: .bottom, spacing: 7) {
                    ForEach(boxes.filter { $0.use == use }) { film in
                        let on = film.id == (box ?? firstBox)
                        Capsule().fill(on ? Color.ink : Color.mute.opacity(0.45)).frame(width: on ? 2 : 1.5, height: on ? 12 : 6)
                    }
                }
            }
        }
        .frame(height: 12, alignment: .bottom)
        .animation(.easeOut(duration: 0.15), value: box)
        .accessibilityHidden(true)
    }
}

private extension FilmStock.Use {
    var title: String {
        switch self {
        case .everyday: "日常"
        case .portrait: "人像"
        case .landscape: "风景"
        case .cinema: "电影"
        }
    }
}
