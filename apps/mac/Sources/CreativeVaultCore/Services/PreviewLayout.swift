import CoreGraphics
import Foundation
import ImageIO

/// How big to draw a saved preview, so it sits whole and readable in the middle of its space.
///
/// Captures are 2x or more, so a preview's natural size is half its pixels. A tiny item (an
/// icon, a button, a line of text) grows until its long side is readable, but never past
/// twice its natural size (one image pixel per point), so it stays sharp. Anything bigger
/// than its space shrinks to fit, whole, never cropped.
public enum PreviewFit {
    /// Largest growth over the natural size.
    public static let maxUpscale: CGFloat = 2

    /// Half the pixels: the size of a 2x capture on a Retina screen.
    public static func naturalSize(pixels: CGSize) -> CGSize {
        CGSize(width: pixels.width / 2, height: pixels.height / 2)
    }

    /// Below this long side (in points) a save is small: an icon, a tiny image. The detail
    /// grows it to `smallShare` of its stage's short side, with Actual size to see it 1:1.
    public static let smallLongSide: CGFloat = 64
    public static let smallShare: CGFloat = 0.35

    public static func isSmall(_ natural: CGSize) -> Bool {
        natural.width > 0 && natural.height > 0 && max(natural.width, natural.height) < smallLongSide
    }

    /// The long side a small save grows to in a stage of this size.
    public static func smallReadableLongSide(available: CGSize) -> CGFloat {
        min(available.width, available.height) * smallShare
    }

    /// The size to draw at inside `available`, growing a small item towards `readableLongSide`
    /// by at most `upscale` times its natural size.
    public static func size(natural: CGSize, available: CGSize, readableLongSide: CGFloat, upscale: CGFloat = maxUpscale) -> CGSize {
        guard natural.width > 0, natural.height > 0, available.width > 0, available.height > 0 else { return .zero }
        let grow = min(upscale, max(1, readableLongSide / max(natural.width, natural.height)))
        let fit = min(available.width / natural.width, available.height / natural.height)
        let scale = min(grow, fit)
        return CGSize(width: (natural.width * scale).rounded(), height: (natural.height * scale).rounded())
    }

    /// A page much taller than its space scrolls instead of shrinking to a sliver: true when
    /// it is more than twice as tall, for its width, as the space, and taller than the space.
    public static func scrolls(natural: CGSize, available: CGSize) -> Bool {
        guard natural.width > 0, available.width > 0, available.height > 0 else { return false }
        return natural.height / natural.width > 2 * (available.height / available.width) && natural.height > available.height
    }

    /// The size of a scrolling page: as wide as it can be up to its natural width (grown like
    /// `size` when small), and as tall as its aspect needs.
    public static func scrollingSize(natural: CGSize, width: CGFloat, readableLongSide: CGFloat) -> CGSize {
        guard natural.width > 0, natural.height > 0, width > 0 else { return .zero }
        let grow = min(maxUpscale, max(1, readableLongSide / max(natural.width, natural.height)))
        let shown = min(width, natural.width * grow)
        return CGSize(width: shown.rounded(), height: (shown * natural.height / natural.width).rounded())
    }
}

/// What a preview image looks like, measured once on a small copy: how much of it is see
/// through, and how light its visible pixels are. A mostly see through preview (an icon, a
/// logo) is drawn straight on the canvas instead of in a frame, and gets a backing of the
/// opposite tone when it would vanish into the canvas (a black logo in dark mode).
public struct ImageTraits: Equatable, Sendable {
    /// Share of pixels that are mostly see through, 0 to 1.
    public var transparentFraction: Double
    /// Average relative luminance of the visible pixels, 0 (black) to 1 (white). Nil when
    /// nothing is visible.
    public var luminance: Double?
    /// The average colour around the edge: the page's own background, for the canvas around
    /// a preview so it runs edge to edge. Nil when the edge is see through.
    public var edge: RGBColour?
    /// The average colour of the bottom row, which a tall page fades into.
    public var bottomEdge: RGBColour?

