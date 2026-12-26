import CoreGraphics
import Foundation
import Observation

/// The small pictures around the table: frames on the strip, the film wall, and the adjustment tiles.
@MainActor @Observable
final class Previews {
    private(set) var thumbnails: [UUID: CGImage] = [:]
    /// The current photo on every film.
    private(set) var films: [String: CGImage] = [:]
    /// The current negative with each setting turned far down and far up.
    private(set) var adjustments: [AdjustmentKind: AdjustmentPreview] = [:]

    @ObservationIgnored private let disk: Disk
    @ObservationIgnored private let renderer: Renderer?
    /// The latest version of each frame whose thumbnail is being drawn.
    @ObservationIgnored private var wanted: [UUID: Frame] = [:]
    @ObservationIgnored private var drawing: Task<Void, Never>?

    init(disk: Disk, renderer: Renderer?) {
        self.disk = disk
        self.renderer = renderer
    }

    /// Draws the thumbnail again. The old one stays until the new one is ready.
    func refreshThumbnail(of frame: Frame) {
        let isDrawing = wanted[frame.id] != nil
        wanted[frame.id] = frame
        guard let renderer, !isDrawing else { return }
        let disk = disk
        Task {
            while let next = wanted[frame.id] {
                let picture = await Task.detached(priority: .utility) {
                    try? Lab.thumbnail(next, disk: disk, renderer: renderer)
                }.value
                guard wanted[frame.id] == next else { continue }        // edited or removed meanwhile
                wanted[frame.id] = nil
                if let picture { thumbnails[frame.id] = picture }
            }
        }
    }

    func forget(_ id: UUID) {
        wanted[id] = nil
        thumbnails[id] = nil
    }

    func clearTiles() {
        drawing?.cancel()
        films = [:]
        adjustments = [:]
    }

    /// Draws the tiles for the picture on the table, one after another.
    func refreshTiles(for job: RenderJob) {
        drawing?.cancel()
        drawing = Task {
            if job.frame.simulation == nil {
                await drawAdjustments(job)
            } else {
                await drawFilms(job)
            }
        }
    }

    private func drawAdjustments(_ job: RenderJob) async {
        for kind in AdjustmentKind.allCases {
            let ends = kind.previewJobs(job)
            let low = await draw(ends.low), high = await draw(ends.high)
            if Task.isCancelled { return }
            if let low, let high { adjustments[kind] = AdjustmentPreview(low: low, high: high) }
        }
    }

    private func drawFilms(_ job: RenderJob) async {
        for film in FilmCatalog.shared.films {
            var other = job
            other.frame.simulation?.film = film.id
            let picture = await draw(other)
            if Task.isCancelled { return }
            films[film.id] = picture
        }
    }

    private func draw(_ job: RenderJob) async -> CGImage? {
        guard let renderer else { return nil }
        return await Task.detached(priority: .utility) { try? renderer.thumbnail(job, longEdge: 300) }.value
    }
}
