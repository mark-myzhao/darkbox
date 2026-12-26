import Observation
import Photos
import SwiftUI

/// Writes finished pictures and developing videos to the photo library.
@MainActor @Observable
final class Exporter {
    private(set) var isRunning = false
    private(set) var progress = 0.0
    var result: String?
    private var task: Task<Void, Never>?

    func savePicture(_ job: RenderJob, name: String, longEdge: Int) {
        run {
            let renderer = try Self.renderer()
            let url = try await Task.detached(priority: .userInitiated) {
                let (w, h) = job.outputSize(longEdge: longEdge)
                guard let image = try renderer.render(job, width: w, height: h).cgImage() else { throw DarkboxError.cannotRender }
                let url = Self.file(name + ".jpg")
                try ImageLoading.jpeg(image, quality: 0.94).write(to: url, options: .atomic)
                return url
            }.value
            try await Self.addToPhotos(url, type: .photo)
            return "成片已存到相册"
        }
    }

    func saveVideo(_ job: RenderJob, name: String, settings: VideoSettings) {
        run { [weak self] in
            let renderer = try Self.renderer(), url = Self.file(name + "_develop.mp4")
            let report: @Sendable (Double) -> Void = { p in Task { @MainActor in self?.progress = p } }
            let work = Task.detached(priority: .userInitiated) {
                try await VideoExport.writeLargestPossible(job, settings: settings, to: url, renderer: renderer, progress: report)
            }
            let longEdge = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            try await Self.addToPhotos(url, type: .video)
            if longEdge == settings.longEdge { return "视频已存到相册" }
            return "视频已存到相册。这台手机录不了所选尺寸，改用了 \(longEdge)"
        }
    }

    func cancel() { task?.cancel() }

    private func run(_ work: @escaping () async throws -> String) {
        guard !isRunning else { return }
        isRunning = true
        progress = 0
        result = nil
        UIApplication.shared.isIdleTimerDisabled = true      // a locked phone cannot draw
        task = Task {
            do {
                result = try await work()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch is CancellationError {
                result = "已取消"
            } catch {
                result = "没有保存成功：\(error.localizedDescription)"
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
