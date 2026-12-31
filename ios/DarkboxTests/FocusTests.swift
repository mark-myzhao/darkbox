@testable import Darkbox
import CoreVideo
import XCTest

final class FocusTests: XCTestCase {
    func testScaleLearnsFromAutofocus() {
        var scale = FocusScale()
        XCTAssertEqual(scale.position(for: 0.2), 0)
        XCTAssertEqual(scale.position(for: 0.1), 0)         // too near to focus
        scale.learn(position: 0.45, at: 0.4)                // half of the travel, but too near to learn from
        XCTAssertEqual(scale.farthest, 0.8)
        scale.learn(position: 0.72, at: 1)
        XCTAssertEqual(scale.position(for: 1), 0.72, accuracy: 1e-9)
        XCTAssertEqual(scale.position(for: 0.4), 0.45, accuracy: 1e-9)
        XCTAssertEqual(scale.position(for: 1000), 0.9, accuracy: 1e-3)
    }

    func testMiddleOfDepthIgnoresHolesAndEdges() throws {
        let map = try buffer(160, 120, kCVPixelFormatType_DepthFloat32) { x, y -> Float in
            if abs(x - 80) > 20 || abs(y - 60) > 20 { return 5 }
            return x % 3 == 0 ? .nan : 1.5
        }
        XCTAssertEqual(Rangefinder.middle(of: map), 1.5)
        XCTAssertNil(Rangefinder.middle(of: try buffer(160, 120, kCVPixelFormatType_DepthFloat32) { _, _ in Float.nan }))
    }

    /// A white line down the middle: whole when sharp, moved apart above and below the split when not.
    func testSplitImageMovesApart() throws {
        let sharp = try finder(.split, defocus: 0)
        XCTAssertEqual(line(sharp, y: 280), 200, accuracy: 1)
        XCTAssertEqual(line(sharp, y: 320), 200, accuracy: 1)
        let near = try finder(.split, defocus: -0.1)        // 3 percent of the width
        XCTAssertEqual(line(near, y: 280), 212, accuracy: 1)
        XCTAssertEqual(line(near, y: 320), 188, accuracy: 1)
        XCTAssertEqual(line(near, y: 200), 200, accuracy: 1)        // outside the prisms
    }

    func testPrismsTurnDarkWithoutADistance() throws {
        let pixels = try finder(.split, defocus: nil)
        XCTAssertEqual(Int(pixels[(280 * 400 + 200) * 4]), 102, accuracy: 3)
        XCTAssertEqual(pixels[(200 * 400 + 200) * 4], 255)
    }

    func testMicroprismsBreakTheLineUp() throws {
        func brightness(_ p: [UInt8]) -> Int { (260..<340).reduce(0) { $0 + Int(p[($1 * 400 + 200) * 4]) } / 80 }
        XCTAssertGreaterThan(brightness(try finder(.prism, defocus: 0)), 250)
        XCTAssertLessThan(brightness(try finder(.prism, defocus: 0.1)), 100)
    }

    // MARK: Helpers

    private func finder(_ screen: FocusScreen, defocus: Double?) throws -> [UInt8] {
        let renderer = try XCTUnwrap(Renderer.shared, "no Metal device")
        let picture = try buffer(600, 800, kCVPixelFormatType_32BGRA) { x, _ -> UInt32 in abs(x - 300) < 5 ? 0xFFFF_FFFF : 0xFF00_0000 }
        let look = FinderLook(screen: screen, defocus: defocus, finder: CGSize(width: 400, height: 600),
                              picture: CGSize(width: 600, height: 800), magnification: 1)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 400, height: 600, mipmapped: false)
        d.usage = .renderTarget
        let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: d)), commands = try XCTUnwrap(renderer.queue.makeCommandBuffer())
        try renderer.encodeFinder(look, picture: picture, into: target, commands: commands)
        commands.commit()
        commands.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: 400 * 600 * 4)
        target.getBytes(&pixels, bytesPerRow: 1600, from: MTLRegionMake2D(0, 0, 400, 600), mipmapLevel: 0)
        return pixels
    }

    /// The middle of the bright pixels in a row, away from the rim of the prisms.
    private func line(_ pixels: [UInt8], y: Int) -> Double {
        let bright = (150..<250).filter { pixels[(y * 400 + $0) * 4] > 128 }
        return Double(bright.reduce(0, +)) / Double(max(1, bright.count))
    }

    private func buffer<Pixel>(_ width: Int, _ height: Int, _ format: OSType, _ value: (Int, Int) -> Pixel) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let options = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, format, options, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        for y in 0..<height {
            let row = (base + y * CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(to: Pixel.self)
            for x in 0..<width { row[x] = value(x, y) }
        }
        return buffer
    }
}
