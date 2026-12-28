import SwiftUI

/// Film, paper and exposure of a photo. Paper and exposure are two keys that say what is set.
/// Tapping one opens its tray in place of the films.
struct FilmLook: View {
    @Environment(Darkroom.self) private var room
    @State private var openTray: Tray?
    private let catalog = FilmCatalog.shared

    private enum Tray { case paper, exposure }

    var body: some View {
        if let sim = room.frame?.simulation {
            let film = catalog.film(sim.film)
            // Reversal film needs no paper.
            let tray = openTray == .paper && !film.isNegative ? nil : openTray
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    if film.isNegative {
                        TrayKey(title: "相纸", value: catalog.paper(sim.paper).short, isOpen: tray == .paper) {
                            openTray = tray == .paper ? nil : .paper
                        }
                    }
                    TrayKey(title: "曝光", value: exposureText(sim.exposure), isOpen: tray == .exposure) {
                        openTray = tray == .exposure ? nil : .exposure
                    }
                }
                .padding(.horizontal, 16)
                switch tray {
                case .paper:
                    PaperKeys(selection: sim.paper) { room.setPaper($0) }
                        .padding(8).sunken(RoundedRectangle(cornerRadius: 9)).padding(.horizontal, 16)
                case .exposure:
                    ScaleSlider(title: "曝光", isBare: true, value: exposure, range: -2...1.5, step: 0.1,
                                neutral: Simulation.defaultExposure, format: exposureText) { room.finishEdit() }
                        .padding(16).sunken(RoundedRectangle(cornerRadius: 9)).padding(.horizontal, 16)
                case nil:
                    if room.isLocked {
                        FilmBox(film: film, format: room.roll?.format ?? .f135).padding(.horizontal, 16)
                    } else {
                        wall(sim)
                    }
                }
            }
        }
    }

    private var exposure: Binding<Double> {
        Binding { room.frame?.simulation?.exposure ?? 0 } set: { v in room.edit { $0.simulation?.exposure = v } }
    }

    private func exposureText(_ stops: Double) -> String { (stops > 0.001 ? "+" : "") + String(format: "%.1f", stops) }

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
            .frame(height: 110)
            .onAppear { proxy.scrollTo(sim.film, anchor: .center) }
        }
    }
}

/// Says what is set, and opens the tray to change it.
private struct TrayKey: View {
    var title: String
    var value: String
    var isOpen: Bool
    var action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.mute)
                Text(value).font(.latin(13, heavy: true)).monospacedDigit().lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.mute)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background { if isOpen { Color.clear.sunken(shape) } else { shape.strokeBorder(Color.edge, lineWidth: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value + (isOpen ? "，已展开" : "，已收起"))
    }
}

/// All papers. The chosen one has a ring.
private struct PaperKeys: View {
    var selection: String
    var choose: (String) -> Void
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(FilmCatalog.shared.papers) { paper in
                Button { choose(paper.id) } label: { Text(paper.short).font(.box(14)).lineLimit(1) }
                    .buttonStyle(KeyStyle(height: 38))
                    .overlay { ChoiceRing(isOn: selection == paper.id, radius: 7) }
                    .accessibilityLabel(paper.name)
                    .accessibilityAddTraits(selection == paper.id ? .isSelected : [])
            }
        }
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
