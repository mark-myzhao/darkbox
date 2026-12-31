import Metal

/// Grain and halation of the simulated film. Both are sized on the film, in micrometres, so they look the same at every
/// output size.
enum Emulsion {
    static let haloRadius = 180.0

    /// Short side of the picture on film, in micrometres. Square is 6x6 on 120, anything else is taken as 135,
    /// also a 4:3 phone photo.
    static func shortSide(of image: MTLTexture) -> Double {
        let long = Double(max(image.width, image.height)), short = Double(min(image.width, image.height))
        return long / short < 1.05 ? 56_000 : 24_000
    }

    static let tileSize = 512

    /// Smoothed noise that repeats, one channel per dye layer, partly shared between them. Its mipmaps average it like a
    /// coarser scan would.
    static func grainTile(device: MTLDevice, queue: MTLCommandQueue) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: tileSize, height: tileSize, mipmapped: true)
        guard let texture = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer(),
              let blit = commands.makeBlitCommandEncoder() else { throw DarkboxError.noGPU }
        texture.replace(region: MTLRegionMake2D(0, 0, tileSize, tileSize), mipmapLevel: 0, withBytes: grainPixels(),
                        bytesPerRow: tileSize * 4)
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
        return texture
    }

    /// The same numbers as in engine.js.
    private static func grainPixels() -> [UInt8] {
        var random = Mulberry32(state: 1)
        let shared = noiseLayer(&random)
        var pixels = [UInt8](repeating: 255, count: tileSize * tileSize * 4)
        for channel in 0..<3 {
            let own = noiseLayer(&random)
            for i in own.indices {
                pixels[4 * i + channel] = UInt8(min(255, max(0, (127.5 + 390 * (0.8 * shared[i] + 0.6 * own[i])).rounded())))
            }
        }
        return pixels
    }

    private static func noiseLayer(_ random: inout Mulberry32) -> [Double] {
        let n = tileSize
        var noise = [Double](repeating: 0, count: n * n)
        for i in noise.indices { noise[i] = random.next() - 0.5 }
        var smooth = noise
        for y in 0..<n {
            let above = (y + n - 1) % n * n, here = y * n, below = (y + 1) % n * n
            for x in 0..<n {
                let left = (x + n - 1) % n, right = (x + 1) % n
                let sides = noise[here + left] + noise[here + right] + noise[above + x] + noise[below + x]
                let corners = noise[above + left] + noise[above + right] + noise[below + left] + noise[below + right]
                smooth[here + x] = (4 * noise[here + x] + 2 * sides + corners) / 16
            }
        }
        return smooth
    }

    /// A small random number generator that gives the same numbers in JavaScript.
    private struct Mulberry32 {
        var state: UInt32

        /// 0..<1
        mutating func next() -> Double {
            state &+= 0x6D2B79F5
            var t = (state ^ state >> 15) &* (1 | state)
            t = t &+ (t ^ t >> 7) &* (61 | t) ^ t
            return Double(t ^ t >> 14) / 4294967296
        }
    }
}
