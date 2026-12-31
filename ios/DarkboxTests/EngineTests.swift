@testable import Darkbox
import AVFoundation
import UIKit
import XCTest

/// Compares the Swift and Metal engine with numbers and pictures produced by the web version's engine.js.
final class EngineTests: XCTestCase {
    struct Web: Decodable {
        struct Neg: Decodable { var crop, d0, base: [Double]; var score: Int; var warn: String }
        struct Border: Decodable { var win: [Double]; var af: Double }
        var neg: [Neg]
        var pool: [Double]
        var pooled, single: NegativeMath.Solution
        var gold: [NegativeMath.Solution]
        var borderSize: [Int]
        var border, border120: Border
    }

    static let web: Web = try! JSONDecoder().decode(Web.self, from: Data(contentsOf: url("web", "json")))
    static func url(_ name: String, _ ext: String = "png") -> URL { Bundle(for: EngineTests.self).url(forResource: name, withExtension: ext)! }
    static func image(_ name: String, raw: Bool = true) throws -> CGImage { try ImageLoading.image(at: url(name), rawValues: raw) }

    var renderer: Renderer!
    override func setUpWithError() throws { renderer = try XCTUnwrap(Renderer.shared, "no Metal device") }

    func near(_ a: [Double], _ b: [Double], _ tolerance: Double, _ what: String, line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, what, line: line)
        for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: tolerance, "\(what): \(a) vs \(b)", line: line) }
    }

    func testAnalysisMatchesWeb() throws {
        for i in 0..<2 {
            let (a, _) = try ImageLoading.analyseNegative(Self.image("neg\(i + 1)"))
            let w = Self.web.neg[i]
            near(a.crop, w.crop, 0.004, "crop")
            near(a.d0, w.d0, 0.03, "d0")
            near(a.base, w.base, 0.03, "base")
            XCTAssertEqual(a.negativeScore, w.score)
            XCTAssertEqual(a.hasOrangeMask, w.warn.isEmpty)
            XCTAssertLessThan(a.clippedRed, 0.01)
        }
    }

    func testSolutionsMatchWeb() throws {
        let parts = try (1...2).map { try ImageLoading.analyseNegative(Self.image("neg\($0)")) }
        let stats = parts.map { NegativeMath.stats(of: $0.1.bytes, d0: $0.0.d0) }
        let pool = NegativeMath.fit(stats).slope
        near(pool, Self.web.pool, 0.06, "pooled slope")
        func check(_ s: NegativeMath.Solution, _ w: NegativeMath.Solution, _ what: String) {
            // Slope and offset lean on each other in a fit, so compare the line they make over a negative's densities.
            for density in [0.3, 0.6, 0.9] {
                func line(_ s: NegativeMath.Solution) -> [Double] { zip(s.slope, s.offset).map { $0 * density + $1 } }
                near(line(s), line(w), 0.03, what + " at density \(density)")
            }
            near([s.low, s.high, s.gamma], [w.low, w.high, w.gamma], 0.05, what + " levels")
        }
        let d0 = parts.map(\.0.d0)
        check(NegativeMath.solve(stats[0], d0: d0[0], slope: NegativeMath.gold, base: nil, gray: nil), Self.web.gold[0], "gold 1")
        check(NegativeMath.solve(stats[1], d0: d0[1], slope: NegativeMath.gold, base: nil, gray: nil), Self.web.gold[1], "gold 2")
        check(NegativeMath.solve(stats[0], d0: d0[0], slope: pool, base: nil, gray: nil), Self.web.pooled, "pooled")
        check(NegativeMath.solve(stats[0], d0: d0[0], slope: nil, base: nil, gray: nil), Self.web.single, "single")
    }

    /// Mean absolute difference per channel, in 8-bit steps.
    func difference(_ job: RenderJob, _ name: String) throws -> Double {
        let w = try Self.image("web_" + name), want = try PixelBuffer(w, width: w.width, height: w.height)
        let got = try renderer.render(job, width: w.width, height: w.height)
        var sum = 0
        for i in stride(from: 0, to: got.bytes.count, by: 4) {
            for k in 0..<3 { sum += abs(Int(got.bytes[i + k]) - Int(want.bytes[i + k])) }
        }
        let d = Double(sum) / Double(got.bytes.count / 4 * 3)
        print("difference \(name): \(String(format: "%.2f", d))")
        if let image = got.cgImage() {
            let a = XCTAttachment(image: UIImage(cgImage: image))
            a.name = name; a.lifetime = .keepAlways
            add(a)
        }
        return d
    }

    /// Uses the web's own analysis so that only the drawing is compared.
    func negativeJob(_ change: (inout RenderJob) -> Void = { _ in }) throws -> RenderJob {
        let w = Self.web.neg[0]
        var f = Frame(roll: UUID(), name: "", file: "")
        f.analysis = .init(crop: w.crop, d0: w.d0, base: w.base, negativeScore: w.score, hasOrangeMask: true, clippedRed: 0)
        f.solution = Self.web.gold[0]
        var job = RenderJob(frame: f, image: try renderer.texture(from: Self.image("neg1")))
        change(&job)
        return job
    }

    /// Times before 0.5 are left out: the half-developed picture is covered in random unevenness that differs between GPUs.
    func testNegativeLooksLikeWeb() throws {
        for (name, t) in [("neg_51", 0.51), ("neg_61", 0.61), ("neg_80", 0.8), ("neg_100", 1.0)] {
            XCTAssertLessThan(try difference(negativeJob { $0.time = t }, name), 2, name)
        }
        XCTAssertLessThan(try difference(negativeJob {
            $0.frame.adjustments = Adjustments(exposure: 40, contrast: 30, warmth: -50, tint: 20, saturation: 25)
        }, "neg_adjusted"), 2)
        XCTAssertLessThan(try difference(negativeJob { $0.wholeScan = true }, "neg_whole"), 2)
        XCTAssertLessThan(try difference(negativeJob { $0.frame.rotation = 1 }, "neg_rot1"), 2)
        XCTAssertLessThan(try difference(negativeJob { $0.frame.rotation = 3; $0.frame.flipped = true }, "neg_rot3flip"), 2)
    }

    func testFilmSimulationLooksLikeWeb() throws {
        let texture = try renderer.texture(from: Self.image("photo", raw: false))
        for (name, film, paper, ev, t) in [
            ("sim_portra400", "kodak_portra_400", "kodak_portra_endura", 0.5, 1.0),
            ("sim_portra400_neg", "kodak_portra_400", "kodak_portra_endura", 0.5, 0.51),
            ("sim_vision500t_2383", "kodak_vision3_500t", "kodak_2383", -0.7, 1.0),
            ("sim_velvia", "fujifilm_velvia_100", "kodak_portra_endura", 0.0, 1.0),
            ("sim_grain", "kodak_portra_800_push2", "kodak_portra_endura", 0.0, 1.0),
        ] {
            let f = Frame(roll: UUID(), name: "", file: "", simulation: Simulation(film: film, paper: paper, exposure: ev))
            XCTAssertLessThan(try difference(RenderJob(frame: f, image: texture, time: t), name), 2, name)
        }
    }

    func testScanOfReversalFilmIsNotChanged() throws {
        let photo = try Self.image("photo", raw: false), pixels = try PixelBuffer(photo, width: photo.width, height: photo.height)
        let frame = Frame(roll: UUID(), name: "", file: "", simulation: .scan(of: "fujifilm_provia_100f"))
        let job = RenderJob(frame: frame, image: try renderer.texture(from: photo))
        let drawn = try renderer.render(job, width: photo.width, height: photo.height)
        for (got, want) in zip(drawn.bytes, pixels.bytes) where abs(Int(got) - Int(want)) > 1 {
            return XCTFail("\(got) instead of \(want)")
        }
    }

    func testBorderMatchesWeb() throws {
        let w = Self.web, c = w.neg[0].crop
        let a = Geometry.cropAspect(crop: c, width: 900, height: 600)
        let b = try FilmBorder.make(.film135, aspect: a, label: "GOLD 200", number: 1, face: .pixel, width: 0.8, renderer: renderer)
        near(b.shape.window, w.border.win, 0.002, "135 window")
        XCTAssertEqual(b.shape.aspect, w.border.af, accuracy: 0.003)
        let job = try negativeJob { $0.border = b }
        let size = job.outputSize(longEdge: 600)
        XCTAssertEqual(Double(size.0), Double(w.borderSize[0]), accuracy: 2)
        XCTAssertEqual(Double(size.1), Double(w.borderSize[1]), accuracy: 2)
        // The reference used a stand-in typeface for the edge print, so allow a little more.
        XCTAssertLessThan(try difference(job, "neg_border"), 6)
        let m = try FilmBorder.make(.film120, aspect: a, label: "GOLD 200", number: 1, face: .wide, width: 0.8, renderer: renderer)
        near(m.shape.window, w.border120.win, 0.002, "120 window")
        XCTAssertEqual(m.shape.aspect, w.border120.af, accuracy: 0.003)
    }

    func testLightComesThroughTheEdgesOfFilm() throws {
        let photo = try Self.image("photo", raw: false), aspect = Double(photo.width) / Double(photo.height)
        let border = try FilmBorder.make(.film135, aspect: aspect, label: "", number: 1, face: .pixel, width: 1, renderer: renderer)
        let frame = Frame(roll: UUID(), name: "", file: "", simulation: Simulation(film: "kodak_portra_400"))
        var job = RenderJob(frame: frame, image: try renderer.texture(from: photo), border: border)
        let (width, height) = job.outputSize(longEdge: 600)
        func opacities() throws -> [UInt8] {
            let bytes = try renderer.render(job, width: width, height: height).bytes
            return stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
        }
        XCTAssertEqual(try opacities().min(), 255)
        job.baseOpacity = 0.5
        let film = try opacities()
        XCTAssertEqual(film.min(), 0)                                               // the holes
        XCTAssertEqual(film[width * height / 2 + width / 2], 255)                   // the picture
        XCTAssertGreaterThan(film.filter { abs(Int($0) - 128) < 2 }.count, 1000)    // the base
    }

    func testEveryLookupTableIsThere() throws {
        for film in FilmCatalog.shared.films {
            let suffixes = film.isNegative ? FilmCatalog.shared.papers.map(\.id) + ["neg"] : ["scan"]
            for name in suffixes.map({ "\(film.id)__\($0)" }) {
                let t = try renderer.lut(name)
                XCTAssertEqual([t.width, t.height], [1089, 33], name)
            }
        }
    }

    func testVideo() async throws {
        for settings in [VideoSettings(duration: 1, longEdge: 640), VideoSettings(duration: 1, longEdge: 640, dissolve: true, fromNegative: true)] {
            let url = URL.temporaryDirectory.appending(path: "test.mp4")
            let job = try negativeJob()
            try await VideoExport.write(job, settings: settings, to: url, renderer: renderer) { _ in }
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            XCTAssertEqual(duration, 35.0 / 30, accuracy: 0.05)
            let track = try await asset.loadTracks(withMediaType: .video).first
            let size = try await track?.load(.naturalSize)
            XCTAssertEqual(size?.width, CGFloat(job.outputSize(longEdge: 640).0))
        }
    }

    func testTimeline() {
        for u in stride(from: 0.0, through: 1, by: 0.05) { XCTAssertEqual(Timeline.position(of: Timeline.time(at: u)), u, accuracy: 1e-9) }
        XCTAssertEqual(Timeline.clipTime(progress: 0, duration: 3, fromNegative: true), Timeline.negative)
        XCTAssertEqual(Timeline.clipTime(progress: 1, duration: 3, fromNegative: true), 1, accuracy: 1e-9)
    }

    func testLensesMatchA135Camera() {
        // A phone camera that sees what a 26 mm lens sees along 36 mm of film, with a 4:3 sensor.
        let fieldOfView = 2 * atan(18.0 / 26) * 180 / .pi
        func scale(_ lens: Int, _ format: FilmFormat, fieldOfView: Double = fieldOfView) -> Double {
            Lens.scale(focalLength: lens, format: format, fieldOfView: fieldOfView, sensorAspect: 4.0 / 3)
        }
        XCTAssertEqual(scale(28, .f135), 26.0 / 28, accuracy: 1e-9)
        XCTAssertEqual(scale(50, .f135), 26.0 / 50, accuracy: 1e-9)
        XCTAssertEqual(scale(50, .f120), 26.0 / 50 * 30.594 / 36 * 4 / 3, accuracy: 1e-4)
        XCTAssertEqual(scale(28, .f135, fieldOfView: 50), 1)        // never larger than the picture
    }

    func testEveryFilmIsOnTheShelfOnce() {
        let catalog = FilmCatalog.shared
        XCTAssertEqual(Set(catalog.boxes.map(\.id)).union(FilmStock.pushes), Set(catalog.films.map(\.id)))
        XCTAssertEqual(catalog.boxes.count, catalog.films.count - 2)
        XCTAssertEqual(catalog.boxes.filter { $0.formats == [.f135] }.count, 7)
        XCTAssertEqual(catalog.film("kodak_portra_800_push2").formats, [.f135, .f120])
        XCTAssertEqual(catalog.film("kodak_portra_800_push2").box.id, "kodak_portra_800")
        XCTAssertEqual(catalog.film("kodak_ultramax_400").format(wanted: .f120), .f135)
        XCTAssertEqual(catalog.film("kodak_gold_200").format(wanted: .f120), .f120)
        XCTAssertEqual(Simulation(film: "kodak_vision3_500t").paper, "kodak_2383")
        XCTAssertEqual(Simulation(film: "kodak_portra_400").paper, "kodak_portra_endura")
    }
}
