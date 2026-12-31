import AVFoundation

/// Hands on the live picture, and measures how far away the middle of it is.
/// Everything arrives on the main thread; the work per picture is small.
@MainActor
final class Rangefinder: NSObject {
    var scale = FocusScale()
    /// In metres. Nil where nothing can be measured, for example behind glass.
    private(set) var distance: Double?
    var showPicture: ((CVPixelBuffer) -> Void)?

    private let video = AVCaptureVideoDataOutput()
    private let depth = AVCaptureDepthDataOutput()
    var outputs: [AVCaptureOutput] { [video, depth] }

    override init() {
        super.init()
        video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        // As large as the screen. Buffers as large as the photos would be some 50 MB each.
        video.automaticallyConfiguresOutputBufferDimensions = false
        video.deliversPreviewSizedOutputBuffers = true
        video.setSampleBufferDelegate(self, queue: .main)
        depth.isFilteringEnabled = true
        depth.setDelegate(self, callbackQueue: .main)
    }

    func reset() { distance = nil }

    /// Adds the outputs to a session that already has its camera. Runs on the camera's queue.
    nonisolated static func connect(_ outputs: [AVCaptureOutput], to session: AVCaptureSession, camera: AVCaptureDevice) -> Bool {
        guard camera.isLockingFocusWithCustomLensPositionSupported, (try? camera.lockForConfiguration()) != nil else { return false }
        defer { camera.unlockForConfiguration() }
        if camera.activeFormat.supportedDepthDataFormats.isEmpty {
            func photoWidth(_ format: AVCaptureDevice.Format) -> Int32 { format.supportedMaxPhotoDimensions.map(\.width).max() ?? 0 }
            let formats = camera.formats.filter { !$0.supportedDepthDataFormats.isEmpty }
            guard let format = formats.max(by: { photoWidth($0) < photoWidth($1) }) else { return false }
            camera.activeFormat = format
        }
        session.beginConfiguration()
        for output in outputs where session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        if camera.activeDepthDataFormat == nil { camera.activeDepthDataFormat = camera.activeFormat.supportedDepthDataFormats.first }
        for output in outputs {
            if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }   // upright
        }
        return outputs.allSatisfy { !$0.connections.isEmpty }
    }

    /// The median depth in the middle of a map of 32-bit floats.
    nonisolated static func middle(of map: CVPixelBuffer) -> Double? {
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return nil }
        let width = CVPixelBufferGetWidth(map), height = CVPixelBufferGetHeight(map), reach = max(1, min(width, height) / 16)
        var depths: [Float] = []
        for y in (height / 2 - reach)..<(height / 2 + reach) {
            let row = (base + y * CVPixelBufferGetBytesPerRow(map)).assumingMemoryBound(to: Float.self)
            for x in (width / 2 - reach)..<(width / 2 + reach) where row[x].isFinite && row[x] > 0 { depths.append(row[x]) }
        }
        return depths.isEmpty ? nil : Double(depths.sorted()[depths.count / 2])
    }
}

extension Rangefinder: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureDepthDataOutputDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let picture = sample.imageBuffer else { return }
        MainActor.assumeIsolated { showPicture?(picture) }
    }

    nonisolated func depthDataOutput(_ output: AVCaptureDepthDataOutput, didOutput depth: AVDepthData, timestamp: CMTime,
                                     connection: AVCaptureConnection) {
        let map = depth.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32).depthDataMap
        let new = Self.middle(of: map)
        MainActor.assumeIsolated { distance = new }
    }
}
