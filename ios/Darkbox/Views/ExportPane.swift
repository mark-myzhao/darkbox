import SwiftUI

struct ExportPane: View {
    @Environment(Darkroom.self) private var room
    @Environment(Exporter.self) private var exporter
    @AppStorage("exportsVideo") private var isVideo = false
    @State private var more = false
    private let sizes = [(4096, "4096"), (2880, "2880"), (2160, "2160"), (1440, "1440")]

    var body: some View {
        @Bindable var room = room
        VStack(spacing: 8) {
            Segments(options: [(false, "成片"), (true, "视频")], selection: $isVideo).disabled(exporter.isRunning)
            if let result = exporter.result {
                Text(result).font(.system(size: 13)).foregroundStyle(Color.mute).frame(maxWidth: .infinity, alignment: .leading)
            }
            if isVideo {
                LabeledRow(title: "时长") { Segments(options: [(3.0, "3 秒"), (6.0, "6 秒")], selection: $room.settings.video.duration) }
                LabeledRow(title: "尺寸") { Segments(options: sizes, selection: $room.settings.video.longEdge) }
            } else {
                LabeledRow(title: "尺寸") { Segments(options: sizes, selection: $room.settings.jpegLongEdge) }
            }
            action
            if isVideo {
                Fold(open: $more)
                if more {
                    LabeledRow(title: "反转") {
                        Segments(options: [(false, "印相"), (true, "溶解")], selection: $room.settings.video.dissolve)
                    }
                    LabeledRow(title: "开场") {
                        Segments(options: [(false, "潜影"), (true, "负片")], selection: $room.settings.video.fromNegative)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .onChange(of: room.frameID) { exporter.result = nil }
    }

    @ViewBuilder private var action: some View {
        if exporter.isRunning, let progress = exporter.progress {
            HStack(spacing: 12) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.well)
                        Rectangle().fill(Color.ink).frame(width: g.size.width * progress)
                    }
                }
                .frame(height: 8)
                Text("\(Int(progress * 100))%").font(.latin(15, heavy: true)).monospacedDigit().frame(width: 46)
                Button { exporter.cancel() } label: { Text("取消").font(.system(size: 15, weight: .semibold)) }
                    .buttonStyle(KeyStyle()).frame(width: 76)
            }
            .frame(height: 54)
        } else {
            HStack(spacing: 12) {
                Button(action: save) {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.to.line").font(.system(size: 17, weight: .semibold))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(isVideo ? "保存视频" : "保存成片")
                            if !isVideo, let j = room.finishedJob() {
                                let (w, h) = j.outputSize(longEdge: room.settings.jpegLongEdge)
                                Text(verbatim: "JPG \(w) × \(h)").font(.latin(11)).opacity(0.75)
                            }
                        }
                    }
                }
                .buttonStyle(PrimaryStyle())
                .disabled(exporter.isRunning || room.image == nil)
                if !isVideo, room.strip.count > 1 {
                    Button("保存整卷 \(room.strip.count) 张") {
                        room.playback.stop()
                        exporter.saveRoll(room.strip, from: room)
                    }
                    .buttonStyle(PrimaryStyle(isFilled: false))
                    .disabled(exporter.isRunning || room.isBusy)
                }
            }
        }
    }

    private func save() {
        room.playback.stop()
        guard let job = room.finishedJob(), let f = room.frame else { return }
        if isVideo {
            exporter.saveVideo(job, name: f.name, settings: room.settings.video)
        } else {
            exporter.savePicture(job, name: f.name, longEdge: room.settings.jpegLongEdge)
        }
    }
}
