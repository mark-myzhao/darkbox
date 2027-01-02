import SwiftUI

/// What the finder shows while a roll is loaded: it is put into the open camera, its film is drawn across, and the back closes.
/// Then the closed curtain is left, which the finder takes away. A tap ends it sooner.
struct LoadingRoll: View {
    var roll: Roll
    var end: () -> Void
    @State private var isInPlace = false
    @State private var isDrawnAcross = false
    @State private var isClosed = false

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(hex: 0x24211D), Color(hex: 0x0B0A09)], center: UnitPoint(x: 0.46, y: 0.44), startRadius: 0, endRadius: 300)
            RollInFinder(roll: roll) { slot in
                FilmLength(format: roll.format, isNew: true, length: slot.width * 1.1, pulledIn: isDrawnAcross ? 0 : slot.width * 1.1)
                    .overlay(alignment: .leading) { LipShade().frame(width: 28) }
            }
            .visualEffect { [isInPlace = isInPlace] roll, finder in roll.offset(y: isInPlace ? 0 : finder.size.height) }      // from the sheet below
            CurtainBlades().opacity(isClosed ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: end)
        .task {
            guard (try? await Task.sleep(for: .seconds(1.15))) != nil else { return }       // the finder went away
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            end()
        }
        .onAppear {
            withAnimation(.smooth(duration: 0.45)) { isInPlace = true }
            withAnimation(.easeInOut(duration: 0.55).delay(0.4)) { isDrawnAcross = true }
            withAnimation(.linear(duration: 0.12).delay(1)) { isClosed = true }
        }
    }
}

/// The shutter: its curtain falls over the view and runs on out of it. With Reduce Motion the view just goes dark for a moment.
struct ShutterCurtain: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    var presses: Int

    var body: some View {
        CurtainBlades()
            // 0 is closed, -1 above the view and 1 below it
            .keyframeAnimator(initialValue: -1.0, trigger: presses) { [reducesMotion = reducesMotion] blades, place in
                blades.visualEffect { blades, finder in
                    blades.offset(y: reducesMotion ? 0 : place * finder.size.height).opacity(reducesMotion ? 1 - abs(place) : 1)
                }
            } keyframes: { _ in
                MoveKeyframe(-1)
                LinearKeyframe(0, duration: 0.06)
                LinearKeyframe(0, duration: 0.05)
                LinearKeyframe(1, duration: 0.13)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct CurtainBlades: View {
    var body: some View {
        Color(hex: 0x0B0A09).overlay {
            VStack(spacing: 0) {
                ForEach(0..<2, id: \.self) { _ in
                    Spacer()
                    Color(hex: 0x34312D).frame(height: 1.5)
                }
                Spacer()
            }
        }
    }
}
