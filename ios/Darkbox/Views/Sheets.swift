import SwiftUI

/// All rolls, and the way to a new one.
struct RollsSheet: View {
    @Environment(Darkroom.self) private var room
    @Environment(Exporter.self) private var exporter
    @Environment(\.dismiss) private var dismiss
    var open: (Sheet) -> Void
    @State private var deleting: Roll?

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                newRoll.padding(.bottom, 8)
                ForEach(room.rolls.reversed()) { row($0) }
            }
            .padding(16).padding(.top, 14)
        }
        .foregroundStyle(Color.ink)
        .background { SheetPaper() }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(20)
        .presentationDragIndicator(.visible)
        .overlay(alignment: .bottom) { NoticeView().padding(.bottom, 12) }
        .asksToDelete($deleting)
    }

    private var newRoll: some View {
        Button { open(.loadFilm) } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold))
                Text(tr("新卷"))
            }
        }
        .buttonStyle(PrimaryStyle())
    }

    private func row(_ r: Roll) -> some View {
        let on = r.id == room.roll?.id, colour = Sleeve.color(of: r)
        return HStack(spacing: 0) {
            Button { room.open(r); dismiss() } label: {
                RowOrColumn(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).scaledFont(16) { .system(size: $0, weight: .bold) }.lineLimit(2)
                        if let note = r.note { Text(note).scaledFont(13) { .system(size: $0) }.foregroundStyle(Color.mute).lineLimit(1) }
                    }
                    .layoutPriority(1)
                    HStack(spacing: 12) {
                        if r.isScanned {
                            Text(tr("底片")).scaledFont(11) { .system(size: $0, weight: .bold) }.fixedSize().padding(.horizontal, 6).padding(.vertical, 2)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.ink, lineWidth: 1))
                        } else if r.film != nil {
                            Text(r.format.rawValue).scaledFont(11) { .latin($0, heavy: true) }.fixedSize().padding(.horizontal, 6).padding(.vertical, 2)
                                .foregroundStyle(Color.card).background(Color.ink, in: RoundedRectangle(cornerRadius: 3))
                        }
                        Spacer()
                        Text(state(r)).scaledFont(14) { .latin($0, heavy: !r.isDeveloped) }.fixedSize().foregroundStyle(r.isDeveloped ? Color.mute : Color.ink)
                        if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).accessibilityHidden(true) }
                    }
                }
                .padding(.leading, 26).frame(minHeight: 54)
                .background(alignment: .leading) { Board(color: colour).frame(width: 14) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            Button { deleting = r } label: {
                Image(systemName: "trash").font(.system(size: 15)).foregroundStyle(Color.mute)
                    .frame(width: 48, height: 54).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(room.isBusy || exporter.isRunning)
            .accessibilityLabel(tr("删除\(r.title)"))
        }
        .background(Color.card)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .raised(RoundedRectangle(cornerRadius: 8))
    }

    private func state(_ r: Roll) -> String {
        r.isDeveloped ? tr("\(room.frames(in: r).count) 张") : r.isFull ? tr("待冲扫") : "\(r.shots.count)/\(r.format.capacity)"
    }
}
