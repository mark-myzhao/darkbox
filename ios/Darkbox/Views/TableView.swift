import SwiftUI

/// The light table: tools, the picture, and the developing line under it.
struct TableView: View {
    @Environment(Darkroom.self) private var room
    @GestureState private var holdsCompare = false
    @State private var isRemoving = false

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
            ToolButton(icon: "rotate.left", label: "旋转 90°") { room.rotate() }
            Image(systemName: "square.righthalf.filled")
                .font(.system(size: 19, weight: .medium)).frame(width: 44, height: 40)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).updating($holdsCompare) { _, holds, _ in holds = true })
                .onChange(of: holdsCompare) { room.isComparing = holdsCompare }
                .accessibilityLabel(room.workspace == .negative ? "按住看负片" : "按住看原片")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { room.isComparing.toggle() }
            Menu {
                Button("镜像", systemImage: "arrow.left.and.right") { room.flip() }
                if room.workspace == .negative {
                    Button(room.showsWholeScan ? "只看画面" : "显示整张翻拍", systemImage: "viewfinder") {
                        room.showsWholeScan.toggle()
                    }
                }
                Button("全部复原", systemImage: "arrow.counterclockwise") { room.reset() }
                if !room.isLocked {
                    Button(room.workspace == .negative ? "移到数码" : "移到负片", systemImage: "arrow.left.arrow.right") {
                        Task { await room.switchKind() }
                    }
                }
                Button("移除这张", systemImage: "trash", role: .destructive) { isRemoving = true }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 19, weight: .bold)).frame(width: 44, height: 40).contentShape(Rectangle())
            }
            .accessibilityLabel("更多")
            .confirmationDialog(room.isLocked ? "这张照片只存在暗盒里，移除后找不回来。" : "从这一卷里移除？相册里的原图不受影响。",
                                isPresented: $isRemoving, titleVisibility: .visible) {
                Button("移除这张", role: .destructive) { room.removeFrame() }
            }
        }
        .foregroundStyle(Color.ink)
        .offset(x: 8)       // the icons stand at the edge of the screen, not their wide touch areas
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
                        .accessibilityLabel("当前画面，点一下看大图")
                        .accessibilityAddTraits(.isButton)
                } else if room.problem == nil {
                    ProgressView().tint(.ink)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .fullScreenCover(isPresented: Bindable(room).isEnlarged) { LargeView() }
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
            .font(.system(size: 13))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.paper.opacity(0.92), in: RoundedRectangle(cornerRadius: 7))
            .padding(.trailing, 44)
            .allowsHitTesting(false)
        }
    }

    /// What to do with the eyedropper.
    private var hint: String? { room.pick.map { $0 == .base ? "点一下片基" : "点一下应该是灰色的地方" } }

    /// Shown with the finished picture, when the negative itself limits how good it can get.
    private var analysisWarning: String? {
        guard room.playback.time >= 0.93, let frame = room.frame, frame.simulation == nil,
              let analysis = frame.analysis else { return nil }
        if !analysis.hasOrangeMask { return "不像彩色负片，结果可能不对" }
        if analysis.clippedRed > 0.12 { return "红通道过曝 \(Int((analysis.clippedRed * 100).rounded()))%" }
        return nil
    }
}

struct ToolButton: View {
    var icon: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(width: 44, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Six chemistry trays with a small print carried from one to the next, and a darkroom timer to start it.
struct DevelopingLine: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.sleeve) private var sleeve
    @Environment(\.isShortScreen) private var isShortScreen
    private let trays: [UInt32] = [0xC9C9C2, 0x8A4A1F, 0xF2A05A, 0x8FCFDB, 0x0E0E0E]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            timer
            VStack(spacing: 2) {
                GeometryReader { g in
                    let inset = 16.0, w = g.size.width - inset * 2, u = Timeline.position(of: room.playback.time)
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.ink).frame(width: w, height: 2.5).offset(x: inset)
                        ForEach(0..<6) { i in
                            RoundedRectangle(cornerRadius: 4).fill(i < 5 ? Color(hex: trays[i]) : sleeve)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.mute, lineWidth: 1))
                                .frame(width: 25, height: 16)
                                .offset(x: inset - 12.5 + w * Double(i) / 5)
                        }
                        ZStack {
                            RoundedRectangle(cornerRadius: 4).fill(LinearGradient.ivory).shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
                            Rectangle().fill(sleeve).padding(EdgeInsets(top: 5, leading: 5, bottom: 11, trailing: 5))
                        }
                        .frame(width: 21, height: 30)
                        .offset(x: inset - 10.5 + w * u)
                    }
                    .frame(height: 44)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { room.playback.scrub(to: Timeline.time(at: ($0.location.x - inset) / w)) })
                }
                .frame(height: 44)
                .accessibilityElement()
                .accessibilityLabel("显影进度")
                .accessibilityValue(Timeline.names[Timeline.stage(at: room.playback.time)])
                .accessibilityAdjustableAction { d in
                    let i = Timeline.stage(at: room.playback.time) + (d == .increment ? 1 : -1)
                    if Timeline.stops.indices.contains(i) { room.playback.scrub(to: Timeline.stops[i]) }
                }
                if !isShortScreen { names }
            }
        }
    }

    private var names: some View {
        GeometryReader { g in
            let inset = 16.0, w = g.size.width - inset * 2, now = Timeline.stage(at: room.playback.time)
            ForEach(0..<6) { i in
                Button { room.playback.scrub(to: Timeline.stops[i]) } label: {
                    Text(Timeline.names[i]).font(.system(size: 12, weight: i == now ? .bold : .medium))
                        .foregroundStyle(i == now ? Color.ink : Color.mute)
                        .fixedSize().frame(width: 48, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(x: inset + w * Double(i) / 5, y: 11)
            }
        }
        .frame(height: 24)
    }

    private var timer: some View {
        let u = Timeline.position(of: room.playback.time)
        return Button { room.togglePlay() } label: {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(hex: 0x2A2823), Color(hex: 0x1C1A16)], startPoint: .top, endPoint: .bottom))
                ForEach(0..<12) { i in
                    Capsule().fill(Double(i) / 12 < u ? sleeve : .white.opacity(0.3))
                        .frame(width: 2, height: 5).offset(y: -19).rotationEffect(.degrees(Double(i) * 30))
                }
                Image(systemName: room.playback.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 14)).foregroundStyle(.white)
            }
            .frame(width: 48, height: 48)
            .raised(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(room.playback.isPlaying ? "暂停" : "播放显影过程")
    }
}
