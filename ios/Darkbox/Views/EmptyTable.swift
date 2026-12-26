import SwiftUI

/// Shown when there is nothing on the table.
struct EmptyTable: View {
    @Environment(Darkroom.self) private var room
    @Binding var sheet: Sheet?
    var importPictures: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            if let p = room.progress {
                ProgressView().tint(.ink)
                Text(p).font(.system(size: 14)).foregroundStyle(Color.mute)
            } else {
                if room.workspace == .digital {
                    Door(title: "装一卷", action: { sheet = .loadFilm }) {
                        Carton(film: FilmCatalog.shared.film(room.settings.lastFilm).box).scaleEffect(0.62)
                    }
                } else {
                    Door(title: "加入底片", action: importPictures) { NegativeSleeve() }
                }
                if let problem = room.problem {
                    Text(problem).font(.system(size: 13)).foregroundStyle(Color.mute).multilineTextAlignment(.center)
                }
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Door<Art: View>: View {
    var title: String
    var action: () -> Void
    @ViewBuilder var art: Art

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                art.frame(width: 200, height: 150).allowsHitTesting(false).accessibilityHidden(true)
                Text(title).font(.system(size: 18, weight: .bold))
            }
            .padding(EdgeInsets(top: 14, leading: 0, bottom: 20, trailing: 0))
            .frame(maxWidth: .infinity)
            .background { Grain().clipShape(RoundedRectangle(cornerRadius: 10)) }
        }
        .buttonStyle(KeyStyle(radius: 10))
        .frame(width: 248)
    }
}

/// A strip of negatives half pulled out of its glassine sleeve.
struct NegativeSleeve: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            strip.offset(x: 62, y: 52)
            sleeve.offset(x: 6, y: 46)
        }
        .frame(width: 194, height: 150, alignment: .topLeading)
        .rotationEffect(.degrees(-4))
    }

    private var strip: some View {
        HStack(spacing: 3) {
            ForEach(0..<3) { _ in
                LinearGradient(colors: [Color(hex: 0xC8662A), Color(hex: 0xE08A3C), Color(hex: 0xB9551F)],
                               startPoint: .topLeading, endPoint: .bottomTrailing).frame(width: 38, height: 30)
            }
        }
        .padding(.horizontal, 3).padding(.vertical, 10)
        .background(Color(hex: 0x7A3410))
        .overlay(alignment: .top) { holes.padding(.top, 3) }
        .overlay(alignment: .bottom) { holes.padding(.bottom, 3) }
        .shadow(color: .black.opacity(0.4), radius: 5, y: 6)
    }

    private var holes: some View {
        HStack(spacing: 6.5) { ForEach(0..<11) { _ in RoundedRectangle(cornerRadius: 1).fill(Color.board.opacity(0.85)).frame(width: 4.5, height: 4) } }
    }

    private var sleeve: some View {
        LinearGradient(colors: [Color(hex: 0xFFFDF4).opacity(0.93), Color(hex: 0xD6CFBC).opacity(0.92)], startPoint: .top, endPoint: .bottom)
            .overlay { Grain() }
            .overlay(alignment: .topLeading) {
                VStack(spacing: 8) { ForEach(0..<3) { _ in Rectangle().fill(Color(hex: 0x3C2D14).opacity(0.2)).frame(width: 96, height: 1) } }
                    .padding(.leading, 10).padding(.top, 14)
            }
            .frame(width: 132, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .shadow(color: .black.opacity(0.3), radius: 6, y: 7)
    }
}
