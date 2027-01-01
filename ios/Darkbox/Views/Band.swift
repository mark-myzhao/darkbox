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
            ApertureMark()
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

/// The mark of the app, printed on the band: a disc with an aperture of six blades left out.
private struct ApertureMark: View {
    private static let size = 32.0

    var body: some View {
        Canvas { context, _ in
            let middle = Self.size / 2
            func point(_ radius: Double, _ degrees: Double) -> CGPoint {
                let angle = Angle.degrees(degrees).radians
                return CGPoint(x: middle + radius * cos(angle), y: middle + radius * sin(angle))
            }
            func circle(_ radius: Double) -> Path {
                Path(ellipseIn: CGRect(x: middle - radius, y: middle - radius, width: 2 * radius, height: 2 * radius))
            }
            context.fill(circle(15.5), with: .color(.filmBlack))
            context.blendMode = .destinationOut
            context.stroke(circle(11.6), with: .color(.black), lineWidth: 1.3)
            let corners = stride(from: -90.0, to: 270, by: 60)
            context.fill(Path { $0.addLines(corners.map { point(5, $0) }) }, with: .color(.black))
            let blades = Path { path in
                for corner in corners { path.addLines([point(5, corner), point(10.2, corner + 54.5)]) }
            }
            context.stroke(blades, with: .color(.black), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
        }
        .frame(width: Self.size, height: Self.size)
        .shadow(color: .white.opacity(0.22), radius: 0, y: 0.6)
        .accessibilityElement()
        .accessibilityLabel(tr("暗盒"))
    }
}
