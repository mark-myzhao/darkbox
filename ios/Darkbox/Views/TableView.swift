import SwiftUI

/// The light table: tools, the picture, and the developing line under it.
struct TableView: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @GestureState private var holdsCompare = false
    /// When the compare key was touched, and what it did before.
    @State private var compareTouch = (start: Date.distantPast, wasComparing: false)
    private static let toolSize: CGFloat = 34

    var body: some View {
        VStack(spacing: 8) {
            picture
                .padding(.horizontal, 36)
                .overlay(alignment: .topTrailing) {
                    ViewThatFits(in: .vertical) {
                        tools
                        Color.clear.frame(width: 0, height: 0)      // while the keyboard leaves no room
                    }
                }
                .overlay(alignment: .topLeading) { status }
            DevelopingLine()
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 6, trailing: 12))
        .background {
            RadialGradient(colors: [.white.opacity(0.5), .clear], center: .center, startRadius: 20, endRadius: 280).blendMode(.softLight)
        }
    }

    private var tools: some View {
        VStack(spacing: 0) {
            RoundKey(icon: "rotate.left", label: tr("旋转 90°"), size: Self.toolSize) { room.rotate() }
            compareKey
            Menu {
                Button(tr("镜像"), systemImage: "arrow.left.and.right") { room.flip() }
                if room.hasNegatives {
                    Button(room.showsWholeScan ? tr("只看画面") : tr("显示整张翻拍"), systemImage: "viewfinder") {
                        room.showsWholeScan.toggle()
                    }
                }
                Button(tr("全部复原"), systemImage: "arrow.counterclockwise") { room.reset() }
                if !room.isLocked {
                    Button(room.hasNegatives ? tr("当作照片") : tr("当作负片"), systemImage: "arrow.left.arrow.right") {
                        Task { await room.switchKind() }
                    }
                }
                Button(tr("删除这张"), systemImage: "trash", role: .destructive) { if let frame = room.frame { room.delete([frame]) } }
            } label: {
                Image(systemName: "ellipsis").roundKeyFace(size: Self.toolSize)
            }
            .accessibilityLabel(tr("更多"))
        }
        .offset(x: 11)       // the keys stand at the edge of the screen, not their wider touch areas
    }

    /// Shows the original while it is held. A tap keeps it until the next tap.
    private var compareKey: some View {
        Image(systemName: "square.righthalf.filled")
            .roundKeyFace(size: Self.toolSize, isOn: room.isComparing)
            .gesture(DragGesture(minimumDistance: 0).updating($holdsCompare) { _, holds, _ in holds = true })
            .onChange(of: holdsCompare) {
                if holdsCompare {
                    compareTouch = (.now, room.isComparing)
                    room.isComparing = true
                } else {
                    room.isComparing = compareTouch.start.timeIntervalSinceNow > -0.3 && !compareTouch.wasComparing
                }
            }
            .accessibilityLabel(room.hasNegatives ? tr("看负片") : tr("看原片"))
            .accessibilityAddTraits(room.isComparing ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { room.isComparing.toggle() }
    }

    private var picture: some View {
        GeometryReader { g in
            ZStack {
                if let job = room.tableJob(), let renderer = room.renderer {
                    let a = job.geometry.screenAspect
                    let w = min(g.size.width, g.size.height * a), size = CGSize(width: w, height: w / a)
                    MetalPicture(job: job, renderer: renderer)
                        .frame(width: size.width, height: size.height)
                        .shadow(color: .black.opacity(0.35), radius: 14, y: 12)
                        .onTapGesture { p in
                            if room.pick != nil {
                                room.pickColour(x: p.x / size.width, y: p.y / size.height)
                            } else {
                                room.enlarge()
                            }
                        }
                        .accessibilityLabel(tr("当前画面，点一下看大图"))
                        .accessibilityAddTraits(.isButton)
                        .id(job.frame.id)
                        .transition(FilmAdvance(distance: g.size.width + 72))
                } else if room.problem == nil {
                    ProgressView().tint(.ink)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .animation(reducesMotion ? nil : .smooth(duration: 0.42), value: room.image == nil ? nil : room.frameID)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { v in
            guard room.pick == nil, abs(v.translation.width) > abs(v.translation.height) * 1.6 else { return }
            room.step(v.translation.width < 0 ? 1 : -1)
        })
    }

    /// A short note over the table, only while there is something to say.
    @ViewBuilder private var status: some View {
        if let note = room.progress ?? room.problem ?? hint ?? analysisWarning {
            HStack(spacing: 8) {
                if room.progress != nil {
                    ProgressView().controlSize(.mini)
                } else if room.problem != nil || hint == nil {
                    Circle().fill(Color.warn).frame(width: 7)
                }
                Text(note)
            }
            .scaledFont(13) { .system(size: $0) }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.paper.opacity(0.92), in: RoundedRectangle(cornerRadius: 7))
            .padding(.trailing, 44)
            .allowsHitTesting(false)
        }
    }

    /// What to do with the eyedropper.
    private var hint: String? { room.pick.map { $0 == .base ? tr("点一下片基") : tr("点一下应该是灰色的地方") } }

    /// Shown with the finished picture, when the negative itself limits how good it can get.
    private var analysisWarning: String? {
        guard room.playback.time >= 0.93, let frame = room.frame, frame.simulation == nil,
              let analysis = frame.analysis else { return nil }
        if !analysis.hasOrangeMask { return tr("不像彩色负片，结果可能不对") }
        if analysis.clippedRed > 0.12 { return tr("红通道过曝 \("\(Int((analysis.clippedRed * 100).rounded()))%")") }
        return nil
    }
}

/// The pictures of a roll follow each other like frames of a film. That of another roll just appears.
private struct FilmAdvance: Transition {
    var distance: Double

    func body(content: Content, phase: TransitionPhase) -> some View { content.modifier(Advance(distance: distance, phase: phase)) }

    /// Asks for the direction only when it moves, because the picture that leaves came from another one.
    private struct Advance: ViewModifier {
        @Environment(Darkroom.self) private var room
        var distance: Double
        var phase: TransitionPhase

        func body(content: Content) -> some View {
            content.offset(x: -phase.value * Double(room.filmDirection) * distance)
                .opacity(phase.isIdentity || room.filmDirection != 0 ? 1 : 0)
                .allowsHitTesting(phase.isIdentity)
                .accessibilityHidden(!phase.isIdentity)
        }
    }
}
