import AVFoundation

/// The sounds of the camera: short bursts of noise, made here, so that the app needs no recordings. Off at first.
@MainActor final class CameraSound {
    static let key = "cameraSound"
    private var player: AVAudioPlayer?

    /// The next frame is wound on: clicks that slow down, and the stop of the lever.
    func advance() {
        let clicks = (0..<7).map { i in
            let i = Double(i)
            return Click(time: i * 0.024 + i * i * 0.0012, pitch: 2600 + i * 90, loudness: 0.37, length: 0.018)
        }
        play(clicks + [Click(time: 0.25, pitch: 900, loudness: 1, length: 0.05)])
    }

    /// The film runs back into its cassette: faster clicks for so many seconds, and the thud of the end of the film.
    func rewind(duration: Double) {
        var clicks: [Click] = [], time = 0.0
        while time < duration - 0.08 {
            clicks.append(Click(time: time, pitch: 1900 + 300 * sin(Double(clicks.count)), loudness: 0.23, length: 0.014))
            time += 0.05 - 0.03 * sin(.pi * time / duration)
        }
        play(clicks + [Click(time: duration, pitch: 700, loudness: 1, length: 0.06)])
    }

    func stop() { player?.stop() }

    private func play(_ clicks: [Click]) {
        guard UserDefaults.standard.bool(forKey: Self.key) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient)      // obeys the silent switch, and music goes on
        player = try? AVAudioPlayer(data: Self.wave(of: Click.samples(of: clicks)))
        player?.play()
    }

    /// A WAV file with one channel of 16 bits.
    static func wave(of samples: [Float]) -> Data {
        var data = Data()
        func append(_ text: String) { data.append(contentsOf: text.utf8) }
        func append<Number: FixedWidthInteger>(_ number: Number) { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
        let rate = UInt32(Click.sampleRate), size = UInt32(samples.count * 2)
        append("RIFF"); append(size + 36); append("WAVE")
        append("fmt "); append(UInt32(16)); append(UInt16(1)); append(UInt16(1)); append(rate); append(rate * 2); append(UInt16(2)); append(UInt16(16))
        append("data"); append(size)
        for sample in samples { append(Int16(max(-1, min(1, sample)) * 32767)) }
        return data
    }
}

/// A burst of noise around one pitch that dies away.
struct Click {
    static let sampleRate = 44_100.0
    /// When it starts, and how long it lasts, in seconds.
    var time: Double
    var pitch: Double
    var loudness: Double
    var length: Double

    /// All clicks together. The loudest sample is at 0.6, so that nothing is cut off.
    static func samples(of clicks: [Click]) -> [Float] {
        let tail = 0.02, end = clicks.map { $0.time + $0.length }.max() ?? 0
        var sum = [Double](repeating: 0, count: Int((end + tail) * sampleRate))
        for click in clicks {
            // A band-pass filter of the second order, as in the Audio EQ Cookbook.
            let angle = 2 * .pi * click.pitch / sampleRate, alpha = sin(angle) / (2 * 1.2), a0 = 1 + alpha
            let first = Int(click.time * sampleRate), count = Int(click.length * sampleRate)
            var (x1, x2, y1, y2) = (0.0, 0.0, 0.0, 0.0)
            for i in first..<min(sum.count, first + count + Int(tail * sampleRate)) {
                let fade = max(0, 1 - Double(i - first) / Double(count))
                let x = Double.random(in: -1...1) * fade * fade * fade
                let y = (alpha * (x - x2) + 2 * cos(angle) * y1 - (1 - alpha) * y2) / a0
                (x2, x1, y2, y1) = (x1, x, y1, y)
                sum[i] += y * click.loudness
            }
        }
        let peak = sum.map(abs).max() ?? 0
        return sum.map { peak > 0 ? Float($0 / peak * 0.6) : 0 }
    }
}
