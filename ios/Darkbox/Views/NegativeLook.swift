import SwiftUI

struct NegativeLook: View {
    @Environment(Darkroom.self) private var room
    @State private var open: AdjustmentKind? = .exposure

    var body: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    ForEach(AdjustmentKind.allCases) { k in
                        AdjustmentTile(kind: k, preview: room.previews.adjustments[k], badge: badge(k), selected: open == k) {
                            open = open == k ? nil : k
                            if room.pick != nil { room.setPick(nil) }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
            }
            if let open {
                Group {
                    if let key = open.key { slider(open, key) } else { calibrate }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func badge(_ k: AdjustmentKind) -> String {
        guard let f = room.frame else { return "" }
        if let key = k.key {
            let v = Int(f.adjustments[keyPath: key])
            return v == 0 ? "" : v > 0 ? "+\(v)" : "\(v)"
        }
        return f.pickedBase != nil || f.pickedGray != nil || f.ownColour ? "●" : ""
    }

    private func slider(_ k: AdjustmentKind, _ key: WritableKeyPath<Adjustments, Double>) -> some View {
        let value = Binding {
            room.frame?.adjustments[keyPath: key] ?? 0
        } set: { new in
            room.edit { $0.adjustments[keyPath: key] = new }
        }
        let tint: [Color]? = switch k {
        case .warmth: [Color(hex: 0x7FB2FF), Color(hex: 0xFFC800)]
        case .tint: [Color(hex: 0x5FD68B), Color(hex: 0xFF7AD1)]
        default: nil
        }
        return ScaleSlider(title: k.title, value: value, range: -100...100, step: 1, neutral: 0,
                           format: { ($0 > 0 ? "+" : "") + "\(Int($0))" }, tint: tint) { room.finishEdit() }
            .id(k)
    }

    private var calibrate: some View {
        RowOrColumn(spacing: 8) {
            dropper(tr("片基"), .base, room.frame?.pickedBase)
            dropper(tr("中性灰"), .gray, room.frame?.pickedGray)
            Button { room.editColour { $0.ownColour.toggle() } } label: { Text(tr("单独校色")).scaledFont(14) { .system(size: $0, weight: .semibold) } }
                .buttonStyle(KeyStyle(isOn: room.frame?.ownColour == true, height: 42))
                .accessibilityAddTraits(room.frame?.ownColour == true ? .isSelected : [])
        }
    }

    private func dropper(_ title: String, _ p: Pick, _ colour: [Double]?) -> some View {
        Button { room.togglePick(p) } label: {
            HStack(spacing: 7) {
                Image(systemName: "eyedropper").font(.system(size: 13, weight: .semibold))
                Text(title).scaledFont(14) { .system(size: $0, weight: .semibold) }
                if let c = colour {
                    Circle().fill(Color(red: c[0] / 255, green: c[1] / 255, blue: c[2] / 255))
                        .frame(width: 13)
                        .overlay(Circle().stroke(.gray, lineWidth: 1))
                }
            }
        }
        .buttonStyle(KeyStyle(isOn: room.pick == p, height: 42))
        .accessibilityValue(colour == nil ? "" : tr("已取色"))
        .accessibilityAddTraits(room.pick == p ? .isSelected : [])
    }
}

/// One setting, shown as this negative rendered at both ends of it.
struct AdjustmentTile: View {
    var kind: AdjustmentKind
    var preview: AdjustmentPreview?
    var badge: String
    var selected: Bool
    var action: () -> Void

    struct Half: Shape {
        func path(in r: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: r.width * 0.5 + r.height * 0.12, y: 0))
                $0.addLine(to: CGPoint(x: r.maxX, y: 0))
                $0.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                $0.addLine(to: CGPoint(x: r.width * 0.5 - r.height * 0.12, y: r.maxY))
                $0.closeSubpath()
            }
        }
    }
    struct Seam: Shape {
        func path(in r: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: r.width * 0.5 + r.height * 0.12, y: 0))
                $0.addLine(to: CGPoint(x: r.width * 0.5 - r.height * 0.12, y: r.maxY))
            }
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                ZStack {
                    Rectangle().fill(Color.rule)
                    if let preview {
                        picture(preview.low)
                        picture(preview.high).clipShape(Half())
                        Seam().stroke(.white, lineWidth: 1.5)
                    }
                }
                .frame(width: 98, height: 66).clipped()
                HStack(spacing: 4) {
                    Text(kind.title).scaledFont(13) { .system(size: $0, weight: .bold) }.lineLimit(1).minimumScaleFactor(0.55)
                    Spacer(minLength: 0)
                    Text(badge).scaledFont(12) { .latin($0, heavy: true) }.fixedSize()
                }
                .padding(.horizontal, 8)
                .frame(width: 98, height: 30)
                .foregroundStyle(Color.ink)
                .background(Color.card)
            }
            .smallPrint(isOn: selected)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)       // a tile cannot grow
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.title + (badge.isEmpty ? "" : "，" + badge))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func picture(_ i: CGImage) -> some View {
        Image(decorative: i, scale: 2).resizable().scaledToFill().frame(width: 98, height: 66).clipped()
    }
}
