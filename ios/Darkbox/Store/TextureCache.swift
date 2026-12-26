import Metal

/// Decodes full-size pictures one at a time and keeps the last few on the GPU.
@MainActor
final class TextureCache {
    /// A 4096 px picture takes about 45 MB.
    private let capacity = 3
    private let disk: Disk
    private let renderer: Renderer
    private var recent: [(id: UUID, isNegative: Bool, texture: MTLTexture)] = []
    private var loading: Task<MTLTexture, Error>?

    init(disk: Disk, renderer: Renderer) {
        self.disk = disk
        self.renderer = renderer
    }

    /// Negatives and photos are decoded differently, so a picture that changed sides has to be loaded again.
    func cached(_ frame: Frame) -> MTLTexture? {
        recent.first { $0.id == frame.id && $0.isNegative == (frame.simulation == nil) }?.texture
    }

    func empty() { recent = [] }

    func forget(_ id: UUID) { recent.removeAll { $0.id == id } }

    /// Throws `CancellationError` if a later call replaced this one before its turn came.
    func load(_ frame: Frame) async throws -> MTLTexture {
        let previous = loading
        previous?.cancel()
        let url = disk.frame(frame.file), isNegative = frame.simulation == nil, renderer = renderer
        let task = Task.detached(priority: .userInitiated) { () -> MTLTexture in
            _ = await previous?.result
            try Task.checkCancellation()
            return try autoreleasepool { try renderer.texture(from: ImageLoading.image(at: url, rawValues: isNegative)) }
        }
        loading = task
        let texture = try await task.value
        forget(frame.id)
        recent.insert((frame.id, isNegative, texture), at: 0)
        recent = Array(recent.prefix(capacity))
        return texture
    }
}
