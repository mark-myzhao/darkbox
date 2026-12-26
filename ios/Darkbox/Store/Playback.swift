import Observation
import QuartzCore

/// Where the developing animation stands, and the clock that moves it.
@MainActor @Observable
final class Playback {
    /// Engine time, 0 (latent image) to 1 (finished picture).
    private(set) var time = 1.0
    private(set) var isPlaying = false

    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTick: CFTimeInterval?
    @ObservationIgnored private var duration = 3.0

    /// Carries on from the current time, or starts over from `start` when the animation has finished.
    func play(from start: Double, duration: Double) {
        stop()
        if time >= 0.999 { time = start }
        self.duration = duration
        isPlaying = true
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        lastTick = nil
        isPlaying = false
    }

    func scrub(to newTime: Double) {
        stop()
        time = min(1, max(0, newTime))
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        if let lastTick { time = min(1, time + (now - lastTick) / duration) }
        lastTick = now
        if time >= 1 { stop() }
    }
}
