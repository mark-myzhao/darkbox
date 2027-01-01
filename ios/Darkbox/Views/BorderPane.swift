import SwiftUI

struct BorderPane: View {
    @Environment(Darkroom.self) private var room
    @State private var more = false

    var body: some View {
        @Bindable var room = room
        VStack(spacing: 10) {
            Segments(options: [(.none, tr("无边")), (.thin, tr("细黑边")), (.film, tr("胶片片边"))], selection: $room.settings.border.style)
            if room.settings.border.style != .none {
                ScaleSlider(title: tr("宽度"), value: Binding { room.settings.border.width * 100 } set: { room.settings.border.width = $0 / 100 },
                            range: 0...100, step: 1, neutral: room.settings.border.style == .thin ? 35 : 90, format: { "\(Int($0))" })
            }
            if room.settings.border.style == .film {
                Fold(open: $more)
                if more {
                    LabeledRow(title: tr("画幅")) {
                        Segments(options: [(.auto, tr("自动")), (.f135, "135"), (.f120, "120")], selection: $room.settings.border.format)
                    }
                    LabeledRow(title: tr("字体")) {
                        Segments(options: [(.pixel, tr("点阵字")), (.wide, tr("宽体字"))], selection: $room.settings.border.face)
                    }
                    LabeledRow(title: tr("片边字")) {
                        TextField(room.frame.map(room.label(of:)) ?? "", text: label)
                            .scaledFont(15) { .latin($0) }.textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.done)
                            .padding(.horizontal, 12).frame(minHeight: 42)
                            .sunken(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private var label: Binding<String> {
        Binding { room.settings.border.label } set: { room.settings.border.label = String($0.prefix(24)) }
    }
}

/// A line that opens what is needed less often.
struct Fold: View {
    @Binding var open: Bool
    var body: some View {
        Button { withAnimation(.snappy) { open.toggle() } } label: {
            HStack(spacing: 8) {
                Text(tr("更多")).scaledFont(14) { .system(size: $0, weight: .medium) }
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0))
                Rectangle().fill(Color.edge).frame(height: 1)
            }
            .foregroundStyle(Color.mute).frame(minHeight: 32).tallerTouchArea(6)
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? tr("已展开") : tr("已收起"))
    }
}
