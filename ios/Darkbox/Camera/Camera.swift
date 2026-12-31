import AVFoundation
import Observation
import UIKit

/// The back camera. Pictures go straight to the roll; only the negative is shown until the roll is developed.
@MainActor @Observable
final class Camera: NSObject {
    enum State { case idle, running, denied, unavailable }
    private(set) var state = State.idle
    private(set) var isTaking = false
    /// What the camera sees along its long side, in degrees.
    private(set) var fieldOfView = 0.0
    private(set) var sensorAspect = 4.0 / 3

    /// Focusing by hand. iOS does not tell how far out of focus the picture is, so autofocus looks for the right lens
    /// position first, and the lens then goes back to where the ring stands. The finder shows how far the two are apart.
    var isRingWanted = false {
        didSet {
            guard isRingWanted != oldValue, state == .running else { return }
            state = .idle       // no pictures while the session changes
            Task { if isWanted { await start() } }
        }
    }
    var hasFocusRing: Bool { isRingWanted && canFocusByHand }
    private(set) var canFocusByHand = false
    /// Where the ring and the sharp picture are, from 0 (nearest) to 1. The sharp one is nil while it is not known.
    private(set) var ring: Double?
    private(set) var sharp: Double?
    /// Gets the live picture while there is a focus ring.
    @ObservationIgnored var showPicture: ((CVPixelBuffer) -> Void)?

