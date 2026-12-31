import AVFoundation
import Observation
import OSLog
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
    /// Focusing by hand needs a distance to compare the lens with. Only the LiDAR scanner of the Pro phones measures one.
    private(set) var canFocusByHand = true
    /// Whether the camera now in use is focused by hand.
    private(set) var hasFocusRing = false
    /// Where the focus ring stands, from 0 (nearest) to 1. Nil until autofocus has found its starting place.
    private(set) var ring: Double?

    /// 24 megapixels. Files of 48 are twice as large, and the app shows and exports at most 4096 pixels anyway.
    nonisolated private static let maxPhotoWidth: Int32 = 5712

    private static let hasLiDAR = AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back) != nil

    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private(set) lazy var rangefinder = Rangefinder()
    @ObservationIgnored private var output: AVCapturePhotoOutput?
    @ObservationIgnored private let queue = DispatchQueue(label: "darkbox.camera")
    @ObservationIgnored private var device: AVCaptureDevice?
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var receive: ((Data?) -> Void)?
    @ObservationIgnored private var captured: Data?
    /// Whether the camera should be on. It may still be starting, or finishing a picture.
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var isByHand = false

    func start(byHand: Bool) async {
        isWanted = true
        isByHand = byHand
        ring = nil
        if let folder = UserDefaults.standard.string(forKey: "fixtures"), let image = UIImage(contentsOfFile: folder + "/photo.png") {
            fieldOfView = 69.4; hasFocusRing = byHand; state = .running
            ring = UserDefaults.standard.double(forKey: "ring"); rangefinder.distance = 1.2
            try? await Task.sleep(for: .seconds(2))
            var b: CVPixelBuffer?
            CVPixelBufferCreate(nil, 1080, 1440, kCVPixelFormatType_32BGRA, [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &b)
            CVPixelBufferLockBaseAddress(b!, [])
            let c = CGContext(data: CVPixelBufferGetBaseAddress(b!), width: 1080, height: 1440, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b!), space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            let k = max(1080 / image.size.width, 1440 / image.size.height), w = image.size.width * k, h = image.size.height * k
            c.draw(image.cgImage!, in: CGRect(x: (1080 - w) / 2, y: (1440 - h) / 2, width: w, height: h))
            CVPixelBufferUnlockBaseAddress(b!, [])
            rangefinder.showPicture?(b!)
            return
        }
        guard let camera = AVCaptureDevice.default(byHand ? .builtInLiDARDepthCamera : .builtInWideAngleCamera, for: .video, position: .back) else {
            state = .unavailable
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            state = .denied
            return
        }
        guard isWanted, isByHand == byHand else { return }
        if device != camera { state = .idle }
        let session = session, extras = byHand ? rangefinder.outputs : []
        let output = await withCheckedContinuation { done in
            queue.async {
                let output = Self.setUp(camera, in: session, extras: extras)
                if output != nil, !session.isRunning { session.startRunning() }
                done.resume(returning: output)
            }
        }
        guard isByHand == byHand else { return }        // changed meanwhile, and starting again
        guard let output else {
            if byHand {
                Logger().error("Cannot focus by hand with \(camera.activeFormat)")
                canFocusByHand = false
            } else {
                state = .unavailable
            }
            return
        }
        if self.output !== output { adopt(camera, output) }
        guard isWanted else { return stop() }
        state = .running
        if byHand { await findFocus(with: camera) }
    }

    /// Puts this camera into the session, in place of the one before. Runs on the camera's queue.
    nonisolated private static func setUp(_ camera: AVCaptureDevice, in session: AVCaptureSession,
                                          extras: [AVCaptureOutput]) -> AVCapturePhotoOutput? {
        if (session.inputs.first as? AVCaptureDeviceInput)?.device == camera {
            return session.outputs.lazy.compactMap { $0 as? AVCapturePhotoOutput }.first
        }
        guard let input = try? AVCaptureDeviceInput(device: camera) else { return nil }
        let output = AVCapturePhotoOutput()
        session.beginConfiguration()
        session.outputs.forEach(session.removeOutput)
        session.inputs.forEach(session.removeInput)
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            return nil
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        guard extras.isEmpty || Rangefinder.connect(extras, to: session, camera: camera) else { return nil }
        let sizes = camera.activeFormat.supportedMaxPhotoDimensions.filter { $0.width <= maxPhotoWidth }
        if let largest = sizes.max(by: { $0.width < $1.width }) { output.maxPhotoDimensions = largest }
        return output
    }

    private func adopt(_ camera: AVCaptureDevice, _ output: AVCapturePhotoOutput) {
        fieldOfView = Double(camera.activeFormat.videoFieldOfView)
        let size = CMVideoFormatDescriptionGetDimensions(camera.activeFormat.formatDescription)
        sensorAspect = Double(max(size.width, size.height)) / Double(max(1, min(size.width, size.height)))
        rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        device = camera
        self.output = output
        hasFocusRing = isByHand
        focus(at: Self.centre)      // the ring may have left the lens anywhere
    }

    /// Autofocus finds the subject once. The ring starts there, and the scale learns which position belongs to that distance.
    private func findFocus(with camera: AVCaptureDevice) async {
        rangefinder.reset()
        if camera.minimumFocusDistance > 0 { rangefinder.scale.nearest = Double(camera.minimumFocusDistance) / 1000 }
        if (try? camera.lockForConfiguration()) != nil {
            autofocus(camera, at: Self.centre)
            camera.unlockForConfiguration()
        }
        for tick in 0..<20 {        // two seconds at most
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            if tick > 3, !camera.isAdjustingFocus, rangefinder.distance != nil { break }
        }
        guard isByHand, state == .running else { return }
        let position = Double(camera.lensPosition)
        if let distance = rangefinder.distance { rangefinder.scale.learn(position: position, at: distance) }
        turnRing(to: position)
    }

    func turnRing(to position: Double) {
        guard isByHand, let device, (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        ring = min(1, max(0, position))
        device.setFocusModeLocked(lensPosition: Float(ring ?? 1))
    }

    /// How far the lens is from where it should be for the middle of the finder. 0 is sharp, negative is focused too near.
    /// Nil if the distance is not known.
    var defocus: Double? {
        guard let ring, let distance = rangefinder.distance else { return nil }
        return ring - rangefinder.scale.position(for: distance)
    }

    /// A phone call or a crash of the media services can stop the session. This brings it back.
    func restartIfStopped() async {
        if isWanted, !session.isRunning { await start(byHand: isByHand) }
    }

    /// The colours of the live picture.
    var colorSpace: CGColorSpace? { CGColorSpace(name: device?.activeColorSpace == .P3_D65 ? CGColorSpace.displayP3 : CGColorSpace.sRGB) }

    #if DEBUG
    /// Distance, lens position and where it should be, and the size of the pictures.
    var readings: String {
        let distance = rangefinder.distance
        func text(_ value: Double?) -> String { value.map { String(format: "%.3f", $0) } ?? "-" }
        return "\(text(distance)) m  \(text(ring)) > \(text(distance.map(rangefinder.scale.position)))  \(output?.maxPhotoDimensions.width ?? 0) px"
    }
    #endif

    /// How much of the largest crop the lens sees, or nil while the camera's optics are not known.
    func scale(focalLength: Int, format: FilmFormat) -> Double? {
        guard fieldOfView > 0 else { return nil }
        return Lens.scale(focalLength: focalLength, format: format, fieldOfView: fieldOfView, sensorAspect: sensorAspect)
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
        // Taking a picture while a phone call holds the camera would crash the app.
        guard session.isRunning, let output, output.connection(with: .video)?.isActive == true else { return receive(nil) }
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

    /// Focuses, unless that is done by hand, and meters here until the next picture is taken. `point` is in the camera's own coordinates (0...1).
    func focus(at point: CGPoint) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        if !isByHand { autofocus(device, at: point) }
        if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
            device.exposurePointOfInterest = point
            device.exposureMode = .continuousAutoExposure
        }
    }

    /// The device has to be locked for configuration.
    private func autofocus(_ device: AVCaptureDevice, at point: CGPoint) {
        guard device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) else { return }
        device.focusPointOfInterest = point
        device.focusMode = .continuousAutoFocus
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
