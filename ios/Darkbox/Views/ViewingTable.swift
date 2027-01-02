import SwiftUI

/// The viewing table with its lamp and keys.
struct ViewingTable: View {
    @Environment(Darkroom.self) private var room
    @Environment(Exporter.self) private var exporter
    /// Whether everything but the pictures is hidden.
    @Binding var isPure: Bool
    /// How many times the loupe enlarges. Not among the settings, whose lamp level would lay out the table with every change.
    @AppStorage("loupeStrength") private var loupeStrength = 3.0
    @State private var deleting: Roll?
    @State private var purging: [Deletion]?
    /// The roll whose label is being written on.
    @State private var labelled: Roll?
    @State private var words = ""

    var body: some View {
        let layout = layout
        GeometryReader { screen in
            LightTable(layout: layout, chosen: room.chosen, footer: footer, loupeStrength: loupeStrength,
                       insets: UIEdgeInsets(top: screen.safeAreaInsets.top + Band.height, left: 0,
                                            bottom: screen.safeAreaInsets.bottom + 64, right: 0),
                       actions: actions)
                .id(Localization.shared.language)       // its labels are only made once
                .background(LinearGradient.lamp)
                .ignoresSafeArea()
        }
        .overlay { Lamp(isPure: isPure) }
        .overlay { note(isEmpty: layout.groups.isEmpty) }
        .statusBarHidden(isPure)
        .accessibilityAction(.escape) { room.stepBack() }
        .onAppear { if !exporter.isRunning { exporter.result = nil } }       // it was shown on the page of a picture
        .asksToDelete($deleting)
        .asksToPurge($purging)
        .alert(tr("写在标签上"), isPresented: $labelled.isSet(), presenting: labelled) { roll in
            TextField(tr("写在标签上"), text: $words)
            Button(tr("写好了")) { room.setNote(words, on: roll.id) }
            Button(tr("取消"), role: .cancel) {}
        }
    }

    private var layout: TableLayout {
        switch room.tableMode {
        case .rolls:
            let rolls = room.viewedRolls
            return TableLayout(rolls: rolls, spread: rolls.count == 1 ? rolls[0].roll.id : room.spreadRoll, aspect: room.filmAspect)
        case .circled: return TableLayout(circled: room.circledRolls, places: room.slidePlaces)
        case .bin:
            return TableLayout(deleted: room.deletedRolls, daysLeft: { roll in deletions(of: roll).map(\.daysLeft).min() ?? 0 }, aspect: room.filmAspect)
        }
    }

    private var footer: String? {
        switch room.tableMode {
        case .rolls: room.bin.isEmpty ? nil : tr("最近删除") + "  \(room.bin.pictureCount)"
        case .circled: nil
        case .bin: tr("全部清空")
        }
    }

    private func deletions(of roll: Roll) -> [Deletion] { room.bin.filter { $0.roll.id == roll.id } }

    private var actions: LightTable.Actions {
        .init(picture: { await room.slide(of: $0, longEdge: $1 ? Slides.sharpLongEdge : Slides.longEdge) },
              describe: { tr("\(room.label(of: $0))，第 \(room.number(of: $0)) 张") + ($0.exposure == nil ? "" : tr("，还没冲扫")) + ($0.isCircled ? tr("，圈了") : "") },
              open: { room.chosen == nil || $0.exposure != nil ? room.view($0) : room.choose($0) },
              move: { room.lay($0) },
              tapRoll: {
                  guard room.tableMode == .rolls, room.chosen == nil else { return }
                  room.spread($0.style == .sheet ? nil : $0.roll.id)
              },
              menu: menu,
              tapFooter: { if room.tableMode == .bin { purging = room.bin } else { room.showOnTable(.bin) } },
              tapTable: { withAnimation(.easeInOut(duration: 0.22)) { isPure.toggle() } },
              setLoupeStrength: { loupeStrength = $0 })
    }

