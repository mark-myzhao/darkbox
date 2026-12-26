import SwiftUI

/// All rolls on this side, and the ways to start a new one.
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
                ForEach(room.rollsHere.reversed()) { row($0) }
            }
            .padding(16).padding(.top, 14)
        }
        .foregroundStyle(Color.ink)
        .background(Color.paper)
        .presentationDetents([.medium, .large])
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
        let isNegative = room.workspace == .negative
        return Button { open(isNegative ? .newNegative : .loadFilm) } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold))
                Text("新卷").font(.system(size: 16, weight: .bold))
            }
        }
        .buttonStyle(KeyStyle(fill: isNegative ? Sleeve.yellow : Sleeve.color(room.settings.lastFilm), height: 52))
    }

    private func row(_ r: Roll) -> some View {
        let on = r.id == room.roll?.id, colour = r.kind == .negative ? Sleeve.yellow : r.film.map(Sleeve.color) ?? .cream
        return HStack(spacing: 0) {
            Button { room.open(r); dismiss() } label: {
                HStack(spacing: 12) {
                    Rectangle().fill(colour).frame(width: 14)
                    Text(r.name).font(.system(size: 16, weight: .bold)).lineLimit(1)
                    if r.kind == .shot {
                        Text(r.format.rawValue).font(.latin(11, heavy: true)).padding(.horizontal, 6).padding(.vertical, 2)
                            .foregroundStyle(Color.card).background(Color.ink, in: RoundedRectangle(cornerRadius: 3))
                    }
                    Spacer()
                    Text(state(r)).font(.latin(14, heavy: !r.isDeveloped)).foregroundStyle(r.isDeveloped ? Color.mute : Color.ink)
                    if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)) }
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
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(on ? Color.ink : Color.rule, lineWidth: 2))
    }

    private func state(_ r: Roll) -> String {
        r.isDeveloped ? "\(room.frames(in: r).count) 张" : r.isFull ? "待冲扫" : "\(r.shots.count)/\(r.format.capacity)"
    }
}

struct NewNegativeSheet: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.dismiss) private var dismiss
    @State private var isGold = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("这卷是什么胶卷").font(.system(size: 17, weight: .bold))
            Segments(options: [(true, "Gold 200"), (false, "其他彩色负片")], selection: $isGold, height: 48)
            Button("开始") { room.newNegativeRoll(isGold: isGold); dismiss() }.buttonStyle(PrimaryStyle())
        }
        .padding(20)
        .foregroundStyle(Color.ink)
        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 14)
        .background(Color.paper)
        .presentationDetents([.height(236)])
        .presentationDragIndicator(.visible)
    }
}

struct AboutView: View {
    private var licence: String {
        ["SPEKTRAFILM_LICENSE", "CHANGELOG"].compactMap { name in
            Bundle.main.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }.joined(separator: "\n\n")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("暗盒").font(.display(40))
                        Text("Darkbox").font(.latin(20, heavy: true))
                    }
                    Text("图片只在这台手机上处理，不会上传。").font(.system(size: 15))
                    Perforation()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("胶片数据").font(.system(size: 15, weight: .bold))
                        Text("胶片模拟用的数据来自 Andrea Volpato 的 spektrafilm，以 CC BY-SA 4.0 授权。本应用从中烘制了颜色查找表，格式和白点有改动。")
                        Link("github.com/andreavolpato/spektrafilm", destination: URL(string: "https://github.com/andreavolpato/spektrafilm")!)
                        Link("CC BY-SA 4.0", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                        NavigationLink("许可全文和改动说明") {
                            ScrollView { Text(licence).font(.system(size: 11, design: .monospaced)).padding() }.background(Color.paper)
                        }
                    }
                    .font(.system(size: 14))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("字体").font(.system(size: 15, weight: .bold))
                        Text("站酷庆科黄油体、Bricolage Grotesque、Silkscreen、Michroma，均以 SIL Open Font License 1.1 授权。")
                    }
                    .font(.system(size: 14))
                    Text("胶卷和相纸的名称属于各自的厂商，本应用与它们没有关系。").font(.system(size: 13)).foregroundStyle(Color.mute)
                }
                .padding(20).padding(.top, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.paper)
            .foregroundStyle(Color.ink)
            .tint(Color(hex: 0x3D7BE0))
        }
        .presentationDragIndicator(.visible)
    }
}
