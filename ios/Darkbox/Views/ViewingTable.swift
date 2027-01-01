import SwiftUI

/// The viewing table with its lamp and keys.
struct ViewingTable: View {
    @Environment(Darkroom.self) private var room
    /// Whether everything but the pictures is hidden.
    @Binding var isPure: Bool
    /// How many times the loupe enlarges. Not among the settings, whose lamp level would lay out the table with every change.
    @AppStorage("loupeStrength") private var loupeStrength = 3.0

    var body: some View {
        let rolls = room.viewedRolls
        GeometryReader { screen in
            LightTable(layout: TableLayout(rolls: rolls, places: room.slidePlaces), loupeStrength: loupeStrength,
                       insets: UIEdgeInsets(top: screen.safeAreaInsets.top + Band.height, left: 0,
                                            bottom: screen.safeAreaInsets.bottom + 64, right: 0),
                       actions: actions)
                .id(Localization.shared.language)       // its labels are only made once
                .background(LinearGradient.lamp)
                .ignoresSafeArea()
        }
        .overlay { Lamp(isPure: isPure) }
        .overlay { note(isEmpty: rolls.isEmpty) }
        .statusBarHidden(isPure)
        .accessibilityAction(.escape) { room.stopViewing() }
    }

    private var actions: LightTable.Actions {
        .init(picture: { await room.slide(of: $0, isSharp: $1) },
              describe: { tr("\(room.label(of: $0))，第 \(room.number(of: $0)) 张") + ($0.exposure == nil ? "" : tr("，还没冲扫")) },
              open: { room.view($0) },
              move: { room.lay($0) },
              tapTable: { withAnimation(.easeInOut(duration: 0.22)) { isPure.toggle() } },
              setLoupeStrength: { loupeStrength = $0 })
    }

    @ViewBuilder private func note(isEmpty: Bool) -> some View {
        if let text = room.problem ?? (isEmpty ? (room.unfinishedRoll == nil ? tr("还没有照片") : tr("照片还在相机里")) : nil) {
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
            BarKey(icon: isLit ? "lightbulb.fill" : "lightbulb", label: isLit ? tr("关灯") : tr("开灯"), isOn: isLit) { switchLamp(on: !isLit) }
            if isLit { LampSlider(level: level).padding(.horizontal, 8).transition(.opacity) }
            if room.hasMovedSlides {
                BarKey(icon: "square.grid.2x2", label: tr("摆回原位")) { isTidying = true }
                    .confirmationDialog(tr("把挪动过的照片都摆回原位？"), isPresented: $isTidying, titleVisibility: .visible) {
                        Button(tr("摆回原位")) { room.tidyTable() }
                        Button(tr("取消"), role: .cancel) {}
                    }
            }
            BarKey(icon: "xmark", label: tr("离开观片台")) { room.stopViewing() }
        }
        .padding(.horizontal, 3).frame(height: 44)
        .background(LinearGradient.key, in: Capsule())
        .raised(Capsule())
        .environment(\.colorScheme, .dark)
        .padding(.bottom, 10)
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
private struct BarKey: View {
    var icon: String
    var label: String
    var isOn = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium))
                .foregroundStyle(isOn ? Color.filmBlack : .ink)
                .frame(width: 36, height: 34)
                .background { if isOn { Capsule().fill(LinearGradient.mainKey).raised(Capsule(), isPressed: true) } }
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ShutterStyle())
        .accessibilityLabel(label)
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
        .containerRelativeFrame(.horizontal) { screen, _ in min(180, max(110, screen - 290)) }       // the keys need the rest
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel(tr("灯箱亮度"))
        .accessibilityValue("\(Int((level * 100).rounded()))%")
        .accessibilityAdjustableAction { level = min(range.upperBound, max(range.lowerBound, level + ($0 == .increment ? 0.1 : -0.1))) }
    }
}
