import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One picture to cut images from: the save's preview or its screenshot, with where the part
/// sits on it. `scale` is image pixels per CSS pixel, `origin` the part's top left corner in
/// CSS pixels on the picture.
public struct CropSource: @unchecked Sendable {
    public enum Kind: Sendable { case preview, screenshot }
    public var image: CGImage
    public var scale: Double
    public var origin: CGPoint
    public var kind: Kind

    public init(image: CGImage, scale: Double, origin: CGPoint, kind: Kind) {
        self.image = image
        self.scale = scale
        self.origin = origin
        self.kind = kind
    }
}

/// Where images in the layers come from: never the network, only the save's own preview and
/// screenshot, cut at each element's box. Every file is reached through `SavedItem`.
///
/// The offscreen render can differ from the page (fonts missing on this Mac, images that
/// cannot load). Heights within 15% are mapped in proportion. Outside that band the crops are
/// not trusted, and every image becomes a grey placeholder.
public final class CropSources: @unchecked Sendable {
    public let sources: [CropSource]
    /// Source y is the layout's y times `k`.
    public let k: Double
    public let cropsUntrusted: Bool
    /// The saved part's own size in CSS pixels, for `picture`: its box, or for a page its
    /// stitched screenshot. Nil when the save records neither. Never the render's size, which is
    /// what is wrong when the picture is needed.
    public let part: CGSize?
    /// Where the part starts on the pictures, in CSS pixels, when that is not each source's own
    /// origin: a page's picture starts at the top left of its screenshot, while its layers start
    /// at its body.
    public let pictureOrigin: CGPoint?

    public init(sources: [CropSource], k: Double = 1, cropsUntrusted: Bool = false, part: CGSize? = nil, pictureOrigin: CGPoint? = nil) {
        self.sources = sources
        self.k = k
        self.cropsUntrusted = cropsUntrusted
        self.part = part
        self.pictureOrigin = pictureOrigin
    }

    /// The sources of a save, decoded at the size the export needs.
    public convenience init(item: SavedItem, layout: DesignLayout) {
        let isPage = item.kind == .page
        let box = item.save.box
        let W = box?.width ?? layout.width
        let H = box?.height ?? layout.height
        let fit = FitCheck.k(boxHeight: H, layoutHeight: layout.height, page: isPage)
        var sources: [CropSource] = []
        var part = !isPage && W > 0 && H > 0 ? CGSize(width: W, height: H) : nil
        var pictureOrigin: CGPoint?

        // 1. The preview: the part alone, with an even pad for its shadow. Only `files.preview`:
        // an older save's `previewURL` falls back to its screenshot, which has no pad.
        if !isPage, let url = item.previewURL, url == item.fileURL(item.save.files?.preview), url != item.imageURL,
           let size = ImageFiles.pixelSize(url) {
            let pad = PreviewGeometry.pad(boxShadow: layout.root.s["box-shadow"])
            let cssWidth = W + 2 * pad.h, cssHeight = H + 2 * pad.v
            if PreviewGeometry.previewFits(pixelSize: size, cssWidth: cssWidth, cssHeight: cssHeight),
               let image = ImageFiles.decode(url, maxPixelSize: 2 * max(cssWidth, cssHeight)) {
                sources.append(CropSource(image: image, scale: Double(image.width) / cssWidth, origin: CGPoint(x: pad.h, y: pad.v), kind: .preview))
            }
        }

        // 2. The screenshot.
        if isPage {
            if let url = item.pageScreenshotURL ?? item.screenshotURL, let size = ImageFiles.pixelSize(url), W > 0 {
                let fullScale = size.width / W
                // One CSS pixel per image pixel: a stitched page is never held at device scale.
                let cssSize = max(W, size.height / fullScale)
                if let image = ImageFiles.decode(url, maxPixelSize: cssSize) {
                    sources.append(CropSource(image: image, scale: Double(image.width) / W, origin: layout.originPoint, kind: .screenshot))
                    // The whole page as saved: as long as its box and its screenshot both reach.
                    let shotHeight = size.height / fullScale
                    part = CGSize(width: W, height: min(DesignWalker.maxCutHeight, shotHeight, (box?.height).flatMap { $0 > 0 ? $0 : nil } ?? shotHeight))
                    pictureOrigin = .zero
                }
            }
        } else if let placement = item.placement, let url = item.pageScreenshotURL, let size = ImageFiles.pixelSize(url) {
            let cssWidth = placement.viewportWidth
            let cssHeight = size.height / (size.width / cssWidth)
            if let image = ImageFiles.decode(url, maxPixelSize: 2 * max(cssWidth, cssHeight)) {
                sources.append(CropSource(image: image, scale: Double(image.width) / cssWidth, origin: CGPoint(x: placement.x, y: placement.y), kind: .screenshot))
            }
        } else if item.placement == nil, let url = item.screenshotURL,
                  !(url == item.previewURL && sources.contains { $0.kind == .preview }),
                  let size = ImageFiles.pixelSize(url), W > 0, H > 0, size.height > 0,
                  abs((size.width / size.height) / (W / H) - 1) <= 0.02,
                  let image = ImageFiles.decode(url, maxPixelSize: 2 * max(W, H)) {
            sources.append(CropSource(image: image, scale: Double(image.width) / W, origin: .zero, kind: .screenshot))
        }
        self.init(sources: sources, k: fit ?? 1, cropsUntrusted: fit == nil, part: part, pictureOrigin: pictureOrigin)
    }

