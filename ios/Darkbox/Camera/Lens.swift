import Foundation

/// Focal lengths as they would look on a 135 camera, whose picture is 36 mm long.
enum Lens {
    static let choices = [28, 35, 50]
    static let standard = 35

    static func next(after lens: Int) -> Int {
        choices[((choices.firstIndex(of: lens) ?? 0) + 1) % choices.count]
    }

    /// How much of the largest crop of this format a lens sees.
    /// - fieldOfView: what the phone's camera sees along its long side, in degrees.
    /// - sensorAspect: long side by short side of the camera's picture.
    static func scale(focalLength: Int, format: FilmFormat, fieldOfView: Double, sensorAspect: Double) -> Double {
        // A square picture gets the diagonal of a 24 x 36 one, so that both formats feel equally wide.
        let side = format == .f120 ? (24.0 * 24 + 36 * 36).squareRoot() / 2.0.squareRoot() : 36
        let longSide = side / 2 / Double(focalLength) / tan(fieldOfView * .pi / 360)
        let largest = format == .f120 ? 1 / sensorAspect : min(1, 1.5 / sensorAspect)
        return min(1, longSide / largest)
    }
}
