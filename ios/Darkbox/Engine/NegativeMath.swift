import Foundation

/// Density-domain analysis for colour negatives. No UIKit or Metal in here, so it can be tested on its own.
/// Ported from engine.js; the numbers must stay in step with the web version.
enum NegativeMath {
    /// Rough exponent of the highlight shoulder in camera JPGs.
    static let shoulder = 2.18
    /// Gold 200 density slopes relative to green, fitted from a full roll.
    static let gold: [Double] = [2.42, 1, 0.51]

    /// 8-bit channel value to density.
    static let densityTable: [Float] = (0..<256).map { i in
        let y = min(pow(Double(i) / 255, 2.2), 0.9985)
        return Float(-log10(max(1 - pow(1 - y, 1 / shoulder), 2e-4)))
    }

    static func density(_ value: Double) -> Double {
        let i = min(255, max(0, value)), a = Int(i), b = min(255, a + 1)
        let lo = Double(densityTable[a]), hi = Double(densityTable[b])
        return lo + (hi - lo) * (i - Double(a))
    }

    static func percentile(_ values: [Float], _ p: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        return Double(percentileOfSorted(values.sorted(), p))
    }

    static func percentileOfSorted(_ sorted: [Float], _ p: Double) -> Float {
        let i = Int((p * Double(sorted.count - 1)).rounded())
        return sorted[min(sorted.count - 1, max(0, i))]
    }

    /// Finds the frame inside a copy-stand scan (the bright rectangle inside a dark holder).
    /// `rgba` is a small version of the whole scan. Returns normalised x0, y0, x1, y1.
    static func findCrop(rgba p: [UInt8], width w: Int, height h: Int) -> [Double] {
        func peak(_ x: Int, _ y: Int) -> Float {
            let i = 4 * (y * w + x)
            return Float(max(p[i], p[i + 1], p[i + 2]))
        }
        func span(_ n: Int, _ m: Int, _ at: (Int, Int) -> Float) -> (Int, Int) {
            var a = -1, b = -1
            for i in 0..<n {
                let line = stride(from: m >> 2, to: Int((3 * Double(m) / 4).rounded(.up)), by: 2).map { at(i, $0) }
                if percentile(line, 0.75) > 120 {
                    if a < 0 { a = i }
                    b = i
                }
            }
            return a < 0 || Double(b - a) < Double(n) * 0.2 ? (0, n) : (a, b + 1)
        }
        let (y0, y1) = span(h, w) { peak($1, $0) }
        let (x0, x1) = span(w, h) { peak($0, $1) }
        let W = Double(w), H = Double(h), dx = Double(x1 - x0), dy = Double(y1 - y0)
        let hasHolder = dx < W * 0.985 || dy < H * 0.985
        let insetX = hasHolder ? 0.013 * dx / W : 0
        let insetY = hasHolder ? 0.013 * dx / H : 0
        return [Double(x0) / W + insetX, Double(y0) / H + insetY, Double(x1) / W - insetX, Double(y1) / H - insetY]
    }

    /// Statistics of the cropped frame. `rgba` is a 360x240 or 240x360 version of it.
    struct Stats {
        var density: [[Float]]      // three channels, already relative to d0
        var count: Int { density[0].count }
    }

    struct Analysis: Codable, Equatable {
        var crop: [Double]
        var d0: [Double]
        var base: [Double]          // film base colour, 0...1
        /// Not used by the app any more, but a required field of saved libraries.
        var negativeScore: Int
        var hasOrangeMask: Bool
        var clippedRed: Double      // share of the picture where the red channel is blown out
    }

    static func d0(of rgba: [UInt8]) -> [Double] {
        (0..<3).map { k in
            percentile(stride(from: k, to: rgba.count, by: 4).map { densityTable[Int(rgba[$0])] }, 0.003)
        }
    }

    static func stats(of rgba: [UInt8], d0: [Double]) -> Stats {
        Stats(density: (0..<3).map { k in
            let z = Float(d0[k])
            return stride(from: k, to: rgba.count, by: 4).map { densityTable[Int(rgba[$0])] - z }
        })
    }

    static func analyse(scan p: [UInt8], width w: Int, height h: Int, crop: [Double], frame q: [UInt8]) -> Analysis {
        let n = q.count / 4, d0 = d0(of: q)
        var mask = 0.0, clipped = 0
        for i in 0..<n {
            mask += Double(q[4 * i]) - Double(q[4 * i + 2])
            if q[4 * i] >= 250 { clipped += 1 }
        }
        let orange = mask / Double(n) > 25
        // A negative has an orange mask, or an edge that is brighter than the picture.
        var ring: [Float] = [], inner: [Float] = []
        for y in stride(from: 0, to: h, by: 2) {
            for x in stride(from: 0, to: w, by: 2) {
                let i = 4 * (y * w + x)
                let l = 0.3 * Float(p[i]) + 0.55 * Float(p[i + 1]) + 0.15 * Float(p[i + 2])
                let edge = Double(min(x, w - 1 - x)) / Double(w) < 0.03 || Double(min(y, h - 1 - y)) / Double(h) < 0.03
                if edge { ring.append(l) } else { inner.append(l) }
            }
        }
        let brighter = percentile(ring, 0.5) - percentile(inner, 0.5)
        let red5 = percentile((0..<n).map { Float(q[4 * $0]) }, 0.05)
        let score = (orange && red5 > 110 ? 2 : 0) + (brighter > 25 ? 1 : 0)
        let base = d0.map { d in pow(1 - pow(1 - min(1, pow(10, -d)), shoulder), 1 / 2.2) }
        return Analysis(crop: crop, d0: d0, base: base, negativeScore: score,
                        hasOrangeMask: orange, clippedRed: Double(clipped) / Double(n))
    }

