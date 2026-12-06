import Foundation
import ImageIO

/// A picture as an AI app receives it: the bytes (base64 in the message) and their type.
public struct MCPPicture: Equatable, Sendable {
    public var data: Data
    public var mimeType: String

    public init(data: Data, mimeType: String) {
        self.data = data
        self.mimeType = mimeType
    }
}

/// The pictures of a save, made ready for an AI app. Models see pictures at most 1568 pixels
/// on the longest side, so anything larger, heavier or in a type they do not take is drawn
/// again at that size: a PNG when some of its pixels are transparent, else a JPEG. HEIC, AVIF
/// and TIFF go the same way. What ImageIO cannot read (SVG for example) is left out, and so is
/// a picture with a side under 16 pixels.
public enum MCPPictures {
    public static let maxSide = 1568
    /// A thinner picture (a 1 pixel line, a spacer) shows a model nothing, so the next one goes.
    public static let minSide = 16
    /// A PNG, JPEG, GIF or WebP up to this size, and no larger than `maxSide`, goes as it is.
    public static let passThroughBytes = 1_000_000
    /// The largest picture sent at all, as the Node server had it: Claude takes 5 MB once
    /// base64 encoded. A transparent picture heavier than this as a PNG goes as a JPEG instead.
    public static let maxBytes = 3_500_000
    /// The pictures of one reply together. The MCP SDK reads a message of up to 10 MiB, and
    /// base64 makes pictures a third larger, so a reply stays well under it.
    public static let replyBytes = 4_000_000
    /// JPEG qualities, best first: a lower one is used only when a picture is still too heavy.
    static let jpegQualities = [0.85, 0.7, 0.5]

    static let passThroughTypes: [String: String] = [
        "public.png": "image/png",
        "public.jpeg": "image/jpeg",
        "com.compuserve.gif": "image/gif",
        "org.webmproject.webp": "image/webp",
    ]

    /// The paths to try, best first: the part alone, the original image, the whole capture, a
    /// prompt's results, a board's pictures (or the pictures in `board/` when save.json lists
    /// none). Each path once. A board with pictures goes without its cover: the app draws the
    /// cover from the first four pictures, so it would only repeat them and spoil the count.
    static func candidates(for item: SavedItem) -> [String] {
        let files = item.save.files
        let items = item.save.board?.items ?? []
        let board = items.isEmpty ? MCPLibrary.boardFiles(of: item) : items.map(\.file)
        let whole = item.kind == .board && !board.isEmpty ? [] : [files?.preview, files?.image, files?.screenshot].compactMap { $0 }
        var seen: Set<String> = []
        var paths: [String] = []
        for path in whole + (files?.results ?? []) + board {
            guard !path.isEmpty, let url = item.fileURL(path) else { continue }
            if seen.insert(url.standardizedFileURL.path).inserted { paths.append(path) }
        }
        return paths
    }

    /// How many pictures the save has: the candidates that are files in its folder, whether or
    /// not they are on this Mac yet, less those on this Mac that could never be sent.
    static func count(for item: SavedItem, probe: any CloudFileProbe) -> Int {
        candidates(for: item).filter { path in
            guard let url = MCPLibrary.file(path, of: item) else { return false }
            return probe.state(of: url) != .local || canSend(url)
        }.count
    }

    /// False when `url` is no picture ImageIO can read, or one too thin to show, as `prepare`
    /// finds. Reads only the file's header, unless it gives no size.
    static func canSend(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else { return false }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        guard width > 0, height > 0 else { return prepare(url) != nil }
        return !tooThin(width: width, height: height)
    }

    /// True when a picture of `width` by `height` has a side under `minSide` once scaled to at
    /// most `maxSide`: the one rule `prepare` and `count` both follow, so the count never
    /// differs from what is sent (ImageIO's own rounding can give a side one pixel less).
    static func tooThin(width: Int, height: Int) -> Bool {
        let long = Swift.max(width, height)
        let short = Double(Swift.min(width, height)) * Double(Swift.min(long, maxSide)) / Double(long)
        return short.rounded() < Double(minSide)
    }

    /// A board's cover (or its original picture or screenshot), for a board none of whose own
    /// pictures can go: the first that is on this Mac and fits in `bytes`.
    static func cover(for item: SavedItem, bytes: Int, probe: any CloudFileProbe) -> MCPPicture? {
        let files = item.save.files
        for path in [files?.preview, files?.image, files?.screenshot].compactMap({ $0 }) where !path.isEmpty {
            guard let url = MCPLibrary.file(path, of: item) else { continue }
            guard probe.state(of: url) == .local else {
                probe.requestDownload(url)
                continue
            }
            if let picture = prepare(url), picture.data.count <= bytes { return picture }
        }
        return nil
    }

