import CoreVideo
import ImageIO
import Metal

/// One picture to draw: everything the shader needs besides the output size.
struct RenderJob {
    var frame: Frame
    var image: MTLTexture
    var border: FilmBorder?
    var time = 1.0
    var wholeScan = false
    var dissolve = false
    var showOriginal = false
    /// Below 1, light comes through the film around the picture, and freely through its holes.
    var baseOpacity = 1.0

    var geometry: Geometry {
        Geometry(width: image.width, height: image.height, crop: frame.crop, rotation: frame.rotation,
                 flipped: frame.flipped, wholeScan: wholeScan, border: border?.shape)
    }
    func outputSize(longEdge: Int) -> (Int, Int) {
        Geometry.outputSize(width: image.width, height: image.height, crop: frame.crop, rotation: frame.rotation,
                            flipped: frame.flipped, border: border?.shape, longEdge: longEdge)
    }
}

/// How the finder looks while focusing by hand. Has to match `Finder` in Shader.swift, field by field.
struct FinderLook {
    /// The part of the live picture that the finder shows, across and down.
    var visible: SIMD2<Float>
    var aspect: Float
    var shift: Float
    var hasMicroprisms, isBlind: Float
    /// Of red and blue in the brightness, for turning the camera's format into colours. Two standards are in use.
    var weights: SIMD2<Float>

    /// - magnification: how much the finder enlarges the largest crop that has its shape.
    /// - defocus: from the lens to its right position, on the scale of 0...1 that iOS uses. Nil if not known.
    init(screen: FocusScreen, defocus: Double?, finder: CGSize, picture: CVPixelBuffer, magnification: Double) {
        let shape = finder.width / finder.height
        let pictureShape = Double(CVPixelBufferGetHeight(picture)) / Double(CVPixelBufferGetWidth(picture))     // it lies on its side
        visible = SIMD2(Float(min(1, shape / pictureShape) / magnification), Float(min(1, pictureShape / shape) / magnification))
        aspect = Float(shape)
        // A phone's lens is so short that the true shift could not be seen, so it is enlarged. It stays inside the prisms.
        shift = Float(min(0.1, max(-0.1, (defocus ?? 0) * 0.3)))
        hasMicroprisms = screen == .prism ? 1 : 0
        isBlind = defocus == nil ? 1 : 0
        let matrix = CVBufferCopyAttachment(picture, kCVImageBufferYCbCrMatrixKey, nil) as? String
        weights = matrix == kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String ? SIMD2(0.299, 0.114) : SIMD2(0.2126, 0.0722)
    }
}

/// Draws pictures with Metal. Safe to use from any thread.
final class Renderer: @unchecked Sendable {
    static let shared = try? Renderer()

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let rgba: MTLRenderPipelineState
    private let bgra: MTLRenderPipelineState
    private let light: MTLRenderPipelineState
    private let blur: MTLRenderPipelineState
    private let finder: MTLRenderPipelineState
    private let blank: MTLTexture
    private let grain: MTLTexture
    private let lock = NSLock()
    private var luts: [String: MTLTexture] = [:]
    private var videoTextures: CVMetalTextureCache?

