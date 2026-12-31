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
        .confirmationDialog(deleting.map { warning($0) } ?? "",
                            isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, titleVisibility: .visible,
                            presenting: deleting) { roll in
            Button("删掉这一卷", role: .destructive) { room.deleteRoll(roll) }
        }
    }

    private func warning(_ roll: Roll) -> String {
        guard roll.kind == .shot else { return "删掉「\(roll.name)」？里面的图片会从暗盒里删除，相册里的不受影响。" }
        let count = roll.isDeveloped ? room.frames(in: roll).count : roll.shots.count
        return "删掉「\(roll.name)」？这 \(count) 张照片只存在暗盒里，删掉后找不回来。"
    }

    private var newRoll: some View {
        Button { open(.loadFilm) } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold))
                Text("新卷")
            }
        }
        .buttonStyle(PrimaryStyle())
    }

    private func row(_ r: Roll) -> some View {
        let on = r.id == room.roll?.id, colour = r.kind == .negative ? Sleeve.yellow : r.film.map(Sleeve.color) ?? .cream
        return HStack(spacing: 0) {
            Button { room.open(r); dismiss() } label: {
                HStack(spacing: 12) {
                    Board(color: colour).frame(width: 14)
                    Text(r.name).font(.system(size: 16, weight: .bold)).lineLimit(1)
                    switch r.kind {
                    case .shot:
                        Text(r.format.rawValue).font(.latin(11, heavy: true)).padding(.horizontal, 6).padding(.vertical, 2)
                            .foregroundStyle(Color.card).background(Color.ink, in: RoundedRectangle(cornerRadius: 3))
                    case .negative:
                        Text("负片").font(.system(size: 11, weight: .bold)).padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.ink, lineWidth: 1))
                    case .imported: EmptyView()
                    }
                    Spacer()
                    Text(state(r)).font(.latin(14, heavy: !r.isDeveloped)).foregroundStyle(r.isDeveloped ? Color.mute : Color.ink)
                    if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                }
                .frame(height: 54).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { deleting = r } label: {
                Image(systemName: "trash").font(.system(size: 15)).foregroundStyle(Color.mute)
                    .frame(width: 48, height: 54).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(room.isBusy || exporter.isRunning)
            .accessibilityLabel("删除\(r.name)")
        }
        .background(Color.card)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .raised(RoundedRectangle(cornerRadius: 7))
    }

    private func state(_ r: Roll) -> String {
        r.isDeveloped ? "\(room.frames(in: r).count) 张" : r.isFull ? "待冲扫" : "\(r.shots.count)/\(r.format.capacity)"
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var document: Document?

    /// A text that ships with the app.
    private struct Document: Identifiable {
        var id: String
        var text: String

        init?(file: String) {
            guard let url = Bundle.main.url(forResource: file, withExtension: nil),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            (id, self.text) = (file, text)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("暗盒").font(.display(34))
                    Text("Darkbox").font(.latin(16, heavy: true)).foregroundStyle(Color.mute)
                }
                .padding(.bottom, 6)
                Text("把数码照片冲成胶片的样子。装一卷去拍，拍完一起冲扫；也可以导入照片，或者把翻拍的负片转成正片。")
                Text("照片只在这台手机上处理，不会上传。")
                Text("许可").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.mute).padding(.top, 14)
                row("代码", "[MITNC-1.0](https://github.com/mark-myzhao/darkbox/blob/main/LICENSE)")
                row("胶片数据", "由 Darkbox 改自 Andrea Volpato 的 [spektrafilm](https://github.com/andreavolpato/spektrafilm)，以 [CC BY-SA 4.0](SPEKTRAFILM_LICENSE.txt) 授权，[改动说明](CHANGELOG.txt)")
                row("字体", "Michroma、Silkscreen、ZCOOL QingKe HuangYou、Bricolage Grotesque，SIL OFL 1.1")
            }
            .font(.system(size: 15)).lineSpacing(5)
            .padding(EdgeInsets(top: 22, leading: 22, bottom: 26, trailing: 22))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.mute)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(8)
            .accessibilityLabel("关闭")
        }
        .foregroundStyle(Color.ink)
        .tint(Color.ink)
        .environment(\.openURL, OpenURLAction { url in
            document = Document(file: url.absoluteString)
            return document == nil ? .systemAction : .handled
        })
        .sheet(item: $document) { document in
            ScrollView { Text(document.text).font(.system(size: 11, design: .monospaced)).padding() }
                .background(Color.paper)
                .presentationDragIndicator(.visible)
        }
        .background { SheetPaper() }
        .presentationDetents([.height(410), .large])
        .presentationCornerRadius(20)
    }

    /// Links are underlined. One without a site opens a text that ships with the app.
    private func row(_ title: String, _ markdown: String) -> some View {
        var text = (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
        for run in text.runs where run.link != nil { text[run.range].underlineStyle = .single }
        return VStack(spacing: 10) {
            Rectangle().fill(Color.edge).frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).foregroundStyle(Color.mute).frame(width: 64, alignment: .leading)
                Text(text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 13)).lineSpacing(4)
        }
    }
}
