import SwiftUI

/// What was just done, for a few seconds, with a way to take a deletion back. Over the viewing table also how saving goes,
/// which the page of a picture shows in its own place.
struct NoticeView: View {
    @Environment(Darkroom.self) private var room
    @Environment(Exporter.self) private var exporter

    /// What was deleted comes first, as it can only be taken back for a short time.
    private var text: String? {
        if let notice = room.notice { return notice.text }
        guard room.isViewing else { return nil }
        if exporter.isRunning { return exporter.progress.map { tr("正在保存 \("\(Int($0 * 100))%")") } ?? tr("正在做印样") }
        return exporter.result
    }
    private var isSaving: Bool { room.notice == nil && room.isViewing && exporter.isRunning }
    private var canUndo: Bool { room.notice?.deletion != nil }

    var body: some View {
        Group {
            if let text {
                HStack(spacing: 2) {
                    Text(text).scaledFont(14) { .system(size: $0, weight: .semibold) }.monospacedDigit()
                        .padding(EdgeInsets(top: 11, leading: 16, bottom: 11, trailing: canUndo || isSaving ? 6 : 16))
                    if isSaving {
                        key(tr("停")) { exporter.cancel() }
                    } else if canUndo {
                        key(tr("撤销")) { room.undoDeletion() }
                    }
                }
                .foregroundStyle(Color.ink)
                .background(LinearGradient.key, in: RoundedRectangle(cornerRadius: 12))
                .raised(RoundedRectangle(cornerRadius: 12))
                .environment(\.colorScheme, .dark)
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: text == nil)
        .task(id: isSaving ? nil : text.map { "\($0) \(String(describing: room.notice?.id))" }) {
            guard let text, !isSaving else { return }
            AccessibilityNotification.Announcement(text).post()
            // With VoiceOver it takes longer to get to the key.
            try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 20 : 6))
            if Task.isCancelled { return }
            if room.notice == nil { exporter.result = nil } else { room.notice = nil }
        }
    }

    private func key(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).scaledFont(14) { .system(size: $0, weight: .bold) }.foregroundStyle(Color(hex: 0xFFC800))
                .padding(.horizontal, 14).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