    public init(transparentFraction: Double, luminance: Double?, edge: RGBColour? = nil, bottomEdge: RGBColour? = nil) {
        self.transparentFraction = transparentFraction
        self.luminance = luminance
        self.edge = edge
        self.bottomEdge = bottomEdge
    }

    /// See through enough to draw without a frame. Rounded corners alone stay framed.
    public var isCutOut: Bool { transparentFraction >= 0.2 }

    /// Whether a cut out preview needs a backing to stand out from a canvas of this luminance.
    public func needsBacking(onCanvasLuminance canvas: Double) -> Bool {
        guard isCutOut, let luminance else { return false }
        return abs(luminance - canvas) < 0.3
    }

    /// Measures an image on a 24 by 24 copy.
    public static func measure(_ image: CGImage) -> ImageTraits {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return ImageTraits(transparentFraction: 0, luminance: nil) }
        var clear = 0
        var total = 0.0
        var visible = 0
        var edge = ColourSum()
        var bottom = ColourSum()
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            if alpha < 0.5 { clear += 1; continue }
            // Premultiplied: divide the alpha back out before measuring.
            let r = min(1, Double(pixels[index]) / 255 / alpha)
            let g = min(1, Double(pixels[index + 1]) / 255 / alpha)
            let b = min(1, Double(pixels[index + 2]) / 255 / alpha)
            total += 0.2126 * r + 0.7152 * g + 0.0722 * b
            visible += 1
            // Memory row 0 is the top of the image.
            let pixel = index / 4
            let (x, y) = (pixel % side, pixel / side)
            if x == 0 || y == 0 || x == side - 1 || y == side - 1 { edge.add(r, g, b) }
            if y == side - 1 { bottom.add(r, g, b) }
        }
        return ImageTraits(
            transparentFraction: Double(clear) / Double(side * side),
            luminance: visible > 0 ? min(1, total / Double(visible)) : nil,
            edge: edge.average,
            bottomEdge: bottom.average
        )
    }
}

/// An sRGB colour, 0 to 1 per channel.
public struct RGBColour: Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

private struct ColourSum {
    var r = 0.0, g = 0.0, b = 0.0, count = 0
    mutating func add(_ red: Double, _ green: Double, _ blue: Double) { r += red; g += green; b += blue; count += 1 }
    var average: RGBColour? { count > 0 ? RGBColour(red: r / Double(count), green: g / Double(count), blue: b / Double(count)) : nil }
}

/// Card previews decoded small: ImageIO makes a downsampled copy straight from the file
/// (`CGImageSourceCreateThumbnailAtIndex`), never decoding the full size image into memory
/// for the grid. The original size is read from the file's header.
public enum Thumbnail {
    public struct Result: @unchecked Sendable {
        public let image: CGImage
        /// The original's pixel size.
        public let pixelSize: CGSize
        public let traits: ImageTraits
    }

    /// The original's pixel size, from the header only. Nil for anything ImageIO cannot read.
    public static func pixelSize(of url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    /// The long side to decode at so the copy is `targetWidth` pixels wide, never larger than
    /// the original or `maxLongSide`.
    public static func longSide(original: CGSize, targetWidth: Int, maxLongSide: Int = 3072) -> Int {
        let long = max(original.width, original.height)
        let scale = min(1, Double(targetWidth) / Double(original.width))
        return max(1, min(Int((long * scale).rounded(.up)), maxLongSide, Int(long)))
    }

    /// A copy `targetWidth` pixels wide (or less, see `longSide`), with its traits.
    public static func make(url: URL, targetWidth: Int, maxLongSide: Int = 3072) -> Result? {
        guard let original = pixelSize(of: url),
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: longSide(original: original, targetWidth: targetWidth, maxLongSide: maxLongSide),
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return Result(image: image, pixelSize: original, traits: ImageTraits.measure(image))
    }
}
