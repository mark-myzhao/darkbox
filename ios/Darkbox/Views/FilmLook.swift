import SwiftUI

struct FilmLook: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.isShortScreen) private var isShortScreen
    private let catalog = FilmCatalog.shared

    var body: some View {
        if let sim = room.frame?.simulation {
            let film = catalog.film(sim.film)
            VStack(spacing: 2) {
                Group {
                    if room.isLocked {
                        FilmBox(film: film, format: room.roll?.format ?? .f135).padding(.horizontal, 16)
                    } else {
                        wall(sim)
                    }
                }
                .frame(height: isShortScreen ? 96 : 110)
                .padding(.bottom, 2)
                if film.isNegative { PaperRow(selection: sim.paper) { room.setPaper($0) } }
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
            .onAppear { proxy.scrollTo(sim.film, anchor: .center) }
        }
    }
}

/// All papers on one line. The chosen one has a ring.
struct PaperRow: View {
    var selection: String
    var choose: (String) -> Void

    var body: some View {
        LabeledRow(title: "相纸") {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(FilmCatalog.shared.papers) { key($0) }
                    }
                    .padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 16))        // room for the ring
                }
                .onChange(of: selection, initial: true) { proxy.scrollTo(selection) }        // a new film brings its own paper
            }
        }
        .padding(.leading, 16)
        .frame(height: 40)
    }

    private func key(_ paper: PrintPaper) -> some View {
        Button { choose(paper.id) } label: { Text(paper.short).font(.box(14)).padding(.horizontal, 11) }
            .buttonStyle(KeyStyle(height: 32))
            .overlay { ChoiceRing(isOn: selection == paper.id, radius: 7) }
            .accessibilityLabel(paper.name)
            .accessibilityAddTraits(selection == paper.id ? .isSelected : [])
    }
}

struct FilmTile: View {
    @Environment(\.isShortScreen) private var isShortScreen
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
                .frame(width: 112, height: isShortScreen ? 58 : 72).clipped()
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
