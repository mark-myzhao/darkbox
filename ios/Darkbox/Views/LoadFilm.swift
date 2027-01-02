import SwiftUI

/// Choosing the film for a new roll, one box at a time. It cannot be changed afterwards, like real film.
struct LoadFilmSheet: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// Photos that are put on the chosen film, or scans of it.
    var importPictures: (_ kind: Roll.Kind, _ choice: FilmChoice) -> Void
    @State private var isImportMenuOpen = false
    /// The box in the middle. Set once the shelf is there, because it does not scroll before that.
    @State private var box: String?
    private let firstBox: String
    @State private var push: Int
    /// What was chosen last. Films that do not come in it are loaded as 135, and the choice stays for the next one.
    @State private var wantedFormat = FilmFormat.f135
    private let boxes = FilmCatalog.shared.boxes
    private nonisolated static let spacing = 26.0
    private nonisolated static let neighbourScale = 0.56
    /// From the middle of the chosen box to that of the next, on every width of screen. It leaves a gap of 22 points between
    /// 135 boxes, also halfway, because one grows as much as the other shrinks.
    private nonisolated static let neighbourDistance = 256.0

    init(last: String, importPictures: @escaping (_ kind: Roll.Kind, _ choice: FilmChoice) -> Void) {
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
                Text(tr("装卷")).font(.system(size: 17, weight: .bold))
                Spacer()
                Segments(options: FilmFormat.allCases.map { ($0, $0.rawValue) },
                         selection: Binding { format(of: film) } set: { wantedFormat = $0 },
                         unavailable: Set(FilmFormat.allCases).subtracting(film.formats))
                    .frame(width: 128)
                    .accessibilityElement(children: .contain).accessibilityLabel(tr("画幅"))
                RoundKey(icon: "xmark", label: tr("关闭"), size: 32) { dismiss() }
            }
            .padding(.leading, 20).padding(.trailing, 8)
            HStack(spacing: 0) {
                ForEach(FilmStock.Use.allCases, id: \.self) { use in
                    UseTab(use: use, mark: film.use == use ? Sleeve.color(film.id) : nil) {
                        if let first = boxes.first(where: { $0.use == use }) {
                            show(first)
                            AccessibilityNotification.Announcement(first.name).post()
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            shelf
            ticks.padding(.bottom, 22)
            HStack(spacing: 8) {
                Button(tr("导入")) { isImportMenuOpen.toggle() }
                    .buttonStyle(PrimaryStyle(isFilled: false, isOpen: isImportMenuOpen))
                    .accessibilityValue(isImportMenuOpen ? tr("已展开") : tr("已收起"))
                    .overlay(alignment: .bottom) {
                        if isImportMenuOpen {
                            importMenu.padding(.bottom, PrimaryStyle.height + 8).transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(reducesMotion ? nil : .snappy(duration: 0.2), value: isImportMenuOpen)
                Button(tr("去拍")) {
                    room.loadCamera(film: film.id, format: format(of: film))
                    dismiss()
                }
                .buttonStyle(PrimaryStyle())
                .allowsHitTesting(!isImportMenuOpen)
            }
            .padding(.horizontal, 20)
            .background {
                // Reaches over the whole sheet, where a tap closes the menu.
                if isImportMenuOpen {
                    Color.clear.frame(width: 2000, height: 2000).contentShape(Rectangle()).onTapGesture { isImportMenuOpen = false }
                }
            }
            .zIndex(1)
        }
        .padding(.top, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Color.ink)
        .background { SheetPaper() }
        .dynamicTypeSize(.large)        // it is as full as a box
        .presentationDetents([.height(480)])
        .presentationCornerRadius(20)
        .sensoryFeedback(.selection, trigger: box)
    }

    private var importMenu: some View {
        let shape = RoundedRectangle(cornerRadius: 12), choice = FilmChoice(film: film.id, format: format(of: film))
        return VStack(spacing: 0) {
            importRow(tr("照片"), icon: "photo") { importPictures(.imported, choice) }
            importRow(tr("底片"), icon: "film") { importPictures(film.isNegative ? .negative : .reversal, choice) }
        }
        .background(Color.card, in: shape)
        .overlay(shape.strokeBorder(Color.edge, lineWidth: 1))
        .compositingGroup()
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
    }

    private func importRow(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium)).frame(width: 22)
                Text(title).font(.system(size: 14, weight: .bold))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18).frame(height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Turns the box to its other format, if there is one.
    private func turn(_ film: FilmStock) {
        guard let other = film.formats.first(where: { $0 != format(of: film) }) else { return }
        withAnimation(.snappy) { wantedFormat = other }
    }

    private func show(_ film: FilmStock) { withAnimation(.snappy) { box = film.id } }

    private var shelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Self.spacing) {
                ForEach(boxes) { film in
                    Carton(film: film, format: format(of: film), push: film.push == nil ? nil : $push,
                           turn: film.formats.count > 1 ? { turn(film) } : nil)
                    .frame(height: Carton.height, alignment: .bottom)       // all stand on the same line
                    .containerRelativeFrame(.horizontal)
                    .overlay {
                        if film.id != box { Color.clear.contentShape(Rectangle()).onTapGesture { show(film) } }
                    }
                    .visualEffect { content, box in
                        // The neighbours stand further back on the same ground. This runs in the same frame as the scrolling.
                        let place = Self.place(of: box), distance = abs(place)
                        return content.scaleEffect(1 - (1 - Self.neighbourScale) * distance, anchor: .bottom).opacity(1 - 0.45 * distance)
                            .offset(x: (Self.neighbourDistance - box.size.width - Self.spacing) * place)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(film.name)
                    .accessibilityHidden(film.id != (box ?? firstBox))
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

    /// Where a box is on the shelf: 0 in the middle, -1 and 1 where its neighbours rest and beyond.
    /// It follows the finger, so the look of a box never jumps.
    private nonisolated static func place(of box: GeometryProxy) -> Double {
        guard let shelf = box.bounds(of: .scrollView(axis: .horizontal)) else { return 0 }
        return max(-1, min(1, (box.size.width / 2 - shelf.midX) / (box.size.width + spacing)))
    }

    /// One tick per film, with a gap between kinds. The current one is long.
    /// For VoiceOver they are one control, which changes the film like a slider.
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
        .padding(.vertical, 16)     // easier to find by touch
        .accessibilityElement()
        .accessibilityLabel(tr("胶片"))
        .accessibilityValue(film.name)
        .accessibilityAdjustableAction { direction in
            guard let i = boxes.firstIndex(where: { $0.id == film.box.id }) else { return }
            let next = direction == .increment ? i + 1 : i - 1
            if boxes.indices.contains(next) { show(boxes[next]) }
        }
        .padding(.vertical, -16)
    }
}

/// A kind of film to jump to.
private struct UseTab: View {
    var use: FilmStock.Use
    /// The colour of the chosen film, if it is of this kind.
    var mark: Color?
    var action: () -> Void

    var body: some View {
        let isOn = mark != nil
        Button(action: action) {
            Text(use.title).font(.system(size: 16, weight: isOn ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(isOn ? Color.ink : .mute)
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { if let mark { FilmMark(color: mark).padding(.bottom, 5) } }
                .padding(.horizontal, 11)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.18), value: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private extension FilmStock.Use {
    var title: String {
        switch self {
        case .everyday: tr("日常")
        case .portrait: tr("人像")
        case .landscape: tr("风景")
        case .cinema: tr("电影")
        }
    }
}
