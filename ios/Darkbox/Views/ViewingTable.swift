import SwiftUI

/// The viewing table with its lamp, loupe and keys.
struct ViewingTable: View {
    @Environment(Darkroom.self) private var room
    /// Whether everything but the pictures is hidden.
    @Binding var isPure: Bool
    @State private var hasLoupe = false
    /// How many times the loupe enlarges. Not among the settings, whose lamp level would lay out the table with every change.
    @AppStorage("loupeStrength") private var loupeStrength = 3

    var body: some View {
        let days = room.viewingDays
        GeometryReader { screen in
            LightTable(layout: TableLayout(days: days, places: room.slidePlaces), hasLoupe: hasLoupe,
                       loupeStrength: loupeStrength,
                       insets: UIEdgeInsets(top: screen.safeAreaInsets.top + Band.height, left: 0,
                                            bottom: screen.safeAreaInsets.bottom + 84, right: 0),
                       actions: actions)
                .background(LinearGradient.lamp)
                .ignoresSafeArea()
        }
        .overlay { Lamp(isPure: isPure, hasLoupe: $hasLoupe, loupeStrength: $loupeStrength) }
        .overlay { note(isEmpty: days.isEmpty) }
        .statusBarHidden(isPure)
        .accessibilityAction(.escape) { room.stopViewing() }
    }

    private var actions: LightTable.Actions {
        .init(picture: { await room.slide(of: $0, isSharp: $1) },
              describe: { "\(room.label(of: $0))，第 \(room.number(of: $0)) 张" + ($0.exposure == nil ? "" : "，还没冲扫") },
              open: { room.view($0) },
              move: { room.lay($0) },
              tapTable: { withAnimation(.easeInOut(duration: 0.22)) { isPure.toggle() } },
              showLoupe: { hasLoupe = true })
    }

    @ViewBuilder private func note(isEmpty: Bool) -> some View {
        if let text = room.problem ?? (isEmpty ? "还没有照片" : nil) {
            Text(text).font(.system(size: 15, weight: .medium)).foregroundStyle(Color.filmBlack.opacity(0.7))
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
    var isPure: Bool
    @Binding var hasLoupe: Bool
    @Binding var loupeStrength: Int
    @State private var isLit = false
    /// How dark the table is, 0...1. It darkens the film as well, because all its light comes from the lamp.
    @State private var shade = Self.darkness
    @State private var isTidying = false
    @State private var lighting: Task<Void, Never>?

    private static let darkness = 0.93

    var body: some View {
        Color.black.opacity(shade).allowsHitTesting(false).ignoresSafeArea()
            .overlay(alignment: .bottom) { if !isPure { keys.transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .onAppear { switchLamp(on: true) }
    }

    /// Large, and at the bottom right where the thumb is.
    private var keys: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if isLit { LampSlider(level: level) } else { Spacer() }
            RoundKey(icon: isLit ? "lightbulb.fill" : "lightbulb", label: isLit ? "关灯" : "开灯") { switchLamp(on: !isLit) }
            VStack(spacing: 10) {
                if hasLoupe {
                    RoundKey(title: "\(loupeStrength)×", label: "放大 \(loupeStrength) 倍") {
                        loupeStrength = [2, 3, 5].first { $0 > loupeStrength } ?? 2
                    }
                }
                RoundKey(icon: "magnifyingglass", label: "放大镜", isOn: hasLoupe) { hasLoupe.toggle() }
            }
            .accessibilityHidden(true)      // the loupe only enlarges what can be seen
            VStack(spacing: 10) {
                if room.hasMovedSlides {
                    RoundKey(icon: "square.grid.2x2", label: "摆回原位") { isTidying = true }
                        .confirmationDialog("把挪动过的照片都摆回原位？", isPresented: $isTidying, titleVisibility: .visible) {
                            Button("摆回原位") { room.tidyTable() }
                        }
                }
                RoundKey(icon: "xmark", label: "离开观片台") { room.stopViewing() }
            }
        }
        .padding(EdgeInsets(top: 0, leading: 14, bottom: 10, trailing: 14))
    }

    private var level: Binding<Double> {
        Binding { room.lampLevel } set: {
            lighting?.cancel()
            room.lampLevel = $0
            shade = 1 - $0
        }
    }

    /// A cold tube takes three tries before it burns: how dark it is, and for how many milliseconds. Never more than three
    /// flashes in one second, which could harm people who are sensitive to light.
    private static let flicker = [(0.88, 100), (0.35, 75), (0.8, 275), (0.25, 100), (0.7, 300), (0.18, 110), (0.45, 290)]

    private func switchLamp(on: Bool) {
        lighting?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { isLit = on }
        let level = 1 - room.lampLevel
        guard on, !reducesMotion else {
            withAnimation(.easeOut(duration: 0.25)) { shade = on ? level : Self.darkness }
            return
        }
        lighting = Task {
            for (dark, pause) in Self.flicker {
                shade = level + (1 - level) * dark
                try? await Task.sleep(for: .milliseconds(pause))
                if Task.isCancelled { return }
            }
            withAnimation(.easeOut(duration: 0.35)) { shade = level }
        }
    }
}

/// How bright the lamp burns.
private struct LampSlider: View {
    @Binding var level: Double
    private let range = 0.15...1.0

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 44, x = (level - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.keyBlack)
                Capsule().fill(LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.75)], startPoint: .leading, endPoint: .trailing))
                    .frame(height: 4).padding(.horizontal, 22)
                Circle().fill(LinearGradient.ivory).frame(width: 32, height: 32).offset(x: 6 + w * x)
            }
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged {
                level = range.lowerBound + min(1, max(0, ($0.location.x - 22) / w)) * (range.upperBound - range.lowerBound)
            })
        }
        .frame(height: 56)
        .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
        .accessibilityElement()
        .accessibilityLabel("灯箱亮度")
        .accessibilityValue("\(Int((level * 100).rounded()))%")
        .accessibilityAdjustableAction { level = min(range.upperBound, max(range.lowerBound, level + ($0 == .increment ? 0.1 : -0.1))) }
    }
}
