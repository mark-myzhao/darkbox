import SwiftUI

/// The picture at the six stages of its development, and the key that plays them.
struct DevelopingLine: View {
    @Environment(Darkroom.self) private var room

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { room.togglePlay() } label: {
                Image(systemName: room.playback.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 13))
            }
            .buttonStyle(KeyStyle(height: StageSlot.height, radius: 8))
            .frame(width: 44)
            .accessibilityLabel(room.playback.isPlaying ? tr("暂停") : tr("播放显影过程"))
            StageSlot().frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A slot with one small frame per stage. The gate stands over the current one and can be pulled along.
private struct StageSlot: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.sleeve) private var sleeve
    static let height: CGFloat = 36
    private static let padding: CGFloat = 3
    private static let gap: CGFloat = 2

    var body: some View {
        let count = Timeline.stops.count, progress = Timeline.position(of: room.playback.time)
        GeometryReader { g in
            let cell = (g.size.width - 2 * Self.padding - CGFloat(count - 1) * Self.gap) / CGFloat(count)
            let travel = g.size.width - 2 * Self.padding - cell, gate = Self.padding + travel * progress
            ZStack(alignment: .topLeading) {
                HStack(spacing: Self.gap) {
                    ForEach(0..<count, id: \.self) { i in
                        // Dim until the gate gets there.
                        let arrival = min(1, max(0, progress * Double(count - 1) - Double(i - 1)))
                        stage(i, width: cell).opacity(0.3 + 0.7 * arrival)
                    }
                }
                .padding(Self.padding)
                .background { slot }
                gateFrame.frame(width: cell + 4, height: Self.height - 2).offset(x: gate - 2, y: 1)
                Text(Timeline.names[Timeline.stage(at: room.playback.time)]).font(.system(size: 11, weight: .bold)).kerning(0.6)
                    .foregroundStyle(Color.ink).fixedSize().position(x: gate + cell / 2, y: Self.height + 11)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4).onChanged {
                room.playback.scrub(to: Timeline.time(at: ($0.location.x - Self.padding - cell / 2) / travel))
            })
            .onTapGesture { point in
                let i = Int((point.x - Self.padding) / (cell + Self.gap))
                room.playback.scrub(to: Timeline.stops[min(count - 1, max(0, i))])
            }
        }
        .frame(height: Self.height + 18)
        .accessibilityElement()
        .accessibilityLabel(tr("显影进度"))
        .accessibilityValue(Timeline.names[Timeline.stage(at: room.playback.time)])
        .accessibilityAdjustableAction { d in
            let i = Timeline.stage(at: room.playback.time) + (d == .increment ? 1 : -1)
            if Timeline.stops.indices.contains(i) { room.playback.scrub(to: Timeline.stops[i]) }
        }
    }

    private func stage(_ i: Int, width: CGFloat) -> some View {
        Color(hex: 0x1B1917)
            .overlay { if let picture = room.previews.stages[i] { Image(decorative: picture, scale: 3).resizable().scaledToFill() } }
            .frame(width: width, height: Self.height - 2 * Self.padding)
            .clipShape(RoundedRectangle(cornerRadius: 2))
    }

    /// As dark as the inside of a viewer, in both themes.
    private var slot: some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        return shape.fill(Color(hex: 0x0A0908).shadow(.inner(color: .black.opacity(0.8), radius: 1.5, y: 1)))
            .overlay(shape.strokeBorder(Color(hex: 0xFFFAEB).opacity(0.08), lineWidth: 1))
    }

    private var gateFrame: some View {
        RoundedRectangle(cornerRadius: 4).strokeBorder(Color.cream, lineWidth: 2)
            .overlay(alignment: .top) {
                UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2).fill(sleeve).frame(width: 10, height: 3).offset(y: -3)
            }
            .shadow(color: .black.opacity(0.55), radius: 3, y: 2)
    }
}
