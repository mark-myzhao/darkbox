import CoreGraphics
import Foundation
import ImageIO

enum DarkboxError: LocalizedError {
    case unreadableImage, noGPU, cannotRender, cannotWriteVideo, noPhotosAccess
    var errorDescription: String? {
        switch self {
        case .unreadableImage: tr("这张图片打不开")
        case .noGPU, .cannotRender: tr("画面没有渲染出来")
        case .cannotWriteVideo: tr("视频没有写成")
        case .noPhotosAccess: tr("没有相册权限，请到 设置 > 暗盒 里打开")
        }
    }
}

/// 8-bit RGBA pixels in sRGB, row by row from the top.
struct PixelBuffer {
    var bytes: [UInt8]
    var width: Int
    var height: Int

    init(bytes: [UInt8], width: Int, height: Int) {
        (self.bytes, self.width, self.height) = (bytes, width, height)
    }

    /// Draws part of an image (in its own pixels, from the top left) at the given size.
    init(_ image: CGImage, source: CGRect? = nil, width: Int, height: Int) throws {
        guard let part = source.map({ image.cropping(to: $0) }) ?? image else { throw DarkboxError.unreadableImage }
        var data = [UInt8](repeating: 255, count: width * height * 4)
        let ok = data.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: ImageLoading.sRGB,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.interpolationQuality = .high
            c.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { throw DarkboxError.unreadableImage }
        self.init(bytes: data, width: width, height: height)
    }

    /// If it is not opaque, the colours have to be multiplied by the opacity already.
    func cgImage(isOpaque: Bool = true) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        let alpha: CGImageAlphaInfo = isOpaque ? .noneSkipLast : .premultipliedLast
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: ImageLoading.sRGB, bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

enum ImageLoading {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    static let longEdge = 4096
    /// For shots, of which the lens may keep only a small part.
    static let shotLongEdge = 8192

    /// Decodes with the camera's orientation applied. `rawValues` keeps the stored channel values instead of
    /// converting them to sRGB, which would clip the orange of a negative.
    static func image(at url: URL, longEdge: Int = longEdge, rawValues: Bool) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longEdge,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw DarkboxError.unreadableImage }
        guard rawValues, image.colorSpace?.model == .rgb else { return image }
        return image.copy(colorSpace: sRGB) ?? image
    }

    /// The small versions the analysis works on.
    static func analyseNegative(_ image: CGImage) throws -> (NegativeMath.Analysis, PixelBuffer) {
        let W = Double(image.width), H = Double(image.height)
        let scan = try PixelBuffer(image, width: 600, height: max(8, Int((600 * H / W).rounded())))
        let crop = NegativeMath.findCrop(rgba: scan.bytes, width: scan.width, height: scan.height)
        let cw = (crop[2] - crop[0]) * W, ch = (crop[3] - crop[1]) * H
        let wide = cw >= ch
        let frame = try PixelBuffer(image, source: CGRect(x: crop[0] * W, y: crop[1] * H, width: cw, height: ch),
                                    width: wide ? 360 : 240, height: wide ? 240 : 360)
        return (NegativeMath.analyse(scan: scan.bytes, width: scan.width, height: scan.height, crop: crop, frame: frame.bytes), frame)
    }

    /// The size of a picture with the camera's orientation applied.
    static func size(at url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let isOnItsSide = (properties[kCGImagePropertyOrientation] as? Int ?? 1) > 4
        return isOnItsSide ? (height, width) : (width, height)
    }

    /// When the camera says the picture was taken.
    static func dateTaken(at url: URL) -> Date? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return format.date(from: text)
    }

    /// Crops a shot to the format: 3:2 (or 2:3 when held upright) on 135, square on 120.
    /// `scale` is the size relative to the largest crop of that shape.
    static func crop(_ image: CGImage, to format: FilmFormat, scale: Double = 1) throws -> CGImage {
        let w = Double(image.width), h = Double(image.height)
        let a = format == .f120 ? 1 : w >= h ? 1.5 : 1 / 1.5
        let cw = (min(w, h * a) * scale).rounded(), ch = (min(h, w / a) * scale).rounded()
        guard let part = image.cropping(to: CGRect(x: ((w - cw) / 2).rounded(), y: ((h - ch) / 2).rounded(), width: cw, height: ch)) else {
            throw DarkboxError.unreadableImage
        }
        return part
    }

    static func jpeg(_ image: CGImage, quality: Double) throws -> Data {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            throw DarkboxError.cannotRender
        }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw DarkboxError.cannotRender }
        return data as Data
    }
}
