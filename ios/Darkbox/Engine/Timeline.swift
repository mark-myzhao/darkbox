import Foundation

/// The developing animation: six stages at uneven engine times, drawn as six evenly spaced stops.
enum Timeline {
    static let names = ["潜影", "显影", "漂定", "去色罩", "反转", "成片"]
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

    static func stage(at t: Double) -> Int {
        t >= 0.93 ? 5 : t >= 0.615 ? 4 : t >= 0.52 ? 3 : t >= 0.36 ? 2 : t >= 0.1 ? 1 : 0
    }

    /// Engine time for progress 0...1 of a clip. Starting from the negative holds it for 0.3 s first.
    static func clipTime(progress: Double, duration: Double, fromNegative: Bool) -> Double {
        guard fromNegative else { return progress }
        let s = progress * duration
        return s < 0.3 ? negative : negative + (1 - negative) * (s - 0.3) / (duration - 0.3)
    }
}
