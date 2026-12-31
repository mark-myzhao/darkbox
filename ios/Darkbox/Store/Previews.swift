import CoreGraphics
import Foundation
import Observation

/// The small pictures around the table: frames on the strip, the stages of the development, the film wall, and the
/// adjustment tiles.
@MainActor @Observable
final class Previews {
    private(set) var thumbnails: [UUID: CGImage] = [:]
    /// The current picture at each stop of the `Timeline`.
    private(set) var stages: [Int: CGImage] = [:]
    /// The current photo on every film.
    private(set) var films: [String: CGImage] = [:]
    /// The current negative with each setting turned far down and far up.
    private(set) var adjustments: [AdjustmentKind: AdjustmentPreview] = [:]

    @ObservationIgnored private let disk: Disk
    @ObservationIgnored private let renderer: Renderer?
    /// The latest version of each frame whose thumbnail has to be drawn, and the order to draw them in.
    @ObservationIgnored private var wanted: [UUID: Frame] = [:]
    @ObservationIgnored private var queue: [UUID] = []
    @ObservationIgnored private var isDrawingThumbnails = false
    @ObservationIgnored private var drawing: Task<Void, Never>?

    init(disk: Disk, renderer: Renderer?) {
        self.disk = disk
        self.renderer = renderer
    }

    /// Draws the thumbnail again. The old one stays until the new one is ready.
    /// Thumbnails are drawn one at a time: decoding a whole roll at once could use more memory than the app may have.
    func refreshThumbnail(of frame: Frame) {
        if wanted[frame.id] == nil { queue.append(frame.id) }
        wanted[frame.id] = frame
        guard !isDrawingThumbnails else { return }
        isDrawingThumbnails = true
        Task {
            while !queue.isEmpty { await drawThumbnail(queue.removeFirst()) }
            isDrawingThumbnails = false
        }
    }

    private func drawThumbnail(_ id: UUID) async {
        guard let renderer, let frame = wanted[id] else { return }
        let disk = disk
        let picture = await Task.detached(priority: .utility) { try? Lab.thumbnail(frame, disk: disk, renderer: renderer) }.value
        guard let latest = wanted[id] else { return }       // removed meanwhile
        if latest == frame {
            wanted[id] = nil
            if let picture { thumbnails[id] = picture }
        } else {
            queue.append(id)                                // edited meanwhile
        }
    }

    func forget(_ id: UUID) {
        wanted[id] = nil
        thumbnails[id] = nil
    }

    /// Stops drawing tiles. The ones that are there stay.
    func pause() { drawing?.cancel() }

    func clearTiles() {
        pause()
        stages = [:]
        films = [:]
        adjustments = [:]
    }

    /// Draws the stages and tiles for the picture on the table, one after another. There are no tiles to choose from if
    /// its film is locked.
    func refreshTiles(for job: RenderJob, isLocked: Bool) {
        pause()
        drawing = Task {
            await drawStages(job)
            if isLocked || Task.isCancelled { return }
            if job.frame.simulation == nil {
                await drawAdjustments(job)
            } else {
                await drawFilms(job)
            }
        }
    }

    private func drawStages(_ job: RenderJob) async {
        for (i, time) in Timeline.stops.enumerated() {
            var stage = job
            stage.time = time
            let picture = await draw(stage)
            if Task.isCancelled { return }
            stages[i] = picture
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
