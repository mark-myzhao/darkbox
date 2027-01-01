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
                    LazyHStack(spacing: 14) {
                        ForEach(room.strip) { f in FrameThumb(frame: f).id(f.id) }
                        if room.roll != nil, !room.isCameraRoll { addButton }
                    }
                    .padding(.horizontal, 10)
                }
                .onChange(of: room.frameID, initial: true) { withAnimation { proxy.scrollTo(room.frameID, anchor: .center) } }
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
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.cream.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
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
            for x in stride(from: 62.0, to: size.width, by: 15) {
                c.fill(Path(roundedRect: CGRect(x: x, y: 0, width: 8, height: 6), cornerRadius: 1.5), with: .color(.table))
            }
        }
        .frame(height: 6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The roll at the start of the strip: a 135 cassette or a 120 paper roll, whose film leaves to the right.
struct Canister: View {
    var roll: Roll?

    var body: some View {
        ZStack {
            color.overlay(Color(hex: 0x8A7F68).opacity(0.08)).padding(label)
            // See-through where the label is, which is printed in the film's colour.
            Image(isPaperRoll ? "PaperRoll" : "Cassette").resizable()
            VStack(spacing: 4) {
                Text(roll?.title ?? tr("新卷")).font(.system(size: 11, weight: .bold)).lineLimit(2).multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Color.filmBlack)
            .padding(.top, isPaperRoll ? 14 : 0)        // below the tape
            .padding(.horizontal, 2)
            .padding(label)
        }
        .frame(width: 56, height: 72)
        .compositingGroup()     // one shadow for all of it, and none on the label
        .shadow(color: .black.opacity(0.5), radius: 2.5, y: 2)
        .padding(.leading, 4).padding(.trailing, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("当前这一卷：\(roll?.title ?? tr("没有"))。换一卷或装新卷"))
        .accessibilityAddTraits(.isButton)
    }

    private var color: Color { roll.map(Sleeve.color(of:)) ?? .cream }

    private var isPaperRoll: Bool { roll?.format == .f120 }

    /// How far the label stays from the edges of the picture, as it was rendered.
    private var label: EdgeInsets {
        isPaperRoll ? EdgeInsets(top: 4, leading: 5.5, bottom: 4, trailing: 2) : EdgeInsets(top: 12.8, leading: 2.5, bottom: 7, trailing: 2)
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
                .frame(height: 42)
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