    struct Fit { var slope: [Double]; var offsets: [[Double]] }

    /// Robust fit: low-chroma pixels should sit on the neutral line. A roll shares slopes; each frame has its own offset.
    static func fit(_ frames: [Stats], slope fixed: [Double]? = nil) -> Fit {
        func deviation(_ a: [Float]) -> Double {
            var m = 0.0, v = 0.0
            for x in a { m += Double(x) }
            m /= Double(a.count)
            for x in a { v += (Double(x) - m) * (Double(x) - m) }
            return (v / Double(a.count)).squareRoot()
        }
        var s = fixed ?? [0.0, 0, 0]
        if fixed == nil {
            for f in frames {
                let g = deviation(f.density[1])
                for c in 0..<3 { s[c] += g / max(deviation(f.density[c]), 1e-3) / Double(frames.count) }
            }
        }
        var offsets = frames.map { _ in [0.0, 0, 0] }
        for _ in 0..<25 {
            var A = [0.0, 0, 0], B = [0.0, 0, 0]
            for (k, f) in frames.enumerated() {
                var w = 0.0, sr = 0.0, sg = 0.0, sb = 0.0, qr = 0.0, qg = 0.0, qb = 0.0
                let o0 = offsets[k][0], o2 = offsets[k][2], s0 = s[0], s2 = s[2]
                f.density[0].withUnsafeBufferPointer { R in
                    f.density[1].withUnsafeBufferPointer { G in
                        f.density[2].withUnsafeBufferPointer { Bl in
                            for i in stride(from: 0, to: R.count, by: 5) {
                                let r = Double(R[i]), g = Double(G[i]), b = Double(Bl[i])
                                if r <= 0.12 || b >= 2.6 { continue }
                                let u = r * s0 + o0 - g, v = b * s2 + o2 - g
                                let q = 1 + (u * u + v * v) / 0.01, z = 1 / (q * q)
                                w += z; sr += z * r; sg += z * g; sb += z * b
                                qr += z * r * r; qg += z * g * g; qb += z * b * b
                            }
                        }
                    }
                }
                if w < 1 { continue }
                offsets[k][0] = (sg - sr * s[0]) / w
                offsets[k][2] = (sg - sb * s[2]) / w
                A[0] += qr - sr * sr / w; A[2] += qb - sb * sb / w
                let gg = qg - sg * sg / w
                B[0] += gg; B[2] += gg
            }
            if fixed == nil {
                for c in [0, 2] where A[c] > 1e-6 {
                    s[c] = min(4, max(0.25, 0.5 * s[c] + 0.5 * (B[c] / A[c]).squareRoot()))
                }
            }
        }
        return Fit(slope: s, offsets: offsets)
    }

    struct Solution: Codable, Equatable {
        var slope: [Double] = [1, 1, 1]
        var offset: [Double] = [0, 0, 0]
        var low = 0.0
        var high = 1.0
        var gamma = 1.0
    }

    /// `slope` is the known or roll-wide slope; nil means "work it out from this frame", pulled towards C-41 values.
    static func solve(_ stats: Stats, d0: [Double], slope: [Double]?, base: [Double]?, gray: [Double]?) -> Solution {
        let s = slope ?? zip(fit([stats]).slope, gold).map { ($0 * $1).squareRoot() }
        var o = fit([stats], slope: s).offsets[0]
        if let base {
            let b = (0..<3).map { (density(base[$0]) - d0[$0]) * s[$0] }
            for i in [0, 2] { o[i] += max(-0.1, min(0.1, 0.5 * (b[1] - b[i] - o[i]))) }
        }
        if let gray {
            let b = (0..<3).map { (density(gray[$0]) - d0[$0]) * s[$0] }
            o = [b[1] - b[0], 0, b[1] - b[2]]
        }
        let D = stats.density
        var luma = [Float](repeating: 0, count: stats.count)
        for i in 0..<stats.count {
            let r = 0.3 * (Double(D[0][i]) * s[0] + o[0]), b = 0.15 * (Double(D[2][i]) * s[2] + o[2])
            luma[i] = Float(r + 0.55 * Double(D[1][i]) + b)
        }
        luma.sort()
        let lo = Double(percentileOfSorted(luma, 0.004)), hi = Double(percentileOfSorted(luma, 0.996))
        let mid = min(0.95, max(0.03, (Double(percentileOfSorted(luma, 0.5)) - lo) / max(hi - lo, 1e-6)))
        return Solution(slope: s, offset: o, low: lo, high: hi, gamma: min(1.3, max(0.62, log(0.41) / log(mid))))
    }
}
