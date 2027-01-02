import SwiftUI

/// The film strip, pulled out of its roll. The picture of the roll is a `RollPack` over its start.
struct StripView: View {
    static let height = 60.0
    @Environment(Darkroom.self) private var room
    @Binding var sheet: Sheet?
    var importMore: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// The roll whose film is out of its pack.
    @State private var pulledRoll: UUID?

    var body: some View {
        HStack(spacing: 0) {
            rollKey
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(room.strip) { f in FrameThumb(frame: f).id(f.id) }
                        if room.roll != nil, !room.isCameraRoll { addButton }
                    }
                    .padding(.horizontal, 10)
                }
                .onChange(of: room.frameID, initial: true) { withAnimation { proxy.scrollTo(room.frameID, anchor: .center) } }
            }
            .background(Color.filmBlack)
            .overlay {
                if room.roll?.format != .f120 {         // 120 film has no perforations
                    VStack { Sprockets(); Spacer(); Sprockets() }.padding(.vertical, 3)
                }
            }
            .visualEffect { [isOut = pulledRoll == room.roll?.id] film, place in film.offset(x: isOut ? 0 : -place.size.width) }
            .clipped()
            .contentShape(Rectangle())      // not over the key of the roll while it moves
            .onChange(of: room.roll?.id, initial: true) {
                withAnimation(reducesMotion ? nil : .smooth(duration: 0.6)) { pulledRoll = room.roll?.id }
            }
        }
        .frame(height: Self.height)
    }

    private var rollKey: some View {
        Button { sheet = .rolls } label: { Color.table.frame(width: RollPack.width(for: room.roll)) }
            .buttonStyle(.plain)
            .disabled(room.isBusy)
            .accessibilityLabel(tr("当前这一卷：\(room.roll?.title ?? tr("没有"))。换一卷或装新卷"))
    }

    private var addButton: some View {
        Button(action: importMore) {
            Image(systemName: "plus").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                .frame(width: 51, height: 36)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.cream.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .frame(height: 50)          // easier to hit
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(room.isBusy)
        .accessibilityLabel(tr("添加图片"))
    }
}

struct Sprockets: View {
    var body: some View {
        Canvas { c, size in
            for x in stride(from: 2.5, to: size.width, by: 13) {
                c.fill(Path(roundedRect: CGRect(x: x, y: 0, width: 8, height: 5), cornerRadius: 1.5), with: .color(.table))
            }
        }
        .frame(height: 5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct FrameThumb: View {
    @Environment(Darkroom.self) private var room
    var frame: Frame

    var body: some View {
        let on = room.frameID == frame.id
        Button { room.select(frame) } label: {
            HStack(spacing: 12) {       // room for the outline of the chosen picture
                Text("▸\(room.number(of: frame))").font(.latin(10, heavy: true)).foregroundStyle(Sleeve.yellow)
                Group {
                    if let t = room.previews.thumbnails[frame.id] {
                        Image(decorative: t, scale: 3).resizable().scaledToFit()
                    } else {
                        Rectangle().fill(.white.opacity(0.08)).aspectRatio(1.5, contentMode: .fit)
                    }
                }
                .frame(height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.cream, lineWidth: on ? 1.5 : 0).padding(-2.5))
                .opacity(on ? 1 : 0.72)
            }
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("第 \(room.number(of: frame)) 张"))
        .accessibilityAddTraits(on ? .isSelected : [])
        .onAppear { if room.previews.thumbnails[frame.id] == nil { room.previews.refreshThumbnail(of: frame) } }
    }
}