    /// The save's own picture of a whole part of `size` CSS pixels, read straight from the
    /// preview or the screenshot and never through the render, so it holds whatever the render
    /// could not show: images, video and embeds that load from the website. A part that runs
    /// past the edge of its picture (a section taller than the window it was saved from) gives
    /// the part that is there, at its place. Nil when no source holds at least half of it.
    public func picture(size: CGSize) -> (image: CGImage, rect: CGRect)? {
        guard size.width > 0, size.height > 0 else { return nil }
        var best: (image: CGImage, rect: CGRect, share: CGFloat)?
        for source in sources {
            let origin = pictureOrigin ?? source.origin
            let target = CGRect(x: origin.x * source.scale, y: origin.y * source.scale,
                                width: size.width * source.scale, height: size.height * source.scale)
            let bounds = CGRect(x: 0, y: 0, width: source.image.width, height: source.image.height)
            let pixels = target.intersection(bounds).integral.intersection(bounds)
            guard !pixels.isNull, pixels.width >= 1, pixels.height >= 1, let image = source.image.cropping(to: pixels) else { continue }
            // Rounding to whole pixels loses at most a pixel or two on a side: that is the whole part.
            if target.width - pixels.width <= 2, target.height - pixels.height <= 2 {
                return (image, CGRect(origin: .zero, size: size))
            }
            let rect = CGRect(x: pixels.minX / source.scale - origin.x, y: pixels.minY / source.scale - origin.y,
                              width: pixels.width / source.scale, height: pixels.height / source.scale)
                .intersection(CGRect(origin: .zero, size: size))
            guard !rect.isNull, rect.width > 0, rect.height > 0 else { continue }
            let share = (rect.width * rect.height) / (size.width * size.height)
            if share >= 0.5, share > (best?.share ?? 0) { best = (image, rect, share) }
        }
        return best.map { ($0.image, $0.rect) }
    }

    /// Where a rectangle of the layout lands on a source, in image pixels.
    func mapped(_ rect: CGRect, on source: CropSource) -> CGRect {
        CGRect(x: (source.origin.x + rect.minX) * source.scale,
               y: (source.origin.y + rect.minY * k) * source.scale,
               width: rect.width * source.scale,
               height: rect.height * k * source.scale)
    }

    /// The picture under a rectangle of the layout, from the first source that holds all of
    /// it, else nil.
    public func crop(_ rect: CGRect, from kinds: Set<CropSource.Kind> = [.preview, .screenshot]) -> CGImage? {
        guard rect.width > 0, rect.height > 0 else { return nil }
        for source in sources where kinds.contains(source.kind) {
            let target = mapped(rect, on: source)
            let bounds = CGRect(x: 0, y: 0, width: source.image.width, height: source.image.height)
            guard bounds.insetBy(dx: -1, dy: -1).contains(target) else { continue }
            let pixels = target.integral.intersection(bounds)
            guard pixels.width >= 1, pixels.height >= 1, let image = source.image.cropping(to: pixels) else { continue }
            return image
        }
        return nil
    }

    /// The average colour under a rectangle of the layout.
    public func averageColour(_ rect: CGRect, from kinds: Set<CropSource.Kind> = [.preview, .screenshot]) -> RGBA? {
        crop(rect, from: kinds).flatMap(ImageFiles.averageColour)
    }

