import SwiftUI

/// A key with a visible lip that sinks when pressed.
struct KeyStyle: ButtonStyle {
    var selected = false
    var fill: Color?
    var height: CGFloat = 44
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let down = selected || configuration.isPressed
        configuration.label
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(fill != nil ? Color.filmBlack : selected ? Color.card : Color.ink)
            .background(fill ?? (selected ? Color.ink : Color.card), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.ink, lineWidth: 2))
            .offset(y: down ? 2 : 0)
            .background(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 4).fill(Color.ink).offset(y: 3)
            }
            .padding(.bottom, 3)
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.08), value: down)
    }
}

/// The one black button of a screen.
struct PrimaryStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.display(22))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Color.card)
            .background(Color.ink, in: RoundedRectangle(cornerRadius: 4))
            .offset(y: configuration.isPressed ? 2 : 0)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.ink.opacity(0.35)).offset(y: 4))
            .padding(.bottom, 4)
            .opacity(enabled ? 1 : 0.4)
    }
}

/// Picks one of a few values, drawn as one bar of joined keys.
struct Segments<Value: Hashable>: View {
    var options: [(value: Value, title: String)]
    @Binding var selection: Value
    var height: CGFloat = 42

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.value) { i, option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(.latin(15, heavy: on))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: height)
                        .foregroundStyle(on ? Color.card : Color.ink)
                        .background(on ? Color.ink : Color.card)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                if i < options.count - 1 { Rectangle().fill(Color.ink).frame(width: 2) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.ink, lineWidth: 2))
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.ink).offset(y: 3))
        .padding(.bottom, 3)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// A slider like an enlarger scale. Double tap goes back to the default.
struct ScaleSlider: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var neutral: Double
    var format: (Double) -> String
    var tint: [Color]?
    /// Called when a change is complete.
    var onSettle: () -> Void = {}
    @GestureState private var isDragging = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 15, weight: .medium))
                Spacer()
                if value != neutral {
                    Button { set(neutral); onSettle() } label: {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 13, weight: .semibold))
                            .frame(width: 32, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("复原\(title)")
                }
                Text(format(value)).font(.latin(15, heavy: true)).monospacedDigit()
            }
            .frame(height: 28)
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
                    .frame(width: w, height: 5).offset(x: 10, y: 12)
                    ForEach(0..<13) { i in
                        Rectangle().fill(Color.mute.opacity(i % 6 == 0 ? 0.9 : 0.45))
                            .frame(width: 1, height: i % 6 == 0 ? 8 : 5)
                            .offset(x: 10 + w * Double(i) / 12, y: 22)
                    }
                    RoundedRectangle(cornerRadius: 3).fill(Color.card)
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.ink, lineWidth: 2))
                        .overlay(Rectangle().fill(Color.ink).frame(width: 2, height: 12))
                        .frame(width: 20, height: 28)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.ink).offset(y: 3))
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
        }
        .foregroundStyle(Color.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(format(value))
        .accessibilityAdjustableAction { d in
            set(value + (d == .increment ? 1 : -1) * step * 5)
            onSettle()
        }
    }

    private func set(_ v: Double) {
        let snapped = (v / step).rounded() * step
        value = min(range.upperBound, max(range.lowerBound, snapped))
    }
}

/// Perforated line between sections, like the edge of a tear-off sheet.
struct Perforation: View {
    var body: some View {
        Line().stroke(Color.rule, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.1, 9])).frame(height: 4)
    }
    struct Line: Shape {
        func path(in r: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: 2, y: r.midY))
                $0.addLine(to: CGPoint(x: r.maxX - 2, y: r.midY))
            }
        }
    }
}

/// A film box: the identity of a camera roll.
struct FilmBox: View {
    var film: FilmStock
    var paper: PrintPaper
    var format: FilmFormat
    var locked = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading) {
                Text(film.label).font(.box(27, extra: true)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer()
                HStack(spacing: 8) {
                    Text(film.isNegative ? "负片" : "反转片")
                    if film.isNegative {
                        Rectangle().frame(width: 2, height: 13)
                        Text("\(paper.short) 相纸")
                    }
                    Spacer()
                    if locked { Image(systemName: "lock").accessibilityLabel("已锁定") }
                }
                .font(.system(size: 13, weight: .semibold))
            }
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 10, trailing: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 0) {
                Text(format.rawValue).font(.latin(12, heavy: true))
                Text("\(format.capacity)").font(.box(36, extra: true))
                Text("EXP").font(.latin(12, heavy: true))
            }
            .foregroundStyle(Sleeve.color(film.id))
            .frame(width: 80).frame(maxHeight: .infinity)
            .background(Color.filmBlack)
        }
        .foregroundStyle(Color.filmBlack)
        .frame(height: 98)
        .background(Sleeve.color(film.id))
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.3)).frame(height: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.filmBlack, lineWidth: 2))
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.ink.opacity(0.22)).offset(x: 4, y: 5))
        .accessibilityElement(children: .combine)
    }
}
