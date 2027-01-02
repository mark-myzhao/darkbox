import CoreGraphics
import Foundation

/// The slow work on picture files. Nothing here touches the app's state, so all of it can run in the background.
enum Lab {
    /// Stores a picture that was brought in. A negative is also analysed. For a digital photo the result is nil.
    static func takeIn(_ data: Data, id: UUID, file: String, isNegative: Bool, disk: Disk) throws -> NegativeMath.Analysis? {
        let url = disk.frame(file)
        do {
            try data.write(to: url, options: .atomic)
            guard isNegative else {
                _ = try ImageLoading.image(at: url, longEdge: 64, rawValues: false)     // fails if it is not a picture
                return nil
            }
            return try analyse(file, id: id, disk: disk)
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

    /// Cuts one exposed picture to what is on the film and stores it as a frame.
    static func develop(shot: String, exposure: Frame.Exposure, to file: String, disk: Disk) throws {
        // A 24 megapixel picture takes 100 MB, so it has to be let go before the next one.
        try autoreleasepool {
            let image = try image(of: shot, exposure: exposure, longEdge: ImageLoading.shotLongEdge, disk: disk)
            try ImageLoading.jpeg(image, quality: 0.95).write(to: disk.frame(file), options: .atomic)
        }
    }

    /// Decodes the picture of a frame, developed or not.
    static func image(of frame: Frame, longEdge: Int = ImageLoading.longEdge, disk: Disk) throws -> CGImage {
        if let exposure = frame.exposure { return try image(of: frame.file, exposure: exposure, longEdge: longEdge, disk: disk) }
        return try ImageLoading.image(at: disk.frame(frame.file), longEdge: longEdge, rawValues: frame.simulation == nil)
    }

    private static func image(of shot: String, exposure: Frame.Exposure, longEdge: Int, disk: Disk) throws -> CGImage {
        // Decoded larger where the lens cuts a small part out of it.
        let whole = min(ImageLoading.shotLongEdge, Int(Double(longEdge) / exposure.scale))
        let image = try ImageLoading.image(at: disk.shot(shot), longEdge: whole, rawValues: false)
        return try ImageLoading.crop(image, to: exposure.format, scale: exposure.scale)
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
            let image = try image(of: frame, longEdge: 480, disk: disk)
            return try renderer.thumbnail(RenderJob(frame: frame, image: renderer.texture(from: image), time: frame.finalTime), longEdge: 240)
        }
    }

    /// The pixels of a picture's file, or of what its exposure cuts out of it. Read without decoding it.
    static func size(of frame: Frame, disk: Disk) -> (width: Int, height: Int) {
        let file = frame.exposure == nil ? disk.frame(frame.file) : disk.shot(frame.file)
        let size = ImageLoading.size(at: file) ?? (width: 3, height: 2)
        guard let exposure = frame.exposure else { return size }
        if exposure.format == .f120 { return (1, 1) }
        return size.width >= size.height ? (width: 3, height: 2) : (width: 2, height: 3)
    }

    /// How a `slide` lies, and with it its shape.
    static func slideGeometry(of frame: Frame, width: Int, height: Int) -> Geometry {
        let aspect = Geometry.cropAspect(crop: frame.crop, width: width, height: height), settings = BorderSettings()
        return Geometry(width: width, height: height, crop: frame.crop, rotation: frame.rotation, flipped: frame.flipped, wholeScan: false,
                        border: FilmBorder.shape(FilmBorder.strip(for: settings, aspect: aspect), aspect: aspect, width: settings.width))
    }

    /// The picture as a piece of film on the lamp: with its edges, whatever border is chosen for saving.
    static func slide(_ frame: Frame, label: String, number: Int, longEdge: Int, disk: Disk,
                      renderer: Renderer) throws -> CGImage {
        try autoreleasepool {
            let image = try image(of: frame, longEdge: longEdge, disk: disk)
            let aspect = Geometry.cropAspect(crop: frame.crop, width: image.width, height: image.height), settings = BorderSettings()
            let border = try FilmBorder.make(FilmBorder.strip(for: settings, aspect: aspect), aspect: aspect, label: label.uppercased(),
                                             number: number, face: settings.face, width: settings.width, renderer: renderer)
            let job = RenderJob(frame: frame, image: try renderer.texture(from: image), border: border, time: frame.finalTime,
                                baseOpacity: frame.exposure == nil ? 0.88 : 0.84)
            return try renderer.thumbnail(job, longEdge: longEdge)
        }
    }
}
