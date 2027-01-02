import SwiftUI

/// The questions before a whole roll is deleted, or anything for good.
extension View {
    func asksToDelete(_ roll: Binding<Roll?>) -> some View { modifier(DeletionQuestion(roll: roll)) }
    func asksToPurge(_ deletions: Binding<[Deletion]?>) -> some View { modifier(PurgeQuestion(deletions: deletions)) }
}

private struct DeletionQuestion: ViewModifier {
    @Environment(Darkroom.self) private var room
    @Binding var roll: Roll?

    func body(content: Content) -> some View {
        content.confirmationDialog(roll.map(question) ?? "", isPresented: $roll.isSet(), titleVisibility: .visible, presenting: roll) { roll in
            Button(tr("删除这一卷"), role: .destructive) { room.deleteRoll(roll) }
            Button(tr("取消"), role: .cancel) {}
        }
    }

    /// Says what would be missed: the circled pictures, and those that are only in the app.
    private func question(_ roll: Roll) -> String {
        let frames = room.frames(in: roll), circled = frames.filter(\.isCircled).count, unsaved = frames.filter { $0.isSaved == false }.count
        return [tr("删除「\(roll.title)」和里面的 \(frames.count + roll.shots.count) 张？"),
                circled > 0 ? tr("圈了 \(circled) 张。") : nil,
                unsaved > 0 ? tr("\(unsaved) 张还没保存过。") : nil,
                tr("\(Deletion.days) 天内可以找回。")].compactMap { $0 }.joined(separator: "\n")
    }
}

private struct PurgeQuestion: ViewModifier {
    @Environment(Darkroom.self) private var room
    @Binding var deletions: [Deletion]?

    func body(content: Content) -> some View {
        content.confirmationDialog(tr("彻底删除 \(deletions?.pictureCount ?? 0) 张？删掉后找不回来。"), isPresented: $deletions.isSet(),
                                   titleVisibility: .visible, presenting: deletions) { deletions in
            Button(tr("彻底删除"), role: .destructive) { room.purge(deletions) }
            Button(tr("取消"), role: .cancel) {}
        }
    }
}

extension [Deletion] {
    var pictureCount: Int { reduce(0) { $0 + $1.count } }
}

extension Binding {
    /// Whether there is a value. Setting it to false takes the value away.
    func isSet<Wrapped>() -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool> { wrappedValue != nil } set: { if !$0 { wrappedValue = nil } }
    }
}
