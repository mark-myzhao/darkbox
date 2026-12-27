import SwiftUI

/// The band on top, printed like the box of the current film.
struct Band: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.sleeve) private var sleeve
    @Environment(\.colorScheme) private var scheme
    @Binding var sheet: Sheet?

    var body: some View {
        HStack(spacing: 14) {
            Text("暗盒").font(.display(30)).foregroundStyle(Color.filmBlack)
            WorkspaceSwitch()
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(mark).font(.box(15, .extraBold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(count).font(.latin(11, heavy: true))
            }
            .foregroundStyle(Color.filmBlack)
            .accessibilityHidden(true)
            Button { sheet = .about } label: {
                Image(systemName: "info.circle").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.filmBlack)
                    .frame(width: 40, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关于")
        }
        .padding(.leading, 16).padding(.trailing, 6)
        .frame(height: 54)
        .background {
            Board(color: sleeve)
                .overlay(.black.opacity(scheme == .dark ? 0.18 : 0))        // the room is dark
                .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.2)).frame(height: 1) }
                .ignoresSafeArea(edges: .top)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
        }
        .zIndex(1)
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
                                RoundedRectangle(cornerRadius: 6).fill(LinearGradient.ivory).shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                                    .matchedGeometryEffect(id: "knob", in: space)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.17).shadow(.inner(color: .black.opacity(0.25), radius: 1.5, y: 1)), in: RoundedRectangle(cornerRadius: 9))
        .sensoryFeedback(.impact(weight: .light), trigger: room.workspace)
        .disabled(room.isBusy)
    }
}