    /// The colour behind the part: the save's own `body` colour, else the screenshot just
    /// outside the part's top left corner, else white.
    public func pageBackground(_ layout: DesignLayout) -> RGBA {
        if let backdrop = layout.backdrop.flatMap(CSSColour.parse), backdrop.a > 0 { return backdrop }
        if let colour = averageColour(CGRect(x: -8, y: -8, width: 8, height: 8), from: [.screenshot]) { return colour }
        return .white
    }

    /// The page colour without any source.
    public static func pageBackground(_ layout: DesignLayout) -> RGBA {
        layout.backdrop.flatMap(CSSColour.parse).flatMap { $0.a > 0 ? $0 : nil } ?? .white
    }
}

/// The fit check between the render and the save's own pictures.
public enum FitCheck {
    public static let band = 0.85...1.15

    /// The vertical factor `k` from the render to the pictures, or nil when the heights differ
    /// too much to trust any crop. Pages always fit.
    public static func k(boxHeight: Double, layoutHeight: Double, page: Bool) -> Double? {
        if page { return 1 }
        guard layoutHeight > 0, boxHeight > 0 else { return nil }
        let ratio = boxHeight / layoutHeight
        return band.contains(ratio) ? ratio : nil
    }
}

extension PreviewGeometry {
    /// True when a preview of `pixelSize` is the part plus its pad, uncut: its height matches
    /// within 2 px or 1%.
    public static func previewFits(pixelSize: CGSize, cssWidth: Double, cssHeight: Double) -> Bool {
        guard cssWidth > 0, cssHeight > 0, pixelSize.width > 0 else { return false }
        let scale = pixelSize.width / cssWidth
        return abs(pixelSize.height - scale * cssHeight) <= max(2, 0.01 * pixelSize.height)
    }
}

/// Reading and writing the pictures behind the layers.
public enum ImageFiles {
    /// The pixel size from the file's header, without decoding it.
    public static func pixelSize(_ url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return pixelSize(source)
    }

    static func pixelSize(_ source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    /// The picture decoded at a size that still covers `maxPixelSize` on its longest side, and
    /// never larger than the file itself. The decoder skips pixels as it reads
    /// (`subsampleFactor`), so a stitched page of up to 16000 px is never held at full size
    /// first, as a thumbnail would be.
    public static func decode(_ url: URL, maxPixelSize: Double) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let size = pixelSize(source) else { return nil }
        let factor = subsampleFactor(pixelSize: size, maxPixelSize: maxPixelSize)
        var options: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
        if factor > 1 { options[kCGImageSourceSubsampleFactor] = factor }
        return CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
    }

    /// How many pixels the decoder may skip per pixel it keeps: the largest of 2, 4 and 8 that
    /// still leaves at least `maxPixelSize` on the longest side, else 1.
    public static func subsampleFactor(pixelSize: CGSize, maxPixelSize: Double) -> Int {
        let longest = max(pixelSize.width, pixelSize.height)
        guard maxPixelSize > 0, longest > maxPixelSize else { return 1 }
        var factor = 1
        while factor < 8 && longest / Double(factor * 2) >= maxPixelSize { factor *= 2 }
        return factor
    }

    /// The mean colour of a picture.
    public static func averageColour(_ image: CGImage) -> RGBA? {
        let side = 4
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var r = 0.0, g = 0.0, b = 0.0, a = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            r += Double(pixels[i]); g += Double(pixels[i + 1]); b += Double(pixels[i + 2]); a += Double(pixels[i + 3])
        }
        guard a > 0 else { return RGBA(r: 0, g: 0, b: 0, a: 0) }
        // Premultiplied: divide by the alpha sum to get the colour.
        return RGBA(r: r / a, g: g / a, b: b / a, a: a / Double(side * side) / 255)
    }

    /// The picture as JPEG, drawn over `background` first so transparent pixels (a rounded
    /// preview's corners) never turn black, and scaled down so its longest side is at most
    /// `maxPixelSide`.
    public static func jpeg(_ image: CGImage, quality: Double, background: RGBA, maxPixelSide: Double) -> Data? {
        let longest = Double(max(image.width, image.height))
        let factor = longest > maxPixelSide && maxPixelSide > 0 ? maxPixelSide / longest : 1
        let width = max(1, Int((Double(image.width) * factor).rounded()))
        let height = max(1, Int((Double(image.height) * factor).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(red: background.r, green: background.g, blue: background.b, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let flat = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, flat, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
