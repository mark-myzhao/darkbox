import CoreGraphics
import Foundation

/// The slow work on picture files. Nothing here touches the app's state, so all of it can run in the background.
enum Lab {
    /// Stores a picture that was brought in. With `detectNegative` it is also analysed, and the result is returned
    /// when it looks like a negative; otherwise the picture is a digital photo and the result is nil.
    static func takeIn(_ data: Data, id: UUID, file: String, detectNegative: Bool, disk: Disk) throws -> NegativeMath.Analysis? {
        let url = disk.frame(file)
        do {
            try data.write(to: url, options: .atomic)
            guard detectNegative else {
                _ = try ImageLoading.image(at: url, longEdge: 64, rawValues: false)     // fails if it is not a picture
                return nil
            }
            let analysis = try analyse(file, id: id, disk: disk)
            if analysis.negativeScore > 0 { return analysis }
            try? FileManager.default.removeItem(at: disk.stat(id))
            return nil
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// Analyses a negative and keeps its small version, which `solve` needs again later.
    static func analyse(_ file: String, id: UUID, disk: Disk) throws -> NegativeMath.Analysis {
        let (analysis, small) = try autoreleasepool {
            try ImageLoading.analyseNegative(ImageLoading.image(at: disk.frame(file), rawValues: true))
        }
        try Data(small.bytes).write(to: disk.stat(id), options: .atomic)
        return analysis
    }

    /// Crops one exposed picture to the roll's format and stores it as a frame.
    /// `scale` is how much of the largest possible crop the finder showed.
    static func develop(shot: String, format: FilmFormat, scale: Double, to file: String, disk: Disk) throws {
        // A 24 megapixel picture takes 100 MB, so it has to be let go before the next one.
        try autoreleasepool {
            try ImageLoading.cropShot(at: disk.shot(shot), to: format, scale: scale).write(to: disk.frame(file), options: .atomic)
        }
    }

    /// Works out the colour of every frame on a negative roll. Frames of one roll share their film's slopes.
    static func solve(_ frames: [Frame], isGold: Bool, disk: Disk) -> [UUID: NegativeMath.Solution] {
        let loaded = frames.compactMap { frame -> (frame: Frame, d0: [Double], stats: NegativeMath.Stats)? in
            guard let d0 = frame.analysis?.d0, let data = try? Data(contentsOf: disk.stat(frame.id)) else { return nil }
            return (frame, d0, NegativeMath.stats(of: [UInt8](data), d0: d0))
        }
        let shared: [Double]? = isGold ? NegativeMath.gold : loaded.count > 1 ? NegativeMath.fit(loaded.map(\.stats)).slope : nil
        return Dictionary(uniqueKeysWithValues: loaded.map { frame, d0, stats in
            (frame.id, NegativeMath.solve(stats, d0: d0, slope: frame.ownColour ? nil : shared,
                                          base: frame.pickedBase, gray: frame.pickedGray))
        })
    }

    static func thumbnail(_ frame: Frame, disk: Disk, renderer: Renderer) throws -> CGImage {
        try autoreleasepool {
            let image = try ImageLoading.image(at: disk.frame(frame.file), longEdge: 480, rawValues: frame.simulation == nil)
            return try renderer.thumbnail(RenderJob(frame: frame, image: renderer.texture(from: image)), longEdge: 240)
        }
    }
}
