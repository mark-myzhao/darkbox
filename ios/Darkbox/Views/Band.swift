import SwiftUI

/// The band on top: a film box lying on its side.
struct Band: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.sleeve) private var sleeve
    @Binding var sheet: Sheet?

    var body: some View {
        HStack(spacing: 14) {
            Button { sheet = .about } label: {
                Text("暗盒").font(.display(30)).foregroundStyle(Color.filmBlack)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("暗盒，关于")
            WorkspaceSwitch()
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(mark).font(.box(15, extra: true)).lineLimit(1).minimumScaleFactor(0.7)
                Text(count).font(.latin(11, heavy: true))
            }
            .foregroundStyle(Color.filmBlack)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(sleeve)
        .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.16)).frame(height: 5) }
    }

    private var mark: String { room.isShooting ? room.roll?.name ?? "" : room.frame.map(room.label(of:)) ?? "" }
    private var count: String {
        if room.isShooting, let r = room.roll { return "\(r.format.rawValue)-\(r.format.capacity)" }
        return room.frame == nil ? "" : "\(room.strip.count) EXP"
    }
}

struct WorkspaceSwitch: View {
    @Environment(Darkroom.self) private var room
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Workspace.allCases, id: \.self) { w in
                let on = room.workspace == w
                Button { withAnimation(.snappy(duration: 0.2)) { room.setWorkspace(w) } } label: {
                    Text(w == .negative ? "负片" : "数码")
                        .font(.system(size: 14, weight: on ? .bold : .medium))
                        .foregroundStyle(Color.filmBlack.opacity(on ? 1 : 0.62))
                        .frame(width: 50, height: 34)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 4).fill(.white)
                                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.filmBlack, lineWidth: 2))
                                    .matchedGeometryEffect(id: "knob", in: space)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.filmBlack.opacity(0.55), lineWidth: 1.5))
        .sensoryFeedback(.impact(weight: .light), trigger: room.workspace)
        .disabled(room.isBusy)
    }
}