    /// Up to `max` pictures of the save, ready to send, together at most `bytes`. A file that
    /// is not on this Mac yet is asked for and skipped, never waited for. The same picture under
    /// two names (an import keeps one file as preview and screenshot) goes once.
    static func pictures(for item: SavedItem, max: Int, bytes: Int, probe: any CloudFileProbe) -> [MCPPicture] {
        guard max > 0 else { return [] }
        var found: [MCPPicture] = []
        var left = bytes
        for path in candidates(for: item) {
            guard found.count < max else { break }
            guard let url = MCPLibrary.file(path, of: item) else { continue }
            guard probe.state(of: url) == .local else {
                probe.requestDownload(url)
                continue
            }
            guard let picture = prepare(url), picture.data.count <= left, !found.contains(picture) else { continue }
            found.append(picture)
            left -= picture.data.count
        }
        return found
    }

    /// The file as it is when an AI app can take it that way, else drawn again at most
    /// `maxSide` pixels. Nil when it is not a picture ImageIO can read, or too thin to show.
    public static func prepare(_ url: URL) -> MCPPicture? {
        prepare(url, limit: maxBytes)
    }

    /// The same, with the largest picture in bytes given, so tests can reach it with small files.
    static func prepare(_ url: URL, limit: Int) -> MCPPicture? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let type = CGImageSourceGetType(source) as String? else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let sized = width > 0 && height > 0
        if sized, tooThin(width: width, height: height) { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? Int.max
        if let mimeType = passThroughTypes[type], sized, Swift.max(width, height) <= maxSide,
           orientation == 1, size <= Swift.min(passThroughBytes, limit), let data = try? Data(contentsOf: url) {
            return MCPPicture(data: data, mimeType: mimeType)
        }
        return redrawn(source, hasAlpha: properties[kCGImagePropertyHasAlpha] as? Bool, sized: sized, limit: limit)
    }

    /// The first frame, upright, at most `maxSide` pixels. A PNG when the source has an alpha
    /// channel and some pixel really is transparent; a JPEG otherwise, and also when that PNG
    /// would pass `limit`, then flattened on white. Whether there is an alpha channel is read
    /// from the source: a HEIC or AVIF photo's thumbnail has one even when the photo has none.
    /// When the source gave no size (`sized` false), the drawn picture is judged for thinness.
    static func redrawn(_ source: CGImageSource, hasAlpha: Bool?, sized: Bool = false, limit: Int = maxBytes) -> MCPPicture? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              sized || !tooThin(width: image.width, height: image.height) else { return nil }
        let channel = hasAlpha ?? CGImageSourceCreateImageAtIndex(source, 0, nil).map(hasAlphaChannel) ?? false
        guard channel, let clear = withClearPixel(image) else { return jpeg(image, limit: limit) }
        // A 16 bit picture goes at 8 bits: a fraction of the weight, and a model sees no more.
        if let png = encoded(image.bitsPerComponent > 8 ? clear : image, type: "public.png", quality: nil), png.count <= limit {
            return MCPPicture(data: png, mimeType: "image/png")
        }
        return flattened(image).flatMap { jpeg($0, limit: limit) }
    }

    static func hasAlphaChannel(_ image: CGImage) -> Bool {
        [.first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly].contains(image.alphaInfo)
    }

    /// `image` drawn at 8 bits a channel when some pixel of it is not fully opaque; else nil. A
    /// photo saved with an alpha channel it does not use (as design tools export it) has none.
    /// Colours stay in the picture's own RGB space, else sRGB.
    static func withClearPixel(_ image: CGImage) -> CGImage? {
        guard hasAlphaChannel(image) else { return nil }
        let width = image.width
        let height = image.height
        let own = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        guard let space = own ?? CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) ?? CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return image }
        context.clear(rect)
        context.draw(image, in: rect)
        guard let pixels = context.data else { return image }
        let bytes = pixels.bindMemory(to: UInt8.self, capacity: width * height * 4)
        for index in stride(from: 3, to: width * height * 4, by: 4) where bytes[index] < 255 {
            return context.makeImage() ?? image
        }
        return nil
    }

    /// The picture drawn on white, with no alpha channel, for a JPEG.
    static func flattened(_ image: CGImage) -> CGImage? {
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage()
    }

    /// A JPEG at the best quality that keeps it within `limit`.
    static func jpeg(_ image: CGImage, limit: Int) -> MCPPicture? {
        for quality in jpegQualities {
            if let data = encoded(image, type: "public.jpeg", quality: quality), data.count <= limit {
                return MCPPicture(data: data, mimeType: "image/jpeg")
            }
        }
        return nil
    }

    static func encoded(_ image: CGImage, type: String, quality: Double?) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil) else { return nil }
        let properties: [CFString: Any] = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] } ?? [:]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination), data.length > 0 else { return nil }
        return data as Data
    }
}
