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
    @State private var format = FilmFormat.f135
    private let boxes = FilmCatalog.shared.boxes

    init(last: String, importPictures: @escaping () -> Void) {
        let push = FilmCatalog.shared.film(last).push
        firstBox = push == nil ? last : FilmStock.pushes[0]
        _push = State(initialValue: push ?? 0)
        self.importPictures = importPictures
    }

    private var film: FilmStock {
        let film = FilmCatalog.shared.film(box ?? firstBox)
        return film.push == nil ? film : FilmCatalog.shared.film(FilmStock.pushes[push])
    }

    private var use: Binding<FilmStock.Use> {
        Binding { film.use } set: { use in withAnimation { box = boxes.first { $0.use == use }?.id } }
    }

    var body: some View {
        VStack(spacing: 22) {
            HStack {
                Text("装一卷").font(.system(size: 20, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }
            .padding(.leading, 20).padding(.trailing, 8)
            Segments(options: [(.everyday, "日常"), (.portrait, "人像"), (.landscape, "风景"), (.cinema, "电影")], selection: use)
                .padding(.horizontal, 20)
            shelf
            HStack(spacing: 12) {
                Button("导入照片") {
                    room.settings.lastFilm = film.id
                    importPictures()
                }
                .buttonStyle(PrimaryStyle(isFilled: false))
                Button("去拍") {
                    room.loadCamera(film: film.id, format: format)
                    dismiss()
                }
                .buttonStyle(PrimaryStyle())
            }
            .padding(.horizontal, 20)
        }
        .padding(.top, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Color.ink)
        .background(Color.paper)
        .presentationDetents([.height(530)])
        .sensoryFeedback(.selection, trigger: box)
    }

    private var shelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(boxes) { film in
                    LargeFilmBox(film: film, push: $push, format: $format)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .safeAreaPadding(.horizontal, 56)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: $box, anchor: .center)
        .task { box = firstBox }
        .frame(height: 262)
    }
}

/// A film box as it stands on the shelf, with its settings printed on it.
private struct LargeFilmBox: View {
    var film: FilmStock
    @Binding var push: Int
    @Binding var format: FilmFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(film.brand).font(.latin(14, heavy: true)).opacity(0.7)
                Text(film.short).font(.box(38, extra: true)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer()
                if film.push != nil {
                    HStack(spacing: 6) {
                        option("正常", isOn: push == 0) { push = 0 }
                        option("+1", isOn: push == 1) { push = 1 }
                        option("+2", isOn: push == 2) { push = 2 }
                    }
                    .foregroundStyle(Color.filmBlack)
                    .accessibilityLabel("增感")
                } else {
                    Text(film.isNegative ? "负片" : "反转片").font(.system(size: 14, weight: .semibold))
                }
            }
            .padding(16)
            HStack(spacing: 6) {
                option("135 · 36", isOn: format == .f135) { format = .f135 }
                option("120 · 12", isOn: format == .f120) { format = .f120 }
            }
            .foregroundStyle(Sleeve.color(film.id))
            .padding(12)
            .background(Color.filmBlack)
        }
        .frame(maxWidth: .infinity, maxHeight: 250, alignment: .leading)
        .foregroundStyle(Color.filmBlack)
        .background(Sleeve.color(film.id))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.filmBlack, lineWidth: 2))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(film.name)
    }

    /// Drawn in the current foreground colour; the chosen one is filled with it.
    private func option(_ title: String, isOn: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            ZStack {
                RoundedRectangle(cornerRadius: 3).strokeBorder(lineWidth: 1.5)
                if isOn { RoundedRectangle(cornerRadius: 3) }
                Text(title).font(.latin(15, heavy: true)).blendMode(isOn ? .destinationOut : .normal)
            }
            .compositingGroup()
            .frame(maxWidth: .infinity).frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
