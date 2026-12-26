import SwiftUI

struct FilmLook: View {
    @Environment(Darkroom.self) private var room
    private let catalog = FilmCatalog.shared

    var body: some View {
        if let sim = room.frame?.simulation {
            let film = catalog.film(sim.film)
            VStack(spacing: 16) {
                if room.isLocked {
                    FilmBox(film: film, paper: catalog.paper(sim.paper), format: room.roll?.format ?? .f135, locked: true)
                        .padding(.horizontal, 16)
                } else {
                    wall(sim)
                    if film.isNegative { papers(sim).padding(.horizontal, 16) }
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
                LazyHStack(spacing: 0) {
                    ForEach(catalog.films) { film in
                        FilmTile(film: film, picture: room.previews.films[film.id], selected: film.id == sim.film) { room.setFilm(film.id) }
                            .id(film.id)
                    }
                }
                .overlay(Rectangle().strokeBorder(Color.ink, lineWidth: 2))
                .padding(.horizontal, 16)
            }
            .frame(height: 104)
            .onAppear { proxy.scrollTo(sim.film, anchor: .center) }
        }
    }

    private func papers(_ sim: Simulation) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("相纸").font(.system(size: 15, weight: .medium)).frame(width: 46, height: 40, alignment: .leading)
            PaperKeys(selection: sim.paper) { room.setPaper($0) }
        }
    }
}

struct PaperKeys: View {
    var selection: String
    var choose: (String) -> Void
    var body: some View {
        let papers = FilmCatalog.shared.papers, perRow = 4
        VStack(spacing: 7) {
            ForEach(Array(stride(from: 0, to: papers.count, by: perRow)), id: \.self) { start in
                HStack(spacing: 6) {
                    ForEach(papers[start..<min(start + perRow, papers.count)]) { key($0) }
                }
            }
        }
    }

    private func key(_ paper: PrintPaper) -> some View {
        Button { choose(paper.id) } label: { Text(paper.short).font(.box(14)).lineLimit(1) }
            .buttonStyle(KeyStyle(selected: selection == paper.id, height: 38))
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
                    Rectangle().fill(Sleeve.color(film.id)).frame(width: 6)
                    Text(film.short).font(.box(13)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .frame(width: 112, height: 28)
                .foregroundStyle(selected ? Color.filmBlack : Color.ink)
                .background(selected ? Sleeve.color(film.id) : Color.card)
                .overlay(alignment: .top) { Rectangle().fill(Color.ink).frame(height: 2) }
            }
            .overlay(alignment: .trailing) { Rectangle().fill(Color.ink).frame(width: 2) }
            .overlay { if selected { Rectangle().strokeBorder(Sleeve.color(film.id), lineWidth: 4) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(film.name + (film.isNegative ? "" : "，反转片"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