    /// 24 megapixels. Files of 48 are twice as large, and the app shows and exports at most 4096 pixels anyway.
    private static let maxPhotoWidth: Int32 = 5712

    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let output = AVCapturePhotoOutput()
    /// The live picture for the app's own finder. It is only in the session while there is a focus ring, so that
    /// shooting with autofocus costs nothing extra.
    @ObservationIgnored private let video = AVCaptureVideoDataOutput()
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var isLensMoving = false
    @ObservationIgnored private var lensMoved = Date.distantPast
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
        let session = session, output = output, video = video, hasFocusRing = hasFocusRing
        await withCheckedContinuation { done in
            queue.async {
                Self.prepare(session, output, video, forFocusRing: hasFocusRing)
                if !session.isRunning { session.startRunning() }
                done.resume()
            }
        }
        guard isWanted else { return stop() }
        guard hasFocusRing == self.hasFocusRing else { return await start() }       // changed meanwhile
        state = .running
        startFocusing()
    }

    /// Runs on the camera's queue.
    nonisolated private static func prepare(_ session: AVCaptureSession, _ output: AVCapturePhotoOutput, _ video: AVCaptureVideoDataOutput,
                                            forFocusRing hasFocusRing: Bool) {
        if session.outputs.contains(video) != hasFocusRing {
            session.beginConfiguration()
            if !hasFocusRing { session.removeOutput(video) } else if session.canAddOutput(video) { session.addOutput(video) }
            session.commitConfiguration()
        }
        // This takes a picture from just before the shutter was pressed, when the lens may still have been elsewhere.
        output.isZeroShutterLagEnabled = output.isZeroShutterLagSupported && !hasFocusRing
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
        fieldOfView = Double(camera.activeFormat.videoFieldOfView)
        let size = CMVideoFormatDescriptionGetDimensions(camera.activeFormat.formatDescription)
        sensorAspect = Double(max(size.width, size.height)) / Double(max(1, min(size.width, size.height)))
        let sizes = camera.activeFormat.supportedMaxPhotoDimensions.filter { $0.width <= Self.maxPhotoWidth }
        if let largest = sizes.max(by: { $0.width < $1.width }) { output.maxPhotoDimensions = largest }
        rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        device = camera
        canFocusByHand = camera.isLockingFocusWithCustomLensPositionSupported && camera.isFocusModeSupported(.autoFocus)
            && camera.isFocusPointOfInterestSupported
        // The camera's own format and as large as the screen, which saves converting and copying every picture.
        video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        video.automaticallyConfiguresOutputBufferDimensions = false
        video.deliversPreviewSizedOutputBuffers = true
        video.setSampleBufferDelegate(self, queue: .main)
        return true
    }

    /// A phone call or a crash of the media services can stop the session. This brings it back.
    func restartIfStopped() async {
        if isWanted, !session.isRunning { await start() }
    }

    /// How much of the largest crop the lens sees, or nil while the camera's optics are not known.
    func scale(focalLength: Int, format: FilmFormat) -> Double? {
        guard fieldOfView > 0 else { return nil }
        return Lens.scale(focalLength: focalLength, format: format, fieldOfView: fieldOfView, sensorAspect: sensorAspect)
    }

    /// Turns the camera off, after the picture being taken is finished.
    func stop() {
        isWanted = false
        endSearch()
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
        if hasFocusRing {
            Task {
                await bringLensToRing()
                capture()
            }
        } else {
            capture()
        }
    }

    private func capture() {
        // Taking a picture while a phone call holds the camera would crash the app.
        guard session.isRunning, output.connection(with: .video)?.isActive == true else {
            receive?(nil)
            return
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

    /// Focuses and meters here until the next picture is taken. With a focus ring, only the middle counts for focus. `point` is in the camera's own coordinates (0...1).
    func focus(at point: CGPoint) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        if hasFocusRing {
            findSharp(with: device)
        } else if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
            device.focusPointOfInterest = point
            device.focusMode = .continuousAutoFocus
        }
        if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
            device.exposurePointOfInterest = point
            device.exposureMode = .continuousAutoExposure
        }
    }

    // MARK: Focusing by hand

    private func startFocusing() {
        endSearch()
        isLensMoving = false
        if !hasFocusRing {
            ring = nil
            sharp = nil
        }
        if let device, (try? device.lockForConfiguration()) != nil {
            device.isSubjectAreaChangeMonitoringEnabled = hasFocusRing
            device.unlockForConfiguration()
        }
        focus(at: Self.centre)
    }

    /// Lets autofocus find the sharp position for the middle of the finder, then puts the lens back.
    private func findSharp(with device: AVCaptureDevice) {
        guard !isTaking else { return }
        endSearch()
        sharp = nil
        search = Task {
            guard !Task.isCancelled else { return }
            guard (try? device.lockForConfiguration()) != nil else {
                search = nil
                return
            }
            device.focusPointOfInterest = Self.centre
            device.focusMode = .autoFocus       // changes to locked when it is done
            device.unlockForConfiguration()
            let start = Date.now
            repeat {
                guard (try? await Task.sleep(for: .milliseconds(30))) != nil else { return }
            } while device.focusMode == .autoFocus && start.timeIntervalSinceNow > -1.5
            guard !Task.isCancelled else { return }
            let found = Double(device.lensPosition)
            search = nil
            isLensMoving = false
            if device.focusMode != .autoFocus { sharp = found }
            turnRing(to: ring ?? found)
        }
    }

    private func endSearch() {
        search?.cancel()
        search = nil
    }

    /// The picture is taken where the ring stands, also if autofocus was still looking. Waits for the lens half a second at most.
    private func bringLensToRing() async {
        if ring == nil { await search?.value }      // the first search also gives the ring its place
        if search != nil {
            endSearch()
            isLensMoving = false
        }
        moveLens()
        let start = Date.now
        while isLensMoving, start.timeIntervalSinceNow > -0.5 { try? await Task.sleep(for: .milliseconds(5)) }
    }

    func turnRing(to position: Double) {
        guard hasFocusRing else { return }
        ring = min(1, max(0, position))
        if search == nil { moveLens() }     // otherwise the lens goes there after the search
    }

    /// Sends the lens to the ring. A finger turns the ring faster than the lens moves, so only one move is under way,
    /// and the next one goes to where the ring stands by then.
    private func moveLens() {
        guard !isLensMoving, let ring, let device, (try? device.lockForConfiguration()) != nil else { return }
        isLensMoving = true
        lensMoved = .now
        device.setFocusModeLocked(lensPosition: Float(ring)) { [weak self] _ in
            Task { @MainActor in self?.lensArrived(at: ring) }
        }
        device.unlockForConfiguration()
    }

    private func lensArrived(at position: Double) {
        isLensMoving = false
        if ring != position, search == nil, hasFocusRing { moveLens() }
    }

    /// Another subject needs another lens position. A moving lens also changes the picture, so what
    /// comes just after it is ignored, or looking for the sharp position would never end. A tap on the finder always looks again.
    func subjectChanged() {
        if hasFocusRing, state == .running, !isTaking, search == nil, lensMoved.timeIntervalSinceNow < -0.7 { focus(at: Self.centre) }
    }

    /// From the sharp position to the ring. Negative is focused too near. Nil while the sharp position is not known.
    var defocus: Double? {
        if let ring, let sharp { ring - sharp } else { nil }
    }

    #if DEBUG
    var readings: String {
        func text(_ value: Double?) -> String { value.map { String(format: "%.3f", $0) } ?? "-" }
        return "ring \(text(ring))  sharp \(text(sharp))"
    }
    #endif

    private func finishTaking() {
        receive = nil
        captured = nil
        isTaking = false
        focus(at: Self.centre)
        if !isWanted { stop() }
    }
}

extension Camera: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let picture = sample.imageBuffer else { return }
        MainActor.assumeIsolated { showPicture?(picture) }      // the queue is the main one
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
