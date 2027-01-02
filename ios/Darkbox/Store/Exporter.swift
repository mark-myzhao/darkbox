import Observation
import Photos
import SwiftUI

/// Writes finished pictures and developing videos to the photo library.
@MainActor @Observable
final class Exporter {
    private(set) var isRunning = false
    /// How far a long export is, or nil if there is nothing worth showing.
    private(set) var progress: Double?
    var result: String?
    private var task: Task<Void, Never>?

    func savePicture(_ job: RenderJob, from room: Darkroom) {
        run {
            let renderer = try Self.renderer()
            try await Self.savePicture(job, longEdge: room.settings.jpegLongEdge, renderer: renderer)
            room.markSaved(job.frame.id)
            return tr("成片已存到相册")
        }
    }

    /// Saves several pictures, one at a time.
    func savePictures(_ frames: [Frame], from room: Darkroom) {
        run { [weak self] in
            self?.progress = 0
            let renderer = try Self.renderer(), longEdge = room.settings.jpegLongEdge
            var failures = 0
            for (i, frame) in frames.enumerated() {
                if Task.isCancelled { return tr("已取消，前面 \(i - failures) 张已存到相册") }
                do {
                    let texture = try await room.texture(for: frame)
                    guard let job = room.finishedJob(for: frame, image: texture) else { throw DarkboxError.cannotRender }
                    try await Self.savePicture(job, longEdge: longEdge, renderer: renderer)
                    room.markSaved(frame.id)
                } catch DarkboxError.unreadableImage {
                    failures += 1
                }
                self?.progress = Double(i + 1) / Double(frames.count)
            }
            return failures == 0 ? tr("\(frames.count) 张都存到了相册") : tr("存了 \(frames.count - failures) 张，有 \(failures) 张打不开")
        }
    }

    /// Saves a roll as one picture, like a contact sheet. The circles are not on it.
    func saveSheet(of roll: Roll, from room: Darkroom) {
        run {
            let frames = room.frames(in: roll), (sheet, longEdge) = ContactSheetPicture.layout(aspects: frames.map(room.filmAspect))
            var pictures: [CGImage?] = []
            for frame in frames {
                try Task.checkCancellation()
                pictures.append(await room.slide(of: frame, longEdge: max(Slides.longEdge, Int(longEdge.rounded(.up)))))
            }
            let image = try ContactSheetPicture.draw(pictures, on: sheet, of: roll, date: frames.last?.date)
            let url = Self.file(roll.title.replacingOccurrences(of: " ", with: "") + "_sheet.jpg")
            try await Task.detached(priority: .userInitiated) {
                try ImageLoading.jpeg(image, quality: 0.92).write(to: url, options: .atomic)
            }.value
            try await Self.addToPhotos(url, type: .photo)
            let failures = pictures.filter { $0 == nil }.count
            return failures == 0 ? tr("印样已存到相册") : tr("印样已存到相册，有 \(failures) 张打不开")
        }
    }

    private static func savePicture(_ job: RenderJob, longEdge: Int, renderer: Renderer) async throws {
        let url = try await Task.detached(priority: .userInitiated) {
            try autoreleasepool {
                let (w, h) = job.outputSize(longEdge: longEdge)
                guard let image = try renderer.render(job, width: w, height: h).cgImage() else { throw DarkboxError.cannotRender }
                let url = Self.file(job.frame.name + ".jpg")
                try ImageLoading.jpeg(image, quality: 0.94).write(to: url, options: .atomic)
                return url
            }
        }.value
        try await addToPhotos(url, type: .photo)
    }

    func saveVideo(_ job: RenderJob, name: String, settings: VideoSettings) {
        run { [weak self] in
            self?.progress = 0
            let renderer = try Self.renderer(), url = Self.file(name + "_develop.mp4")
            let report: @Sendable (Double) -> Void = { p in Task { @MainActor in self?.progress = p } }
            let work = Task.detached(priority: .userInitiated) {
                try await VideoExport.writeLargestPossible(job, settings: settings, to: url, renderer: renderer, progress: report)
            }
            let longEdge = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            try await Self.addToPhotos(url, type: .video)
            if longEdge == settings.longEdge { return tr("视频已存到相册") }
            return tr("视频已存到相册。这台手机录不了所选尺寸，改用了 \(String(longEdge))")
        }
    }

    func cancel() { task?.cancel() }

    private func run(_ work: @escaping () async throws -> String) {
        guard !isRunning else { return }
        isRunning = true
        progress = nil
        result = nil
        UIApplication.shared.isIdleTimerDisabled = true      // a locked phone cannot draw
        task = Task {
            do {
                result = try await work()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch is CancellationError {
                result = tr("已取消")
            } catch {
                result = tr("没有保存成功：\(error.localizedDescription)")
            }
            isRunning = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private static func renderer() throws -> Renderer {
        guard let r = Renderer.shared else { throw DarkboxError.noGPU }
        return r
    }

    nonisolated private static func file(_ name: String) -> URL {
        URL.temporaryDirectory.appending(path: name.replacingOccurrences(of: "/", with: "-"))
    }

    nonisolated private static func addToPhotos(_ url: URL, type: PHAssetResourceType) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw DarkboxError.noPhotosAccess
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: type, fileURL: url, options: nil)
        }
    }
}