    private func menu(of roll: Roll) -> UIMenu {
        func key(_ title: String, _ icon: String, _ attributes: UIMenuElement.Attributes = [], action: @escaping () -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: icon), attributes: attributes) { _ in action() }
        }
        if room.tableMode == .bin {
            return UIMenu(children: [
                key(tr("放回去"), "arrow.uturn.backward") { room.putBack(deletions(of: roll)) },
                key(tr("彻底删除"), "trash", .destructive) { purging = deletions(of: roll) },
            ])
        }
        var keys = [key(tr("写标签"), "pencil") { words = roll.note ?? ""; labelled = roll }]
        if roll.isDeveloped {
            keys += [
                key(tr("选几张"), "checkmark.circle") { room.startChoosing() },
                key(tr("保存整卷"), "arrow.down.to.line") { exporter.savePictures(room.frames(in: roll), from: room) },
                key(tr("印样存成一张图"), "rectangle.grid.3x2") { exporter.saveSheet(of: roll, from: room) },
            ]
        }
        return UIMenu(children: keys + [key(tr("删除这一卷"), "trash", .destructive) { deleting = roll }])
    }

    private var emptyNote: String? {
        if room.tableMode == .circled { return tr("还没有圈出来的") }
        if !room.bin.isEmpty { return nil }
        return room.unfinishedRoll == nil ? tr("还没有照片") : tr("照片还在相机里")
    }

    @ViewBuilder private func note(isEmpty: Bool) -> some View {
        if let text = room.problem ?? (isEmpty ? emptyNote : nil) {
            Text(text).scaledFont(15) { .system(size: $0, weight: .medium) }.foregroundStyle(Color.filmBlack.opacity(0.7))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(LinearGradient.ivory, in: RoundedRectangle(cornerRadius: 7))
                .allowsHitTesting(false)
        }
    }
}

/// The light of the table and the keys over it. A view of its own, so that a change of light does not lay out the table again.
private struct Lamp: View {
    @Environment(Darkroom.self) private var room
    @Environment(Exporter.self) private var exporter
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.colorScheme) private var scheme
    var isPure: Bool
    @State private var isLit = false
    /// How dark the table is, 0...1. It darkens the film as well, because all its light comes from the lamp.
    @State private var shade = Self.darkness
    @State private var isTidying = false
    @State private var lighting: Task<Void, Never>?
    @AppStorage(LampStart.key) private var flickers = false

    private static let darkness = 0.93

    var body: some View {
        Color.black.opacity(shade).allowsHitTesting(false).ignoresSafeArea()
            .overlay(alignment: .bottom) { if !isPure { bar.transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .onAppear { switchLamp(on: true) }
            .onChange(of: scheme) {
                lighting?.cancel()
                if isLit { shade = 1 - level.wrappedValue }
            }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            if let chosen = room.chosen { choosingKeys(count: chosen.count) } else { keys }
        }
        .padding(.horizontal, 3).frame(height: 44)
        .background(LinearGradient.key, in: Capsule())
        .raised(Capsule())
        .environment(\.colorScheme, .dark)
        .padding(.bottom, 10)
    }

    @ViewBuilder private func choosingKeys(count: Int) -> some View {
        Text(tr("选了 \(count) 张")).scaledFont(15) { .system(size: $0, weight: .semibold) }.monospacedDigit().foregroundStyle(Color.ink)
            .padding(.leading, 16).padding(.trailing, 8)
        Group {
            BarKey(label: tr("圈出来")) { room.circle(room.chosenFrames) } icon: { WaxIcon() }
            BarKey(icon: "arrow.down.to.line", label: tr("保存")) { exporter.savePictures(room.chosenFrames, from: room) }
            BarKey(icon: "trash", label: tr("删除")) { room.delete(room.chosenFrames) }
        }
        .disabled(count == 0)
        BarKey(icon: "xmark", label: tr("选好了")) { room.stopChoosing() }
    }

    @ViewBuilder private var keys: some View {
        BarKey(icon: isLit ? "lightbulb.fill" : "lightbulb", label: isLit ? tr("关灯") : tr("开灯"), isOn: isLit) { switchLamp(on: !isLit) }
        if isLit { LampSlider(level: level).padding(.horizontal, 8).transition(.opacity) }
        if room.tableMode == .circled, room.hasMovedSlides {
            BarKey(icon: "square.grid.2x2", label: tr("摆回原位")) { isTidying = true }
                .confirmationDialog(tr("把挪动过的照片都摆回原位？"), isPresented: $isTidying, titleVisibility: .visible) {
                    Button(tr("摆回原位")) { room.tidyTable() }
                    Button(tr("取消"), role: .cancel) {}
                }
        }
        if room.tableMode != .bin, !room.frames.isEmpty {
            let isOn = room.tableMode == .circled
            BarKey(label: tr("只看圈出来的"), isOn: isOn) { room.showOnTable(isOn ? .rolls : .circled) } icon: { WaxIcon(isOn: isOn) }
        }
        BarKey(icon: "xmark", label: room.tableMode == .bin ? tr("返回") : tr("离开观片台")) { room.stepBack() }
    }

    /// The level that belongs to the theme.
    private var storedLevel: ReferenceWritableKeyPath<Darkroom, Double> { scheme == .dark ? \.darkLampLevel : \.lampLevel }

    private var level: Binding<Double> {
        Binding { room[keyPath: storedLevel] } set: {
            lighting?.cancel()
            room[keyPath: storedLevel] = $0
            shade = 1 - $0
        }
    }

    private func switchLamp(on: Bool) {
        lighting?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { isLit = on }
        let level = 1 - room[keyPath: storedLevel]
        guard on, flickers, !reducesMotion else {
            withAnimation(.easeInOut(duration: on ? 0.9 : 0.25)) { shade = on ? level : Self.darkness }
            return
        }
        lighting = Task {
            for step in LampStart.steps {
                shade = Self.darkness + (level - Self.darkness) * step.light
                try? await Task.sleep(for: .milliseconds(step.pause))
                if Task.isCancelled { return }
            }
            withAnimation(.easeInOut(duration: 0.65)) { shade = level }
        }
    }
}

