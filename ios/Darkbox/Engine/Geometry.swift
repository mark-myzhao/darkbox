import Foundation

/// Where the picture sits on screen: rotation, mirroring, crop and the optional film border around it.
struct Geometry {
    var row0: [Double], row1: [Double]      // screen (0...1) to film coordinates
    var crop: [Double]                      // part of the scan that is shown
    var window: [Double]                    // picture inside the film strip
    var swapped: Bool                       // film x runs along the screen's y
    var aspect: Double                      // width / height before rotation

    struct BorderShape {
        var window: [Double]
        var aspect: Double
        var alongX: Bool
    }

    static func rows(rotation: Int, flipped: Bool) -> ([Double], [Double]) {
        var u: [Double], v: [Double]
        switch rotation {
        case 1: u = [0, 1, 0]; v = [-1, 0, 1]
        case 2: u = [-1, 0, 1]; v = [0, -1, 1]
        case 3: u = [0, -1, 1]; v = [1, 0, 0]
        default: u = [1, 0, 0]; v = [0, 1, 0]
        }
        if flipped {
            u[2] += u[0]; u[0] = -u[0]
            v[2] += v[0]; v[0] = -v[0]
        }
        return (u, v)
    }

    static func cropAspect(crop: [Double], width: Int, height: Int) -> Double {
        (crop[2] - crop[0]) * Double(width) / ((crop[3] - crop[1]) * Double(height))
    }

    init(width: Int, height: Int, crop: [Double], rotation: Int, flipped: Bool, wholeScan: Bool, border: BorderShape?) {
        let (u, v) = Self.rows(rotation: rotation, flipped: flipped)
        if let border, !wholeScan {
            (row0, row1) = border.alongX ? (u, v) : ([-v[0], -v[1], 1 - v[2]], u)
            window = border.window
            aspect = border.aspect
        } else {
            (row0, row1) = (u, v)
            window = [0, 0, 1, 1]
            aspect = wholeScan ? Double(width) / Double(height) : Self.cropAspect(crop: crop, width: width, height: height)
        }
        self.crop = wholeScan ? [0, 0, 1, 1] : crop
        swapped = abs(row0[1]) > 0.5
    }

    var screenAspect: Double { swapped ? 1 / aspect : aspect }

    /// Export size: the picture keeps the pixels of the scan, the border is added around it.
    static func outputSize(width: Int, height: Int, crop: [Double], rotation: Int, flipped: Bool,
                           border: BorderShape?, longEdge: Int) -> (Int, Int) {
        let g = Geometry(width: width, height: height, crop: crop, rotation: rotation, flipped: flipped, wholeScan: false, border: border)
        let cw = (crop[2] - crop[0]) * Double(width), ch = (crop[3] - crop[1]) * Double(height)
        let across = border.map { !$0.alongX } ?? false
        let pw = (across ? ch : cw) / (g.window[2] - g.window[0]), ph = pw / g.aspect
        let w = g.swapped ? ph : pw, h = g.swapped ? pw : ph
        let k = min(1, Double(longEdge) / max(w, h))
        return (max(2, Int((w * k / 2).rounded()) * 2), max(2, Int((h * k / 2).rounded()) * 2))
    }
}
