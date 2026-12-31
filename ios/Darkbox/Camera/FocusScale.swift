/// How the finder helps with focus, and who does the focusing.
enum FocusScreen: String {
    case auto, split, prism

    var next: FocusScreen {
        switch self {
        case .auto: .split
        case .split: .prism
        case .prism: .auto
        }
    }
}

/// Tells where the lens belongs for a distance.
///
/// iOS only knows lens positions from 0 (nearest) to 1, without a distance to them. A lens moves in proportion to one
/// over the distance, so two points are enough to know them all: the nearest distance, and one that autofocus has found.
struct FocusScale {
    /// The nearest distance the lens can focus at, in metres.
    var nearest = 0.2
    /// The lens position for things far away. It is below 1, and differs between phones and with their temperature.
    private(set) var farthest = 0.8

    func position(for distance: Double) -> Double { farthest * share(distance) }

    /// Learns from a distance that autofocus has focused at. Close to the nearest distance it would tell too little.
    mutating func learn(position: Double, at distance: Double) {
        guard distance > nearest * 2 else { return }
        farthest = min(1, max(0.5, position / share(distance)))
    }

    private func share(_ distance: Double) -> Double { 1 - nearest / max(distance, nearest) }
}
