import CoreGraphics
import Foundation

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

    /// The size to draw at inside `available`, growing a small item towards `readableLongSide`.
    public static func size(natural: CGSize, available: CGSize, readableLongSide: CGFloat) -> CGSize {
        guard natural.width > 0, natural.height > 0, available.width > 0, available.height > 0 else { return .zero }
        let grow = min(maxUpscale, max(1, readableLongSide / max(natural.width, natural.height)))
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

    public init(transparentFraction: Double, luminance: Double?) {
        self.transparentFraction = transparentFraction
        self.luminance = luminance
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
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            if alpha < 0.5 { clear += 1; continue }
            // Premultiplied: divide the alpha back out before measuring.
            let r = Double(pixels[index]) / 255 / alpha
            let g = Double(pixels[index + 1]) / 255 / alpha
            let b = Double(pixels[index + 2]) / 255 / alpha
            total += 0.2126 * r + 0.7152 * g + 0.0722 * b
            visible += 1
        }
        return ImageTraits(
            transparentFraction: Double(clear) / Double(side * side),
            luminance: visible > 0 ? min(1, total / Double(visible)) : nil
        )
    }
}
