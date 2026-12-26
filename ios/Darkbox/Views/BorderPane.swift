import SwiftUI

struct BorderPane: View {
    @Environment(Darkroom.self) private var room
    @State private var more = false

    var body: some View {
        @Bindable var room = room
        VStack(spacing: 16) {
            Segments(options: [(.none, "无边"), (.thin, "细黑边"), (.film, "胶片片边")], selection: $room.settings.border.style)
            if room.settings.border.style != .none {
                ScaleSlider(title: "宽度", value: Binding { room.settings.border.width * 100 } set: { room.settings.border.width = $0 / 100 },
                            range: 0...100, step: 1, neutral: room.settings.border.style == .thin ? 35 : 80, format: { "\(Int($0))" })
            }
            if room.settings.border.style == .film {
                MoreDivider(open: $more)
                if more {
                    LabeledRow(title: "画幅") {
                        Segments(options: [(.auto, "自动"), (.f135, "135"), (.f120, "120")], selection: $room.settings.border.format)
                    }
                    LabeledRow(title: "字体") {
                        Segments(options: [(.pixel, "点阵字"), (.wide, "宽体字")], selection: $room.settings.border.face)
                    }
                    LabeledRow(title: "片边字") {
                        TextField(room.frame.map(room.label(of:)) ?? "", text: label)
                            .font(.latin(15)).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.done)
                            .padding(.horizontal, 12).frame(height: 42)
                            .background(Color.card, in: RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.ink, lineWidth: 2))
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

struct MoreDivider: View {
    @Binding var open: Bool
    var body: some View {
        Button { withAnimation(.snappy) { open.toggle() } } label: {
            HStack(spacing: 8) {
                Text("更多").font(.system(size: 14, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0))
                Rectangle().fill(Color.rule).frame(height: 1)
            }
            .foregroundStyle(Color.mute).frame(height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
