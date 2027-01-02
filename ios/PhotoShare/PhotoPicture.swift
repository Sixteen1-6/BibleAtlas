// Making pictures small, without ever holding a large one whole: a widget gets little
// memory, and a phone's own photos are many times larger than any widget.

import ImageIO
import UIKit
import UniformTypeIdentifiers

enum PhotoPicture {
    /// How many dots a copy may have: about as many as the largest widget, 1,100 by 1,700.
    /// Counted in dots and not by its longest side, since they are what fills the memory.
    static let most = 1_900_000.0

    /// The size of a picture as it is seen, and whether it lies as it is seen.
    private static func size(_ s: CGImageSource) -> (size: CGSize, isUpright: Bool)? {
        guard let p = CGImageSourceCopyPropertiesAtIndex(s, 0, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any],
              let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w > 0, h > 0 else { return nil }
        // 5 to 8 are pictures that lie on their side.
        let turned = (p[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return (turned >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h), turned == 1)
    }

    /// Our copy of a picture, upright. A JPEG that is upright and small enough is copied as it is, so
    /// that it loses nothing; any other is made into one. False if it is no picture this iPhone can
    /// read. A file that cannot be opened now throws, and may be tried again.
    static func copy(_ from: URL, to: URL) throws -> Bool {
        let longest: Int, isReady: Bool, image: CGImage
        do {
            guard let s = CGImageSourceCreateWithURL(from as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), let (size, isUpright) = size(s) else { return try isOpen(from) }
            let down = min(1, (most / (size.width * size.height)).squareRoot())
            longest = max(1, Int(max(size.width, size.height) * down))
            isReady = isUpright && down == 1 && CGImageSourceGetType(s) as String? == UTType.jpeg.identifier
            // Read once whatever it is, so that a broken file is found here and not in the widget.
            guard let small = CGImageSourceCreateThumbnailAtIndex(s, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: longest,
            ] as CFDictionary) else { return try isOpen(from) }
            image = small
        }
        if isReady {
            try FileManager.default.copyItem(at: from, to: to)
            return true
        }
        guard let d = CGImageDestinationCreateWithURL(to as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        // Only the picture: where and when it was taken stays behind.
        CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw CocoaError(.fileWriteUnknown) }
        return true
    }

    /// False for a file that opens and is no picture. One that does not open throws.
    private static func isOpen(_ file: URL) throws -> Bool {
        let h = try FileHandle(forReadingFrom: file)
        defer { try? h.close() }
        _ = try h.read(upToCount: 1)
        return false
    }

    /// The middle of one of our copies, in the shape of a widget of this many dots, and never more dots than
    /// the copy itself has there. Only the copy and this are in memory, and only this is left after.
    static func fill(_ url: URL, width: Int, height: Int) -> CGImage? {
        autoreleasepool {
            guard width > 0, height > 0, let s = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
            let iw = Double(image.width), ih = Double(image.height), up = max(Double(width) / iw, Double(height) / ih), down = min(1, up)
            let w = max(1, (Double(width) / up * down).rounded()), h = max(1, (Double(height) / up * down).rounded())
            let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
            guard let page = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            page.interpolationQuality = .high
            // To the edge, whatever the rounding did.
            let scale = max(w / iw, h / ih)
            page.draw(image, in: CGRect(x: (w - iw * scale) / 2, y: (h - ih * scale) / 2, width: iw * scale, height: ih * scale))
            return page.makeImage()
        }
    }
}
