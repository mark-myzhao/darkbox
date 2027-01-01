import SwiftUI

struct ExportPane: View {
    @Environment(Darkroom.self) private var room
    @Environment(Exporter.self) private var exporter
    @AppStorage("exportsVideo") private var isVideo = false
    @State private var more = false
    @ScaledMetric private var percentWidth = 46.0
    @ScaledMetric private var cancelWidth = 76.0
    private let sizes = [(4096, "4096"), (2880, "2880"), (2160, "2160"), (1440, "1440")]

    var body: some View {
        @Bindable var room = room
        VStack(spacing: 8) {
            Segments(options: [(false, tr("成片")), (true, tr("视频"))], selection: $isVideo).disabled(exporter.isRunning)
            if let result = exporter.result {
                Text(result).scaledFont(13) { .system(size: $0) }.foregroundStyle(Color.mute).frame(maxWidth: .infinity, alignment: .leading)
            }
            if isVideo {
                LabeledRow(title: tr("时长")) { Segments(options: [(3.0, tr("3 秒")), (6.0, tr("6 秒"))], selection: $room.settings.video.duration) }
                LabeledRow(title: tr("尺寸")) { Segments(options: sizes, selection: $room.settings.video.longEdge) }
            } else {
                LabeledRow(title: tr("尺寸")) { Segments(options: sizes, selection: $room.settings.jpegLongEdge) }
            }
            action
            if isVideo {
                Fold(open: $more)
                if more {
                    LabeledRow(title: tr("反转")) {
                        Segments(options: [(false, tr("印相")), (true, tr("溶解"))], selection: $room.settings.video.dissolve)
                    }
                    LabeledRow(title: tr("开场")) {
                        Segments(options: [(false, tr("潜影")), (true, tr("负片"))], selection: $room.settings.video.fromNegative)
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
                Text("\(Int(progress * 100))%").scaledFont(15) { .latin($0, heavy: true) }.monospacedDigit().lineLimit(1).frame(width: percentWidth)
                Button { exporter.cancel() } label: { Text(tr("取消")).scaledFont(15) { .system(size: $0, weight: .semibold) }.lineLimit(1) }
                    .buttonStyle(KeyStyle()).frame(width: cancelWidth)
            }
            .frame(minHeight: PrimaryStyle.height)
        } else {
            RowOrColumn(spacing: 12) {
                Button(action: save) {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.to.line").font(.system(size: 17, weight: .semibold))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(isVideo ? tr("保存视频") : tr("保存成片"))
                            if !isVideo, let j = room.finishedJob() {
                                let (w, h) = j.outputSize(longEdge: room.settings.jpegLongEdge)
                                Text(verbatim: "JPG \(w) × \(h)").scaledFont(11) { .latin($0) }.opacity(0.75)
                            }
                        }
                    }
                }
                .buttonStyle(PrimaryStyle())
                .disabled(exporter.isRunning || room.image == nil)
                if !isVideo, room.strip.count > 1 {
                    Button(tr("保存整卷 \(room.strip.count) 张")) {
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
