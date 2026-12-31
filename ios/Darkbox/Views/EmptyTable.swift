import SwiftUI

/// The home screen: shown when there is nothing on the table.
struct EmptyTable: View {
    @Environment(Darkroom.self) private var room
    @Binding var sheet: Sheet?

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            if let p = room.progress {
                ProgressView().tint(.ink)
                Text(p).scaledFont(14) { .system(size: $0) }.foregroundStyle(Color.mute)
            } else {
                door
                if let problem = room.problem {
                    Text(problem).scaledFont(13) { .system(size: $0) }.foregroundStyle(Color.mute).multilineTextAlignment(.center)
                }
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The box of the film that is still in the camera, or else of the one that was used last.
    private var door: some View {
        let unfinished = room.unfinishedRoll
        return Button { if let unfinished { room.open(unfinished) } else { sheet = .loadFilm } } label: {
            VStack(spacing: 6) {
                Carton(film: FilmCatalog.shared.film(unfinished?.film ?? room.settings.lastFilm).box).scaleEffect(0.62)
                    .frame(width: 200, height: 150).allowsHitTesting(false).accessibilityHidden(true)
                Text(title(unfinished)).scaledFont(18) { .system(size: $0, weight: .bold) }.multilineTextAlignment(.center)
            }
            .padding(EdgeInsets(top: 14, leading: 0, bottom: 20, trailing: 0))
            .frame(maxWidth: .infinity)
            .background { Grain().clipShape(RoundedRectangle(cornerRadius: 10)) }
        }
        .buttonStyle(KeyStyle(radius: 10))
        .frame(width: 248)
    }

    private func title(_ unfinished: Roll?) -> String {
        guard let roll = unfinished else { return tr("装一卷") }
        return roll.isFull ? tr("待冲扫") : tr("继续拍 \(roll.shots.count)/\(roll.format.capacity)")
    }
}
