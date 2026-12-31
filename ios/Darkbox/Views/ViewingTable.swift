import SwiftUI

/// A lit table with every picture on this side as a piece of film, day by day.
struct ViewingTable: View {
    @Environment(Darkroom.self) private var room
    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible())]

    var body: some View {
        let days = room.viewingDays
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(days) { day in
                    Section {
                        ForEach(day.frames) { Slide(frame: $0) }
                    } header: {
                        DayMark(date: day.id)
                    }
                }
            }
            .padding(EdgeInsets(top: 4, leading: 14, bottom: 30, trailing: 14))
        }
        .overlay {
            if let note = room.problem ?? (days.isEmpty ? "还没有照片" : nil) {
                Text(note).font(.system(size: 15, weight: .medium)).foregroundStyle(Color.filmBlack.opacity(0.7))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(LinearGradient.ivory, in: RoundedRectangle(cornerRadius: 7))
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { LinearGradient.lamp.ignoresSafeArea() }
        .accessibilityAction(.escape) { room.stopViewing() }
    }
}

private struct DayMark: View {
    var date: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(date.formatted(.verbatim("\(month: .twoDigits).\(day: .twoDigits)", timeZone: .current, calendar: .current)))
                .font(.latin(24, heavy: true))
            Text(date.formatted(.verbatim("\(year: .defaultDigits)", timeZone: .current, calendar: .current)))
                .font(.latin(13, heavy: true)).opacity(0.5)
        }
        .foregroundStyle(Color.filmBlack)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(date: .long, time: .omitted))
        .accessibilityAddTraits(.isHeader)
    }
}

/// One piece of film.
private struct Slide: View {
    @Environment(Darkroom.self) private var room
    var frame: Frame
    @State private var picture: CGImage?

    var body: some View {
        let number = room.number(of: frame)
        Button { room.view(frame) } label: {
            // Square whatever the film's shape, so that nothing moves when a picture comes.
            Color.clear.aspectRatio(1, contentMode: .fit).overlay {
                if let picture {
                    Image(decorative: picture, scale: 3).resizable().scaledToFit()
                        .shadow(color: .black.opacity(0.28), radius: 3, y: 2)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(room.label(of: frame))，第 \(number) 张" + (frame.exposure == nil ? "" : "，还没冲扫"))
        .task(id: frame) {
            let new = await room.slides.picture(of: frame, label: room.label(of: frame), number: number)
            if let new, !Task.isCancelled { withAnimation(.easeOut(duration: 0.15)) { picture = new } }
        }
        .onDisappear { picture = nil }      // a long table must not keep them all in memory
    }
}
