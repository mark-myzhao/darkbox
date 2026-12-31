import SwiftUI

/// A light key, for everything that is not the main action.
struct KeyStyle: ButtonStyle {
    /// Pressed in for good, like a tool in use.
    var isOn = false
    var height: CGFloat = 44
    var radius: CGFloat = 7
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        configuration.label
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(isOn ? Color.card : Color.ink)
            .background(isOn ? LinearGradient.mainKey : .key, in: shape)
            .raised(shape, isPressed: configuration.isPressed)
            .offset(y: configuration.isPressed ? 1 : 0)
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// The key for the main action of a screen.
struct PrimaryStyle: ButtonStyle {
    static let height: CGFloat = 52
    /// Two equal choices side by side differ only in this.
    var isFilled = true
    /// Pressed in while the menu it opened is there.
    var isOpen = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        configuration.label
            .scaledFont(16) { .system(size: $0, weight: .bold) }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .foregroundStyle(isFilled ? Color.card : Color.ink)
            .background {
                if isOpen {
                    Color.clear.sunken(shape)
                } else {
                    shape.fill(isFilled ? LinearGradient.mainKey : .key).raised(shape, isPressed: configuration.isPressed)
                }
            }
            .contentShape(Rectangle())
            .offset(y: configuration.isPressed ? 1 : 0)
            .opacity(enabled ? 1 : 0.4)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A large dark key that floats over pictures.
struct RoundKey: View {
    var icon: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color.cream)
                .frame(width: 56, height: 56)
                .background(Color.keyBlack, in: Circle())
                .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
        }
        .buttonStyle(ShutterStyle())
        .accessibilityLabel(label)
    }
}

/// Picks one of a few values: a shallow well with one raised key.
struct Segments<Value: Hashable>: View {
    var options: [(value: Value, title: String)]
    @Binding var selection: Value
    /// Shown, but cannot be chosen now.
    var unavailable: Set<Value> = []

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection, shape = RoundedRectangle(cornerRadius: 6)
                Button { selection = option.value } label: {
                    Text(option.title)
                        .scaledFont(15) { .latin($0, heavy: on) }
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(on ? Color.ink : Color.mute)
                        .background { if on { shape.fill(LinearGradient.key).raised(shape, isPressed: true) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(unavailable.contains(option.value))
                .opacity(unavailable.contains(option.value) ? 0.4 : 1)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .sunken(RoundedRectangle(cornerRadius: 9))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// A word that can be chosen, underlined when it is.
struct UnderlinedTab: View {
    var title: String
    var isOn: Bool
    /// Takes taps over the whole width it is given, not only on the word.
    var fillsWidth = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).scaledFont(16) { .system(size: $0, weight: isOn ? .bold : .medium) }.lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(isOn ? Color.ink : Color.mute)
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { Capsule().frame(height: 2).scaleEffect(x: isOn ? 1 : 0).padding(.bottom, 6) }
                .padding(.horizontal, 13)
                .frame(maxWidth: fillsWidth ? .infinity : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.18), value: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension View {
    /// Takes touches this far above and below as well, without taking more room.
    func tallerTouchArea(_ extra: CGFloat) -> some View {
        padding(.vertical, extra).contentShape(Rectangle()).padding(.vertical, -extra)
    }

    /// A tile like a small print lying on the paper.
    func smallPrint(isOn: Bool) -> some View {
        clipShape(RoundedRectangle(cornerRadius: 5))
            .raised(RoundedRectangle(cornerRadius: 5))
            .overlay { ChoiceRing(isOn: isOn, radius: 5) }
            .contentShape(Rectangle())
    }
}

/// The ring around the chosen one of many prints or papers.
struct ChoiceRing: View {
    var isOn: Bool
    var radius: CGFloat
    var body: some View {
        if isOn { RoundedRectangle(cornerRadius: radius + 3).strokeBorder(Color.ink, lineWidth: 1.5).padding(-3.5) }
    }
}

/// A slider like an enlarger scale. Double tap goes back to the default.
struct ScaleSlider: View {
    var title: String
    /// Leaves out title and value, where they stand elsewhere.
    var isBare = false
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var neutral: Double
    var format: (Double) -> String
    var tint: [Color]?
    /// Called when a change is complete.
    var onSettle: () -> Void = {}
    @GestureState private var isDragging = false
    @ScaledMetric private var valueWidth = 42.0

    var body: some View {
        LabeledRow(title: isBare ? nil : title) {
            GeometryReader { g in
                let w = g.size.width - 20, x = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
                ZStack(alignment: .topLeading) {
                    Group {
                        if let tint {
                            Capsule().fill(LinearGradient(colors: tint, startPoint: .leading, endPoint: .trailing))
                        } else {
                            Capsule().fill(Color.rule)
                        }
                    }
                    .frame(width: w, height: 4).offset(x: 10, y: 12)
                    ForEach(0..<13) { i in
                        Rectangle().fill(Color.mute.opacity(i % 6 == 0 ? 0.9 : 0.45))
                            .frame(width: 1, height: i % 6 == 0 ? 8 : 5)
                            .offset(x: 10 + w * Double(i) / 12, y: 22)
                    }
                    RoundedRectangle(cornerRadius: 6).fill(LinearGradient.key)
                        .overlay(Capsule().fill(Color.mute).frame(width: 1.5, height: 10))
                        .raised(RoundedRectangle(cornerRadius: 6))
                        .frame(width: 20, height: 28)
                        .offset(x: w * x)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 4)
                    .onChanged { set(range.lowerBound + (($0.location.x - 10) / w) * (range.upperBound - range.lowerBound)) }
                    .updating($isDragging) { _, dragging, _ in dragging = true })
                .onChange(of: isDragging) { if !isDragging { onSettle() } }     // also when the system cancels the drag
                .onTapGesture(count: 2) { set(neutral); onSettle() }
            }
            .frame(height: 34)
            if !isBare {
                Text(format(value)).scaledFont(15) { .latin($0, heavy: true) }.monospacedDigit().lineLimit(1).fixedSize()
                    .frame(width: valueWidth, alignment: .trailing)
            }
            // Keeps its place while it is hidden, so that the scale does not change under the finger.
            Button { set(neutral); onSettle() } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 13, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(value == neutral ? 0 : 1).disabled(value == neutral)
            .padding(.horizontal, -14).padding(.vertical, -2)
        }
        .frame(minHeight: 40)
        .foregroundStyle(Color.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(format(value))
        .accessibilityAdjustableAction { d in
            set(value + (d == .increment ? 1 : -1) * step * 5)
            onSettle()
        }
        .accessibilityAction(named: tr("复位")) { set(neutral); onSettle() }
    }

    private func set(_ v: Double) {
        let snapped = (v / step).rounded() * step
        value = min(range.upperBound, max(range.lowerBound, snapped))
    }
}
