import SwiftUI

/// The viewing table with its lamp, loupe and keys.
struct ViewingTable: View {
    @Environment(Darkroom.self) private var room
    /// Whether everything but the pictures is hidden.
    @Binding var isPure: Bool
    @State private var hasLoupe = false
    /// How many times the loupe enlarges. Not among the settings, whose lamp level would lay out the table with every change.
    @AppStorage("loupeStrength") private var loupeStrength = 3.0

    var body: some View {
        let rolls = room.viewedRolls
        GeometryReader { screen in
            LightTable(layout: TableLayout(rolls: rolls, places: room.slidePlaces), hasLoupe: hasLoupe,
                       loupeStrength: loupeStrength,
                       insets: UIEdgeInsets(top: screen.safeAreaInsets.top + Band.height, left: 0,
                                            bottom: screen.safeAreaInsets.bottom + 64, right: 0),
                       actions: actions)
                .id(Localization.shared.language)       // its labels are only made once
                .background(LinearGradient.lamp)
                .ignoresSafeArea()
        }
        .overlay { Lamp(isPure: isPure, hasLoupe: $hasLoupe) }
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
              closeLoupe: { hasLoupe = false },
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
    @Binding var hasLoupe: Bool
    @State private var isLit = false
    /// How dark the table is, 0...1. It darkens the film as well, because all its light comes from the lamp.
    @State private var shade = Self.darkness
    /// How bright the ends of the tube glow before it burns, up to the lamp's level.
    @State private var glow = 0.0
    @State private var isTidying = false
    @State private var lighting: Task<Void, Never>?
    @AppStorage(LampStart.key) private var flickers = false

    private static let darkness = 0.93

    var body: some View {
        Color.black.opacity(shade)
            .overlay { LampStart.tubeEnds.opacity(glow) }
            .allowsHitTesting(false).ignoresSafeArea()
            .overlay(alignment: .bottom) { if !isPure { bar.transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .onAppear { switchLamp(on: true) }
            .onChange(of: scheme) {
                stopStarting()
                if isLit { shade = 1 - level.wrappedValue }
            }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            BarKey(icon: isLit ? "lightbulb.fill" : "lightbulb", label: isLit ? tr("关灯") : tr("开灯"), isOn: isLit) { switchLamp(on: !isLit) }
            if isLit { LampSlider(level: level).padding(.horizontal, 8).transition(.opacity) }
            BarKey(icon: "magnifyingglass", label: tr("放大镜"), isOn: hasLoupe) { hasLoupe.toggle() }
                .accessibilityAddTraits(hasLoupe ? .isSelected : [])
            if room.hasMovedSlides {
                BarKey(icon: "square.grid.2x2", label: tr("摆回原位")) { isTidying = true }
                    .confirmationDialog(tr("把挪动过的照片都摆回原位？"), isPresented: $isTidying, titleVisibility: .visible) {
                        Button(tr("摆回原位")) { room.tidyTable() }
                        Button(tr("取消"), role: .cancel) {}
                    }
            }
            BarKey(icon: "xmark", label: tr("离开观片台")) { room.stopViewing() }
        }
        .padding(4)
        .background(Color.keyBlack, in: Capsule())
        .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
        .padding(.bottom, 10)
    }

    /// The level that belongs to the theme.
    private var storedLevel: ReferenceWritableKeyPath<Darkroom, Double> { scheme == .dark ? \.darkLampLevel : \.lampLevel }

    private var level: Binding<Double> {
        Binding { room[keyPath: storedLevel] } set: {
            stopStarting()
            room[keyPath: storedLevel] = $0
            shade = 1 - $0
        }
    }

    private func stopStarting() {
        lighting?.cancel()
        glow = 0
    }

    private func switchLamp(on: Bool) {
        stopStarting()
        withAnimation(.easeOut(duration: 0.2)) { isLit = on }
        let level = 1 - room[keyPath: storedLevel]
        guard on, flickers, !reducesMotion else {
            withAnimation(.easeInOut(duration: on ? 0.9 : 0.25)) { shade = on ? level : Self.darkness }
            return
        }
        withAnimation(.easeIn(duration: 0.26)) { glow = 1 - level }
        lighting = Task {
            for step in LampStart.steps {
                if step.burns { withAnimation(.easeOut(duration: 0.5)) { glow = 0 } }
                shade = Self.darkness + (level - Self.darkness) * step.light
                try? await Task.sleep(for: .milliseconds(step.pause))
                if Task.isCancelled { return }
            }
            withAnimation(.easeInOut(duration: 0.65)) { shade = level }
        }
    }
}

/// How a fluorescent tube starts: its ends glow, it strikes twice, and then it burns and warms up.
/// It never gets brighter than it will burn. It flashes no more than three times in one second, which could harm people
/// who are sensitive to light.
enum LampStart {
    static let key = "lampFlickers"

    /// How far the light is on its way from dark to its level, for how many milliseconds, and whether the tube begins to burn.
    static let steps: [(light: Double, pause: Int, burns: Bool)] = [
        (0, 520, false), (0.5, 75, false), (0, 405, false), (0.64, 110, false), (0, 340, false),
        (0.6, 150, true), (0.56, 130, false), (0.62, 120, false), (0.58, 100, false),
    ]

    /// The orange light of the electrodes at both sides of the table.
    static let tubeEnds: LinearGradient = {
        let orange = Color(hex: 0xFF8A30)
        return LinearGradient(stops: [.init(color: orange.opacity(0.6), location: 0), .init(color: orange.opacity(0), location: 0.2),
                                      .init(color: orange.opacity(0), location: 0.8), .init(color: orange.opacity(0.6), location: 1)],
                              startPoint: .leading, endPoint: .trailing)
    }()
}

/// A key on the bar. It turns ivory while it is on.
private struct BarKey: View {
    static let size = CGSize(width: 40, height: 36)
    var icon: String
    var label: String
    var isOn = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium))
                .foregroundStyle(isOn ? Color.filmBlack : .cream)
                .frame(width: Self.size.width, height: Self.size.height)
                .background { if isOn { Capsule().fill(LinearGradient.ivory) } }
                .tallerTouchArea(4)      // as high as the bar
        }
        .buttonStyle(ShutterStyle())
        .accessibilityLabel(label)
    }
}

/// How bright the lamp burns.
private struct LampSlider: View {
    @Binding var level: Double
    private let range = 0.15...1.0
    private static let knob = 18.0

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - Self.knob, x = (level - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.75)], startPoint: .leading, endPoint: .trailing))
                    .frame(height: 4)
                Circle().fill(LinearGradient.ivory).frame(width: Self.knob, height: Self.knob).offset(x: w * x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged {
                level = range.lowerBound + min(1, max(0, ($0.location.x - Self.knob / 2) / w)) * (range.upperBound - range.lowerBound)
            })
        }
        .frame(width: 92, height: BarKey.size.height)
        .accessibilityElement()
        .accessibilityLabel(tr("灯箱亮度"))
        .accessibilityValue("\(Int((level * 100).rounded()))%")
        .accessibilityAdjustableAction { level = min(range.upperBound, max(range.lowerBound, level + ($0 == .increment ? 0.1 : -0.1))) }
    }
}
