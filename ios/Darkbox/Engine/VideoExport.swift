import AVFoundation

/// Writes the developing animation frame by frame, so its quality does not depend on how fast the phone is.
enum VideoExport {
    static let fps: Int32 = 30

    /// Not every phone can encode the largest sizes, so when the encoder fails it is tried again one size down.
    /// Returns the long edge that worked.
    static func writeLargestPossible(_ job: RenderJob, settings: VideoSettings, to url: URL, renderer: Renderer,
                                     progress: @escaping @Sendable (Double) -> Void) async throws -> Int {
        var settings = settings
        while true {
            do {
                try await write(job, settings: settings, to: url, renderer: renderer, progress: progress)
                return settings.longEdge
            } catch DarkboxError.cannotWriteVideo {
                guard let smaller = [2160, 1440].first(where: { $0 < settings.longEdge }) else { throw DarkboxError.cannotWriteVideo }
                settings.longEdge = smaller
            }
        }
    }

    static func write(_ job: RenderJob, settings: VideoSettings, to url: URL, renderer: Renderer,
                      progress: @escaping @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        let (w, h) = job.outputSize(longEdge: settings.longEdge)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // H.264 plays everywhere but tops out at 4096 x 2304.
        let codec: AVVideoCodecType = max(w, h) <= 4096 && min(w, h) <= 2304 ? .h264 : .hevc
        let rate = min(60_000_000, 14_000_000 * pow(Double(max(w, h)) / 1440, 2))
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(rate)],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        guard writer.canAdd(input) else { throw DarkboxError.cannotWriteVideo }
        writer.add(input)
        guard writer.startWriting() else { throw failure(of: writer) }
        writer.startSession(atSourceTime: .zero)
        let moving = Int(settings.duration * Double(fps)), total = moving + 5      // rest on the finished picture briefly
        do {
            for i in 0..<total {
                try Task.checkCancellation()
                while !input.isReadyForMoreMediaData {
                    if writer.status == .failed { throw failure(of: writer) }
                    try await Task.sleep(for: .milliseconds(4))
                }
                var step = job
                step.dissolve = settings.dissolve
                step.time = Timeline.clipTime(progress: min(1, Double(i) / Double(moving)), duration: settings.duration,
                                              fromNegative: settings.fromNegative)
                // A large frame is about 45 MB, so it has to be let go before the next one.
                try autoreleasepool {
                    var buffer: CVPixelBuffer?
                    if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
                    guard let buffer else { throw failure(of: writer) }
                    try renderer.render(step, into: buffer)
                    guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps)) else {
                        throw failure(of: writer)
                    }
                }
                progress(Double(i + 1) / Double(total))
            }
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure(of: writer) }
    }

    /// A full disk or a trip to the background is not the encoder's fault, so those errors are passed on as they are.
    private static func failure(of writer: AVAssetWriter) -> Error {
        if let error = writer.error as? AVError, [.diskFull, .operationInterrupted].contains(error.code) { return error }
        return DarkboxError.cannotWriteVideo
    }
}
