import SwiftUI

/// The key for everything that is not the main action.
struct KeyStyle: ButtonStyle {
    /// Pressed in for good, like a tool in use.
    var isOn = false
    var height: CGFloat = 44
    var radius: CGFloat = 8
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
            .animation(.key(isPressed: configuration.isPressed), value: configuration.isPressed)
    }
}

/// The key for the main action of a screen.
struct PrimaryStyle: ButtonStyle {
    static let height: CGFloat = 48
    /// Two equal choices side by side differ only in this.
    var isFilled = true
    /// Pressed in while the menu it opened is there.
    var isOpen = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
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
            .animation(.key(isPressed: configuration.isPressed), value: configuration.isPressed)
    }
}

/// A key with only an icon.
struct RoundKey: View {
    var icon: String
    var label: String
    var size: CGFloat
    var action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: icon).roundKeyFace(size: size) }
            .buttonStyle(ShutterStyle())
            .accessibilityLabel(label)
    }
}

extension View {
    /// The look of a `RoundKey`, for what is not a plain button. It takes touches on at least 44 points.
    func roundKeyFace(size: CGFloat, isOn: Bool = false) -> some View {
        font(.system(size: size * 0.43, weight: .semibold))
            .foregroundStyle(isOn ? Color.card : .ink)
            .frame(width: size, height: size)
            .background(isOn ? LinearGradient.mainKey : .key, in: Circle())
            .raised(Circle())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

extension Animation {
    /// Down at once under the finger, and up again like a spring.
    static func key(isPressed: Bool) -> Animation { isPressed ? .easeOut(duration: 0.08) : .spring(duration: 0.3, bounce: 0.4) }
}

/// Picks one of a few values: a shallow well with one raised key, which slides to the chosen one.
struct Segments<Value: Hashable>: View {
    var options: [(value: Value, title: String)]
    @Binding var selection: Value
    /// Shown, but cannot be chosen now.
    var unavailable: Set<Value> = []
    /// Marks the chosen one with the colour of the film.
    var mark: Color?
    @Namespace private var places
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .scaledFont(15) { .latin($0, heavy: on) }
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.bottom, on && mark != nil ? 4 : 0)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .overlay(alignment: .bottom) { if on, let mark { FilmMark(color: mark).padding(.bottom, 4) } }
                        .foregroundStyle(on ? Color.ink : Color.mute)
                        .matchedGeometryEffect(id: option.value, in: places)
                        .tallerTouchArea(4)
                }
                .buttonStyle(.plain)
                .disabled(unavailable.contains(option.value))
                .opacity(unavailable.contains(option.value) ? 0.4 : 1)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .background {
            shape.fill(LinearGradient.key).raised(shape, isPressed: true).matchedGeometryEffect(id: selection, in: places, isSource: false)
        }
        .animation(reducesMotion ? nil : .smooth(duration: 0.3), value: selection)
        .padding(3)
        .sunken(RoundedRectangle(cornerRadius: 9))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Lies under the chosen one of a few words.
struct FilmMark: View {
    var color: Color
    var body: some View {
        Capsule().fill(color).strokeBorder(.black.opacity(0.25), lineWidth: 0.5).frame(width: 16, height: 3)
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
