import SwiftUI

/// The film strip, pulled out of its canister.
struct StripView: View {
    @Environment(Darkroom.self) private var room
    @Binding var sheet: Sheet?
    var importMore: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button { sheet = .rolls } label: { Canister(roll: room.roll) }
                .buttonStyle(.plain)
                .disabled(room.isBusy)
                .zIndex(1)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 6) {
                        if room.isShooting, let r = room.roll {
                            ForEach(Array(r.shots.enumerated()), id: \.element) { i, shot in LatentFrame(number: i + 1).id(shot) }
                        } else {
                            ForEach(room.strip) { f in FrameThumb(frame: f).id(f.id) }
                            if room.frame != nil, !room.isLocked { addButton }
                        }
                    }
                    .padding(.horizontal, 10)
                }
                .onChange(of: room.frameID, initial: true) { withAnimation { proxy.scrollTo(room.frameID, anchor: .center) } }
                .onChange(of: room.roll?.shots.last) {
                    if let shot = room.roll?.shots.last { withAnimation { proxy.scrollTo(shot, anchor: .trailing) } }
                }
            }
        }
        .frame(height: 76)
        .background(Color.filmBlack)
        .overlay(alignment: .top) { Sprockets().padding(.top, 4) }
        .overlay(alignment: .bottom) { Sprockets().padding(.bottom, 4) }
    }

    private var addButton: some View {
        Button(action: importMore) {
            Image(systemName: "plus").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                .frame(width: 60, height: 42)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(room.isBusy)
        .accessibilityLabel("添加图片")
    }
}

struct Sprockets: View {
    var body: some View {
        Canvas { c, size in
            for x in stride(from: 62.0, to: size.width, by: 15) {
                c.fill(Path(roundedRect: CGRect(x: x, y: 0, width: 8, height: 6), cornerRadius: 1.5), with: .color(.table))
            }
        }
        .frame(height: 6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Canister: View {
    var roll: Roll?
    private var color: Color {
        guard let roll else { return .cream }
        return roll.kind == .negative ? Sleeve.yellow : roll.film.map(Sleeve.color) ?? .cream
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(roll?.name ?? "新卷").font(.system(size: 11, weight: .bold)).lineLimit(2).multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .heavy))
        }
        .foregroundStyle(Color.filmBlack)
        .padding(.horizontal, 3)
        .frame(width: 54, height: 72)
        .background {
            LinearGradient(stops: [.init(color: .black.opacity(0.28), location: 0), .init(color: .white.opacity(0.35), location: 0.3),
                                   .init(color: .clear, location: 0.55), .init(color: .black.opacity(0.3), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .background(color)
        }
        .overlay(alignment: .top) { cap }
        .overlay(alignment: .bottom) { cap }
        .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4))
        .shadow(color: .black.opacity(0.7), radius: 4, x: 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("当前这一卷：\(roll?.name ?? "没有")。换一卷或装新卷")
        .accessibilityAddTraits(.isButton)
    }

    private var cap: some View {
        LinearGradient(colors: [Color(hex: 0x77756C), Color(hex: 0xE4E1D6), Color(hex: 0x8A887E)], startPoint: .leading, endPoint: .trailing)
            .frame(height: 6)
            .overlay(Rectangle().fill(.black.opacity(0.5)).frame(height: 1), alignment: .bottom)
    }
}

struct FrameThumb: View {
    @Environment(Darkroom.self) private var room
    var frame: Frame

    var body: some View {
        let on = room.frameID == frame.id
        Button { room.select(frame) } label: {
            HStack(spacing: 6) {
                Text("▸\(room.number(of: frame))").font(.latin(10, heavy: true)).foregroundStyle(Sleeve.yellow)
                Group {
                    if let t = room.previews.thumbnails[frame.id] {
                        Image(decorative: t, scale: 3).resizable().scaledToFit()
                    } else {
                        Rectangle().fill(.white.opacity(0.08)).aspectRatio(1.5, contentMode: .fit)
                    }
                }
                .frame(height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white, lineWidth: on ? 2.5 : 0).padding(-2))
                .opacity(on ? 1 : 0.72)
            }
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("第 \(room.number(of: frame)) 张")
        .accessibilityAddTraits(on ? .isSelected : [])
        .onAppear { if room.previews.thumbnails[frame.id] == nil { room.previews.refreshThumbnail(of: frame) } }
    }
}

/// Exposed but not developed: there is nothing to see yet.
struct LatentFrame: View {
    var number: Int
    var body: some View {
        HStack(spacing: 3) {
            Text("▸\(number)").font(.latin(10, heavy: true)).foregroundStyle(Sleeve.yellow)
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x6E5A50)).frame(width: 58, height: 42)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第 \(number) 张，还没冲扫")
    }
}
