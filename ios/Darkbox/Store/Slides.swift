import CoreGraphics
import Foundation

/// Draws the pieces of film on the viewing table, one at a time, and keeps the latest.
actor Slides {
    private final class Entry {
        let frame: Frame, number: Int, picture: CGImage
        init(_ frame: Frame, number: Int, _ picture: CGImage) { (self.frame, self.number, self.picture) = (frame, number, picture) }
    }

    /// Of a picture that is not sharp, in pixels.
    static let longEdge = 560

    private let disk: Disk
    private let renderer: Renderer?
    /// One takes about 1 MB. The cache lets go of them by itself when memory gets short.
    private let drawn = NSCache<NSUUID, Entry>()

    init(disk: Disk, renderer: Renderer?) {
        self.disk = disk
        self.renderer = renderer
        drawn.countLimit = 60
    }

    /// Nil if the picture cannot be opened, or if nobody waits for it any more.
    /// A sharp one is large enough for the loupe, and is not kept.
    func picture(of frame: Frame, label: String, number: Int, isSharp: Bool) -> CGImage? {
        let key = frame.id as NSUUID
        if !isSharp, let entry = drawn.object(forKey: key), entry.frame == frame.look, entry.number == number { return entry.picture }
        guard !Task.isCancelled, let renderer,
              let picture = try? Lab.slide(frame, label: label, number: number, longEdge: isSharp ? 2700 : Self.longEdge, disk: disk,
                                           renderer: renderer) else { return nil }
        if !isSharp { drawn.setObject(Entry(frame.look, number: number, picture), forKey: key) }
        return picture
    }
}
