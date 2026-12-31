import Foundation

/// The developing animation: six stages at uneven engine times, drawn as six evenly spaced stops.
enum Timeline {
    static var names: [String] { [tr("潜影"), tr("显影"), tr("漂定"), tr("去色罩"), tr("反转"), tr("成片")] }
    static let stops: [Double] = [0, 0.3, 0.51, 0.61, 0.8, 1]
    /// Engine time at which the finished negative lies on the light table.
    static let negative = 0.51

    static func position(of time: Double) -> Double {
        for i in 0..<5 where time <= stops[i + 1] {
            return (Double(i) + (time - stops[i]) / (stops[i + 1] - stops[i])) / 5
        }
        return 1
    }

    static func time(at position: Double) -> Double {
        let u = min(1, max(0, position)), i = min(4, Int(u * 5)), k = u * 5 - Double(i)
        return stops[i] + (stops[i + 1] - stops[i]) * k
    }

    /// The nearest stop.
    static func stage(at time: Double) -> Int { Int((position(of: time) * 5).rounded()) }

    /// Engine time for progress 0...1 of a clip. Starting from the negative holds it for 0.3 s first.
    static func clipTime(progress: Double, duration: Double, fromNegative: Bool) -> Double {
        guard fromNegative else { return progress }
        let s = progress * duration
        return s < 0.3 ? negative : negative + (1 - negative) * (s - 0.3) / (duration - 0.3)
    }
}
