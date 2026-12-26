import AVFoundation
import Observation
import UIKit

/// The back camera. Pictures go straight to the roll; nothing is shown until the roll is developed.
@MainActor @Observable
final class Camera: NSObject {
    enum State { case idle, running, denied, unavailable }
    private(set) var state = State.idle
    private(set) var isTaking = false

    /// 24 megapixels. Files of 48 are twice as large, and the app shows and exports at most 4096 pixels anyway.
    private static let maxPhotoWidth: Int32 = 5712

    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let output = AVCapturePhotoOutput()
    @ObservationIgnored private let queue = DispatchQueue(label: "darkbox.camera")
    @ObservationIgnored private var device: AVCaptureDevice?
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var receive: ((Data?) -> Void)?
    @ObservationIgnored private var captured: Data?
    /// Whether the camera should be on. It may still be starting, or finishing a picture.
    @ObservationIgnored private var isWanted = false

    func start() async {
        isWanted = true
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            state = .unavailable
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            state = .denied
            return
        }
        guard device != nil || setUp(camera) else {
            state = .unavailable
            return
        }
        guard isWanted else { return }
        let session = session
        await withCheckedContinuation { done in
            queue.async {
                if !session.isRunning { session.startRunning() }
                done.resume()
            }
        }
        if isWanted { state = .running } else { stop() }
    }

    private func setUp(_ camera: AVCaptureDevice) -> Bool {
        guard let input = try? AVCaptureDeviceInput(device: camera) else { return false }
        session.beginConfiguration()
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            return false
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        let sizes = camera.activeFormat.supportedMaxPhotoDimensions.filter { $0.width <= Self.maxPhotoWidth }
        if let largest = sizes.max(by: { $0.width < $1.width }) { output.maxPhotoDimensions = largest }
        rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        device = camera
        return true
    }

    /// Turns the camera off, after the picture being taken is finished.
    func stop() {
        isWanted = false
        guard !isTaking else { return }
        let session = session
        queue.async { if session.isRunning { session.stopRunning() } }
        if state == .running { state = .idle }
    }

    /// Calls `receive` once, with nil if the picture failed.
    func take(_ receive: @escaping (Data?) -> Void) {
        guard state == .running, !isTaking else { return }
        isTaking = true
        // The photo output only holds its delegate weakly, so this keeps the camera alive until the picture is done.
        self.receive = { data in
            receive(data)
            self.finishTaking()
        }
        let settings = output.availablePhotoCodecTypes.contains(.jpeg)
            ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg]) : AVCapturePhotoSettings()
        settings.maxPhotoDimensions = output.maxPhotoDimensions
        if let angle = rotation?.videoRotationAngleForHorizonLevelCapture, let c = output.connection(with: .video),
           c.isVideoRotationAngleSupported(angle) {
            c.videoRotationAngle = angle
        }
        output.capturePhoto(with: settings, delegate: self)
    }

    static let centre = CGPoint(x: 0.5, y: 0.5)

    /// Focuses and meters here until the next picture is taken. `point` is in the camera's own coordinates (0...1).
    func focus(at point: CGPoint) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
            device.focusPointOfInterest = point
            device.focusMode = .continuousAutoFocus
        }
        if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
            device.exposurePointOfInterest = point
            device.exposureMode = .continuousAutoExposure
        }
    }

    private func finishTaking() {
        receive = nil
        captured = nil
        isTaking = false
        focus(at: Self.centre)
        if !isWanted { stop() }
    }
}

extension Camera: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        Task { @MainActor in self.captured = data }
    }

    /// Always comes last, also when the capture was broken off and there is no picture.
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings,
                                 error: Error?) {
        Task { @MainActor in self.receive?(self.captured) }
    }
}
