import CoreGraphics
import Foundation

/// Draws the pieces of film on the viewing table, one at a time, and keeps the latest.
actor Slides {
    private final class Entry {
        let frame: Frame, number: Int, picture: CGImage
        init(_ frame: Frame, number: Int, _ picture: CGImage) { (self.frame, self.number, self.picture) = (frame, number, picture) }
    }

    /// Of a picture on the table and of one in the loupe, in pixels.
    static let longEdge = 560, sharpLongEdge = 2700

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
    /// Only those of the usual size are kept.
    func picture(of frame: Frame, label: String, number: Int, longEdge: Int) -> CGImage? {
        let key = frame.id as NSUUID, isKept = longEdge == Self.longEdge
        if isKept, let entry = drawn.object(forKey: key), entry.frame == frame.look, entry.number == number { return entry.picture }
        guard !Task.isCancelled, let renderer,
              let picture = try? Lab.slide(frame, label: label, number: number, longEdge: longEdge, disk: disk,
                                           renderer: renderer) else { return nil }
        if isKept { drawn.setObject(Entry(frame.look, number: number, picture), forKey: key) }
        return picture
    }
}
