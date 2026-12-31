import SwiftUI

/// Shown when there is nothing on the table.
struct EmptyTable: View {
    @Environment(Darkroom.self) private var room
    @Binding var sheet: Sheet?

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            if let p = room.progress {
                ProgressView().tint(.ink)
                Text(p).font(.system(size: 14)).foregroundStyle(Color.mute)
            } else {
                door
                if let problem = room.problem {
                    Text(problem).font(.system(size: 13)).foregroundStyle(Color.mute).multilineTextAlignment(.center)
                }
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The box of the film that was used last.
    private var door: some View {
        Button { sheet = .loadFilm } label: {
            VStack(spacing: 6) {
                Carton(film: FilmCatalog.shared.film(room.settings.lastFilm).box).scaleEffect(0.62)
                    .frame(width: 200, height: 150).allowsHitTesting(false).accessibilityHidden(true)
                Text("装一卷").font(.system(size: 18, weight: .bold))
            }
            .padding(EdgeInsets(top: 14, leading: 0, bottom: 20, trailing: 0))
            .frame(maxWidth: .infinity)
            .background { Grain().clipShape(RoundedRectangle(cornerRadius: 10)) }
        }
        .buttonStyle(KeyStyle(radius: 10))
        .frame(width: 248)
    }
}
