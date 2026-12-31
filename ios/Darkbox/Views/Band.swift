import SwiftUI

/// The band on top, printed like the box of the current film.
struct Band: View {
    static let height: CGFloat = 54
    @Environment(Darkroom.self) private var room
    @Environment(\.sleeve) private var sleeve
    @Environment(\.colorScheme) private var scheme
    @Binding var sheet: Sheet?

    var body: some View {
        HStack(spacing: 10) {
            Text("暗盒").font(.display(30)).foregroundStyle(Color.filmBlack)       // not translated
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(mark).font(.box(15, .extraBold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(count).font(.latin(11, heavy: true))
            }
            .foregroundStyle(Color.filmBlack)
            .accessibilityHidden(true)
            HStack(spacing: 0) {
                if !room.isViewing {
                    key("square.grid.2x2", label: tr("观片台")) { room.startViewing() }.disabled(room.isBusy)
                }
                key("gearshape", label: tr("设置")) { sheet = .settings }
            }
        }
        .padding(.leading, 16).padding(.trailing, 6)
        .frame(height: Self.height)
        .background {
            Board(color: sleeve)
                .overlay(.black.opacity(scheme == .dark ? 0.18 : 0))        // the room is dark
                .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.2)).frame(height: 1) }
                .ignoresSafeArea(edges: .top)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
        }
        .zIndex(1)
    }

    private func key(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(Color.filmBlack)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var mark: String {
        if room.isViewing { return tr("观片台") }
        return room.isShooting ? room.roll?.title ?? "" : room.frame.map(room.label(of:)) ?? ""
    }
    private var count: String {
        if room.isViewing { return "\(room.viewedRolls.reduce(0) { $0 + $1.frames.count }) EXP" }
        if room.isShooting, let r = room.roll { return "\(r.format.rawValue)-\(r.format.capacity)" }
        return room.frame == nil ? "" : "\(room.strip.count) EXP"
    }
}
