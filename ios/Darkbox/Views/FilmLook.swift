import SwiftUI

/// Film, paper and exposure of a photo. Paper and exposure are two keys that say what is set.
/// Tapping one opens its tray in place of the films.
struct FilmLook: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var openTray: Tray?
    private let catalog = FilmCatalog.shared

    private enum Tray { case paper, exposure }
    /// Out from under the keys, and back.
    private static let drawer = AnyTransition.offset(y: -26).combined(with: .opacity)

    var body: some View {
        if let sim = room.frame?.simulation {
            let film = catalog.film(sim.film)
            // Reversal film needs no paper.
            let tray = openTray == .paper && !film.isNegative ? nil : openTray
            VStack(spacing: 8) {
                RowOrColumn(spacing: 8) {
                    if film.isNegative {
                        TrayKey(title: tr("相纸"), value: catalog.paper(sim.paper).short, isOpen: tray == .paper) {
                            openTray = tray == .paper ? nil : .paper
                        }
                    }
                    TrayKey(title: tr("曝光"), value: exposureText(sim.exposure), isOpen: tray == .exposure) {
                        openTray = tray == .exposure ? nil : .exposure
                    }
                }
                .padding(.horizontal, 16)
                ZStack(alignment: .top) {       // while one tray goes back, the next comes out
                    switch tray {
                    case .paper:
                        PaperSheets(selection: sim.paper) { room.setPaper($0) }
                            .padding(10).sunken(RoundedRectangle(cornerRadius: 10)).padding(.horizontal, 16)
                            .transition(Self.drawer)
                    case .exposure:
                        ScaleSlider(title: tr("曝光"), isBare: true, value: exposure, range: Simulation.exposures, step: 0.1,
                                    neutral: sim.neutralExposure, format: exposureText) { room.finishEdit() }
                            .padding(16).sunken(RoundedRectangle(cornerRadius: 10)).padding(.horizontal, 16)
                            .transition(Self.drawer)
                    case nil:
                        if room.isLocked {
                            FilmTray(film: film, format: room.roll?.format ?? .f135).padding(.horizontal, 16)
                        } else {
                            wall(sim)
                        }
                    }
                }
            }
            .animation(reducesMotion ? nil : .smooth(duration: 0.34), value: tray)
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
        let shape = RoundedRectangle(cornerRadius: 8)
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).scaledFont(13) { .system(size: $0, weight: .medium) }.foregroundStyle(Color.mute).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text(value).scaledFont(13) { .latin($0, heavy: true) }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 7).frame(minHeight: 26)
                    .sunken(RoundedRectangle(cornerRadius: 5))
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.mute)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
            .background { if isOpen { Color.clear.sunken(shape) } else { shape.fill(LinearGradient.key).raised(shape) } }
            .tallerTouchArea(2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value + (isOpen ? tr("，已展开") : tr("，已收起")))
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
                    Text(film.short).scaledFont(13) { .box($0) }.lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .frame(width: 112, height: 28)
                .foregroundStyle(Color.ink)
                .background(Color.card)
            }
            .smallPrint(isOn: selected)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)       // a tile cannot grow
        }
        .buttonStyle(.plain)
        .accessibilityLabel(film.name + (film.isNegative ? "" : tr("，反转片")))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
