import SwiftUI

struct FilmLook: View {
    @Environment(Darkroom.self) private var room
    @State private var showsPapers = false
    private let catalog = FilmCatalog.shared

    var body: some View {
        if let sim = room.frame?.simulation {
            let film = catalog.film(sim.film)
            VStack(spacing: 16) {
                if room.isLocked {
                    FilmBox(film: film, format: room.roll?.format ?? .f135).padding(.horizontal, 16)
                } else {
                    wall(sim)
                }
                if film.isNegative {
                    VStack(spacing: 8) {
                        Fold(title: "相纸", open: $showsPapers)
                        if showsPapers { PaperKeys(selection: sim.paper) { room.setPaper($0) } }
                    }
                    .padding(.horizontal, 16)
                }
                ScaleSlider(title: "曝光", value: exposure, range: -2...1.5, step: 0.1, neutral: Simulation.defaultExposure,
                            format: { ($0 > 0.001 ? "+" : "") + String(format: "%.1f", $0) }) { room.finishEdit() }
                    .padding(.horizontal, 16)
            }
        }
    }

    private var exposure: Binding<Double> {
        Binding { room.frame?.simulation?.exposure ?? 0 } set: { v in room.edit { $0.simulation?.exposure = v } }
    }

    private func wall(_ sim: Simulation) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 9) {
                    ForEach(catalog.films) { film in
                        FilmTile(film: film, picture: room.previews.films[film.id], selected: film.id == sim.film) { room.setFilm(film.id) }
                            .id(film.id)
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 112)
            .onAppear { proxy.scrollTo(sim.film, anchor: .center) }
        }
    }
}

struct PaperKeys: View {
    var selection: String
    var choose: (String) -> Void
    var body: some View {
        let papers = FilmCatalog.shared.papers, perRow = 4
        VStack(spacing: 11) {
            ForEach(Array(stride(from: 0, to: papers.count, by: perRow)), id: \.self) { start in
                HStack(spacing: 9) {
                    ForEach(papers[start..<min(start + perRow, papers.count)]) { key($0) }
                }
            }
        }
    }

    private func key(_ paper: PrintPaper) -> some View {
        Button { choose(paper.id) } label: { Text(paper.short).font(.box(14)).lineLimit(1) }
            .buttonStyle(KeyStyle(height: 40))
            .overlay { ChoiceRing(isOn: selection == paper.id, radius: 7) }
            .accessibilityLabel(paper.name)
            .accessibilityAddTraits(selection == paper.id ? .isSelected : [])
    }
}

struct FilmTile: View {
    var film: FilmStock
    var picture: CGImage?
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Group {
                    if let picture { Image(decorative: picture, scale: 2).resizable().scaledToFill() } else { Rectangle().fill(Color.rule) }
                }
                .frame(width: 112, height: 72).clipped()
                HStack(spacing: 7) {
                    Rectangle().fill(Sleeve.color(film.id)).frame(width: 4)
                    Text(film.short).font(.box(13)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .frame(width: 112, height: 28)
                .foregroundStyle(Color.ink)
                .background(Color.card)
            }
            .smallPrint(isOn: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(film.name + (film.isNegative ? "" : "，反转片"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
