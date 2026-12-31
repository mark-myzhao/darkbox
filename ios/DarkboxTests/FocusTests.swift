@testable import Darkbox
import CoreVideo
import XCTest

final class FocusTests: XCTestCase {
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

    func testPrismsTurnDarkWhileTheSharpPositionIsUnknown() throws {
        let pixels = try finder(.split, defocus: nil)
        XCTAssertEqual(Int(pixels[(280 * 400 + 200) * 4]), 102, accuracy: 3)
        XCTAssertEqual(pixels[(200 * 400 + 200) * 4], 255)
    }

    func testMicroprismsBreakTheLineUp() throws {
        func brightness(_ p: [UInt8]) -> Int { (260..<340).reduce(0) { $0 + Int(p[($1 * 400 + 200) * 4]) } / 80 }
        XCTAssertGreaterThan(brightness(try finder(.prism, defocus: 0)), 250)
        XCTAssertLessThan(brightness(try finder(.prism, defocus: 0.1)), 100)
    }

    func testColoursOfTheCameraFormat() throws {
        let picture = try pictureWithALine()
        CVPixelBufferLockBaseAddress(picture, [])
        let red: [(plane: Int, bytes: [UInt8])] = [(0, [76, 76]), (1, [85, 255])]       // pure red in the BT.601 standard
        for (plane, bytes) in red {
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(picture, plane)).assumingMemoryBound(to: UInt8.self)
            let count = CVPixelBufferGetBytesPerRowOfPlane(picture, plane) * CVPixelBufferGetHeightOfPlane(picture, plane)
            for i in 0..<count { base[i] = bytes[i % 2] }
        }
        CVPixelBufferUnlockBaseAddress(picture, [])
        CVBufferSetAttachment(picture, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_601_4, .shouldPropagate)
        let pixel = try draw(picture, .split, defocus: 0)[0..<3].map(Int.init)      // blue, green, red
        XCTAssertEqual(pixel[0], 0, accuracy: 3)
        XCTAssertEqual(pixel[1], 0, accuracy: 3)
        XCTAssertEqual(pixel[2], 255, accuracy: 3)
    }

    // MARK: Helpers

    private func finder(_ screen: FocusScreen, defocus: Double?) throws -> [UInt8] {
        try draw(pictureWithALine(), screen, defocus: defocus)
    }

    private func draw(_ picture: CVPixelBuffer, _ screen: FocusScreen, defocus: Double?) throws -> [UInt8] {
        let renderer = try XCTUnwrap(Renderer.shared, "no Metal device")
        let look = FinderLook(screen: screen, defocus: defocus, finder: CGSize(width: 400, height: 600),
                              picture: picture, magnification: 1)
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

    /// As the camera delivers it: lying on its side, brightness and colour apart. The line is upright in the finder.
    private func pictureWithALine() throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let options = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, 800, 600, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, options, &made)
        let picture = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(picture, [])
        defer { CVPixelBufferUnlockBaseAddress(picture, []) }
        for plane in 0..<2 {
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(picture, plane)), stride = CVPixelBufferGetBytesPerRowOfPlane(picture, plane)
            for y in 0..<CVPixelBufferGetHeightOfPlane(picture, plane) {
                memset(base + y * stride, plane == 1 ? 128 : abs(y - 300) < 5 ? 255 : 0, stride)       // 128 is no colour
            }
        }
        return picture
    }
}