/// How a fluorescent tube starts: it stays dark, strikes twice, and then it burns and warms up.
/// It never gets brighter than it will burn. It flashes no more than three times in one second, which could harm people
/// who are sensitive to light.
enum LampStart {
    static let key = "lampFlickers"

    /// How far the light is on its way from dark to its level, and for how many milliseconds.
    static let steps: [(light: Double, pause: Int)] = [
        (0, 520), (0.5, 75), (0, 405), (0.64, 110), (0, 340), (0.6, 150), (0.56, 130), (0.62, 120), (0.58, 100),
    ]
}

/// A key on the bar. It turns ivory while it is on.
private struct BarKey<Icon: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    var label: String
    var isOn = false
    var action: () -> Void
    @ViewBuilder var icon: Icon

    var body: some View {
        Button(action: action) {
            icon.font(.system(size: 17, weight: .medium))
                .foregroundStyle(isOn ? Color.filmBlack : .ink)
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 36, height: 34)
                .background { if isOn { Capsule().fill(LinearGradient.mainKey).raised(Capsule(), isPressed: true) } }
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ShutterStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension BarKey where Icon == Image {
    init(icon: String, label: String, isOn: Bool = false, action: @escaping () -> Void) {
        self.init(label: label, isOn: isOn, action: action) { Image(systemName: icon) }
    }
}

/// How bright the lamp burns.
private struct LampSlider: View {
    @Binding var level: Double
    private let range = 0.15...1.0
    private static let knob = 20.0

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - Self.knob, x = (level - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x141311).shadow(.inner(color: .black.opacity(0.8), radius: 1, y: 1))).frame(height: 6)
                Capsule().fill(LinearGradient(colors: [.cream.opacity(0.1), .cream.opacity(0.75)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: w * x + Self.knob / 2, height: 6)
                Circle().fill(LinearGradient.mainKey)
                    .overlay { Circle().strokeBorder(.black.opacity(0.7), lineWidth: 1) }
                    .shadow(color: .black.opacity(0.5), radius: 1.5, y: 2)
                    .frame(width: Self.knob, height: Self.knob).offset(x: w * x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged {
                level = range.lowerBound + min(1, max(0, ($0.location.x - Self.knob / 2) / w)) * (range.upperBound - range.lowerBound)
            })
        }
        .containerRelativeFrame(.horizontal) { screen, _ in min(180, max(80, screen - 290)) }       // the keys need the rest
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel(tr("灯箱亮度"))
        .accessibilityValue("\(Int((level * 100).rounded()))%")
        .accessibilityAdjustableAction { level = min(range.upperBound, max(range.lowerBound, level + ($0 == .increment ? 0.1 : -0.1))) }
    }
}