    /// Has to match `Uniforms` in Shader.swift, field by field.
    private struct Uniforms {
        var row0, row1, d0, slope, offset, base, levels, crop, window, tone, emulsion: SIMD4<Float>
        var time, lightGain, lutSize, baseOpacity: Float
        var showsWholeScan, hasBorder, runsAcross, dissolves, isSimulation, isScan, isReversal, showsOriginal: Float
    }

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw DarkboxError.noGPU }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: Shader.source, options: nil)
        func pipeline(_ fragment: String, _ format: MTLPixelFormat) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "picture_vertex")
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.colorAttachments[0].pixelFormat = format
            return try device.makeRenderPipelineState(descriptor: d)
        }
        rgba = try pipeline("picture_fragment", .rgba8Unorm)
        bgra = try pipeline("picture_fragment", .bgra8Unorm)
        light = try pipeline("light_fragment", .rgba8Unorm)
        blur = try pipeline("blur_fragment", .rgba8Unorm)
        finder = try pipeline("finder_fragment", .bgra8Unorm)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        guard let blank = device.makeTexture(descriptor: d) else { throw DarkboxError.noGPU }
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](arrayLiteral: 0, 0, 0, 255), bytesPerRow: 4)
        self.blank = blank
        grain = try Emulsion.grainTile(device: device, queue: queue)
        CVMetalTextureCacheCreate(nil, nil, device, nil, &videoTextures)
    }

    // MARK: Textures

    func texture(from pixels: PixelBuffer) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: pixels.width, height: pixels.height,
                                                         mipmapped: false)
        guard let t = device.makeTexture(descriptor: d) else { throw DarkboxError.noGPU }
        pixels.bytes.withUnsafeBytes {
            t.replace(region: MTLRegionMake2D(0, 0, pixels.width, pixels.height), mipmapLevel: 0,
                      withBytes: $0.baseAddress!, bytesPerRow: pixels.width * 4)
        }
        return t
    }

    func texture(from image: CGImage) throws -> MTLTexture {
        try texture(from: PixelBuffer(image, width: image.width, height: image.height))
    }

    /// A 33-cube as a strip. The numbers in the PNG are data, so they are read without colour management.
    func lut(_ name: String) throws -> MTLTexture {
        lock.lock()
        defer { lock.unlock() }
        if let t = luts[name] { return t }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let raw = image.copy(colorSpace: ImageLoading.sRGB)
        else { throw DarkboxError.unreadableImage }
        let t = try texture(from: raw)
        luts[name] = t
        return t
    }

    // MARK: Drawing

    func encode(_ job: RenderJob, into target: MTLTexture, commands: MTLCommandBuffer) throws {
        let uniforms = uniforms(for: job, width: Double(target.width), height: Double(target.height))
        var print: MTLTexture = blank, negative: MTLTexture = blank, glow: MTLTexture = blank
        if let simulation = job.frame.simulation, !simulation.isScan {
            glow = try halation(of: job.image, commands: commands)
            if FilmCatalog.shared.film(simulation.film).isNegative {
                print = try lut("\(simulation.film)__\(simulation.paper)")
                negative = try lut("\(simulation.film)__neg")
            } else {
                print = try lut("\(simulation.film)__scan")
                negative = print
            }
        }
        try fill(target, with: target.pixelFormat == .bgra8Unorm ? bgra : rgba, uniforms: uniforms,
                 textures: [job.image, job.border?.texture ?? blank, print, negative, glow, grain], commands: commands)
    }

    private func fill<U>(_ target: MTLTexture, with pipeline: MTLRenderPipelineState, uniforms: U, textures: [MTLTexture],
                         commands: MTLCommandBuffer) throws {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { throw DarkboxError.cannotRender }
        e.setRenderPipelineState(pipeline)
        withUnsafeBytes(of: uniforms) { e.setFragmentBytes($0.baseAddress!, length: MemoryLayout<U>.stride, index: 0) }
        e.setFragmentTextures(textures, range: 0..<textures.count)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }

    /// The light around bright spots that comes back from the film base: the photo made small and blurred.
    private func halation(of image: MTLTexture, commands: MTLCommandBuffer) throws -> MTLTexture {
        let scale = 512 / Double(max(image.width, image.height))
        let width = Int((Double(image.width) * scale).rounded()), height = Int((Double(image.height) * scale).rounded())
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        guard let a = device.makeTexture(descriptor: d), let b = device.makeTexture(descriptor: d) else { throw DarkboxError.noGPU }
        let pixel = SIMD2(1 / Float(width), 1 / Float(height))
        let radius = Float(Emulsion.haloRadius / Emulsion.shortSide(of: image) * Double(min(width, height)))
        try fill(a, with: light, uniforms: pixel, textures: [image], commands: commands)
        try fill(b, with: blur, uniforms: SIMD3(pixel.x, 0, radius), textures: [a], commands: commands)
        try fill(a, with: blur, uniforms: SIMD3(0, pixel.y, radius), textures: [b], commands: commands)
        return a
    }

    private func uniforms(for job: RenderJob, width: Double, height: Double) -> Uniforms {
        let frame = job.frame, geometry = job.geometry, adjustments = frame.adjustments
        let solution = frame.solution ?? NegativeMath.Solution()
        let film = frame.simulation.map { FilmCatalog.shared.film($0.film) }
        let isScan = frame.simulation?.isScan ?? false
        let light = pow(2, frame.simulation?.exposure ?? 0) / (film == nil || isScan ? 1 : FilmCatalog.shared.gain)

        let range = solution.high - solution.low
        let warm = (adjustments.warmth + 12) / 100 * 0.16 * range, tint = adjustments.tint / 100 * 0.12 * range
        let offset = [solution.offset[0] + warm * 0.6 + tint * 0.5, solution.offset[1] - tint * 0.5, solution.offset[2] - warm]
        let levels = [solution.low, solution.high, solution.gamma * pow(2, -adjustments.exposure / 110),
                      1 + max(0, adjustments.exposure) / 500]
        let window = geometry.window
        let emulsion: [Double] = film.map { film in
            let tiles = Emulsion.shortSide(of: job.image) / film.grain / Double(Emulsion.tileSize * min(job.image.width, job.image.height))
            return [Double(job.image.width) * tiles, Double(job.image.height) * tiles, film.halo]
        } ?? [0, 0, 0]
        let tone = [1.15 * (1 + adjustments.saturation / 100), 0.24 + adjustments.contrast / 100 * 0.45,
                    (window[2] - window[0]) * (geometry.swapped ? height : width),
                    (window[3] - window[1]) * (geometry.swapped ? width : height)]

        func vector(_ v: [Double]) -> SIMD4<Float> { SIMD4(Float(v[0]), Float(v[1]), Float(v[2]), v.count > 3 ? Float(v[3]) : 0) }
        func flag(_ isOn: Bool) -> Float { isOn ? 1 : 0 }
        return Uniforms(
            row0: vector(geometry.row0), row1: vector(geometry.row1),
            d0: vector(frame.analysis?.d0 ?? [0, 0, 0]), slope: vector(solution.slope), offset: vector(offset),
            base: vector(baseColour(of: frame, film: film)), levels: vector(levels),
            crop: vector(geometry.crop), window: vector(window), tone: vector(tone), emulsion: vector(emulsion),
            time: Float(job.time),
            lightGain: Float(light),
            lutSize: Float(FilmCatalog.shared.n), baseOpacity: Float(job.baseOpacity),
            showsWholeScan: flag(job.wholeScan), hasBorder: flag(job.border != nil && !job.wholeScan),
            runsAcross: flag(job.border.map { !$0.shape.alongX } ?? false), dissolves: flag(job.dissolve),
            isSimulation: flag(film != nil), isScan: flag(isScan),
            isReversal: flag(film.map { !$0.isNegative } ?? false),
            showsOriginal: flag(job.showOriginal)
        )
    }

    /// The colour of the clear film around the picture, 0...1.
    private func baseColour(of frame: Frame, film: FilmStock?) -> [Double] {
        if let film { return film.base.map { $0.map { $0 / 255 } } ?? [0.03, 0.03, 0.03] }
        if let picked = frame.pickedBase { return picked.map { $0 / 255 } }
        return zip(frame.analysis?.base ?? [0.93, 0.6, 0.42], [0.99, 0.79, 0.62]).map { min($0, $1) }
    }

    func render(_ job: RenderJob, width: Int, height: Int) throws -> PixelBuffer {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        guard let target = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer() else { throw DarkboxError.noGPU }
        try encode(job, into: target, commands: commands)
        commands.commit()
        commands.waitUntilCompleted()
        if let error = commands.error { throw error }
        var out = [UInt8](repeating: 0, count: width * height * 4)
        out.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return PixelBuffer(bytes: out, width: width, height: height)
    }

    /// Small picture whose long side is `longEdge` pixels.
    func thumbnail(_ job: RenderJob, longEdge: Int) throws -> CGImage {
        let a = job.geometry.screenAspect, l = Double(longEdge)
        let w = max(2, Int(a >= 1 ? l : l * a)), h = max(2, Int(a >= 1 ? l / a : l))
        let pixels = try render(job, width: w, height: h)
        guard let image = pixels.cgImage(isOpaque: job.baseOpacity == 1) else { throw DarkboxError.cannotRender }
        return image
    }

    func render(_ job: RenderJob, into buffer: CVPixelBuffer) throws {
        guard let commands = queue.makeCommandBuffer() else { throw DarkboxError.noGPU }
        let (target, owner) = try texture(sharing: buffer, .bgra8Unorm, plane: 0)
        try encode(job, into: target, commands: commands)
        commands.addCompletedHandler { _ in _ = owner }
        commands.commit()
        commands.waitUntilCompleted()
        if let error = commands.error { throw error }
    }

    /// Draws a live picture of the camera the way a focusing screen shows it.
    func encodeFinder(_ look: FinderLook, picture: CVPixelBuffer, into target: MTLTexture, commands: MTLCommandBuffer) throws {
        let (brightness, owner) = try texture(sharing: picture, .r8Unorm, plane: 0)
        let (colour, owner2) = try texture(sharing: picture, .rg8Unorm, plane: 1)
        try fill(target, with: finder, uniforms: look, textures: [brightness, colour], commands: commands)
        commands.addCompletedHandler { _ in _ = (owner, owner2) }
    }

    /// A texture that uses the buffer's own memory. Plane 1, if there is one, holds the colours at half the size.
    /// The owner has to live as long as the GPU works with it.
    private func texture(sharing buffer: CVPixelBuffer, _ format: MTLPixelFormat, plane: Int) throws -> (MTLTexture, owner: CVMetalTexture) {
        guard let cache = videoTextures else { throw DarkboxError.noGPU }
        var owner: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, format, CVPixelBufferGetWidth(buffer) / (plane + 1),
                                                  CVPixelBufferGetHeight(buffer) / (plane + 1), plane, &owner)
        guard let owner, let texture = CVMetalTextureGetTexture(owner) else { throw DarkboxError.cannotRender }
        return (texture, owner)
    }

    /// Mean colour (0...255) of a small patch, for the eyedroppers. `x` and `y` are 0...1 on the drawn picture.
    /// `brightest` averages only the top 15 percent, because the clear film edge is very narrow.
    func sample(_ job: RenderJob, x: Double, y: Double, brightest: Bool) -> [Double] {
        let g = job.geometry, t = job.image
        let W = Double(t.width), H = Double(t.height)
        let px = (g.crop[0] + (g.row0[0] * x + g.row0[1] * y + g.row0[2]) * (g.crop[2] - g.crop[0])) * W
        let py = (g.crop[1] + (g.row1[0] * x + g.row1[1] * y + g.row1[2]) * (g.crop[3] - g.crop[1])) * H
        let n = min(t.width, t.height, max(5, Int((W / (brightest ? 110 : 250)).rounded())))
        let ox = min(t.width - n, max(0, Int(px) - n / 2)), oy = min(t.height - n, max(0, Int(py) - n / 2))
        var d = [UInt8](repeating: 0, count: n * n * 4)
        t.getBytes(&d, bytesPerRow: n * 4, from: MTLRegionMake2D(ox, oy, n, n), mipmapLevel: 0)
        var picks = Array(stride(from: 0, to: d.count, by: 4))
        if brightest {
            picks.sort { d[$0 + 1] > d[$1 + 1] }
            picks = Array(picks.prefix(Int((Double(picks.count) * 0.15).rounded(.up))))
        }
        return (0..<3).map { k in picks.reduce(0.0) { $0 + Double(d[$1 + k]) } / Double(picks.count) }
    }
}
