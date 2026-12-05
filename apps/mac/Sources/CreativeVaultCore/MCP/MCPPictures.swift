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
/// again at that size: a JPEG, or a PNG when it has transparency. HEIC, AVIF and TIFF go the
/// same way. What ImageIO cannot read (SVG for example) is left out.
public enum MCPPictures {
    public static let maxSide = 1568
    /// A PNG, JPEG, GIF or WebP up to this size, and no larger than `maxSide`, goes as it is.
    public static let passThroughBytes = 1_000_000
    /// The largest picture sent at all, as the Node server had it: Claude takes 5 MB once
    /// base64 encoded.
    public static let maxBytes = 3_500_000
    /// The pictures of one reply together. The MCP SDK reads a message of up to 10 MiB, and
    /// base64 makes pictures a third larger, so a reply stays well under it.
    public static let replyBytes = 4_000_000
    static let jpegQuality = 0.85

    static let passThroughTypes: [String: String] = [
        "public.png": "image/png",
        "public.jpeg": "image/jpeg",
        "com.compuserve.gif": "image/gif",
        "org.webmproject.webp": "image/webp",
    ]

    /// The paths to try, best first: the part alone, the original image, the whole capture, a
    /// prompt's results, a board's pictures (or the pictures in `board/` when save.json lists
    /// none). Each path once.
    static func candidates(for item: SavedItem) -> [String] {
        let files = item.save.files
        let items = item.save.board?.items ?? []
        let board = items.isEmpty ? MCPLibrary.boardFiles(of: item) : items.map(\.file)
        var seen: Set<String> = []
        var paths: [String] = []
        for path in [files?.preview, files?.image, files?.screenshot].compactMap({ $0 }) + (files?.results ?? []) + board {
            guard !path.isEmpty, let url = item.fileURL(path) else { continue }
            if seen.insert(url.standardizedFileURL.path).inserted { paths.append(path) }
        }
        return paths
    }

    /// Up to `max` pictures of the save, ready to send, together at most `bytes`. A file that
    /// is not on this Mac yet is asked for and skipped, never waited for.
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
            guard let picture = prepare(url), picture.data.count <= left else { continue }
            found.append(picture)
            left -= picture.data.count
        }
        return found
    }

    /// The file as it is when an AI app can take it that way, else drawn again at most
    /// `maxSide` pixels. Nil when it is not a picture ImageIO can read.
    public static func prepare(_ url: URL) -> MCPPicture? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let type = CGImageSourceGetType(source) as String? else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? Int.max
        if let mimeType = passThroughTypes[type], width > 0, height > 0, Swift.max(width, height) <= maxSide,
           orientation == 1, size <= passThroughBytes, let data = try? Data(contentsOf: url) {
            return MCPPicture(data: data, mimeType: mimeType)
        }
        return redrawn(source, hasAlpha: properties[kCGImagePropertyHasAlpha] as? Bool)
    }

    /// The first frame, upright, at most `maxSide` pixels: a PNG when it has transparency, else
    /// a JPEG.
    static func redrawn(_ source: CGImageSource, hasAlpha: Bool?) -> MCPPicture? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let alpha = hasAlpha ?? [.first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly].contains(image.alphaInfo)
        let (type, mimeType) = alpha ? ("public.png", "image/png") : ("public.jpeg", "image/jpeg")
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil) else { return nil }
        let properties: [CFString: Any] = alpha ? [:] : [kCGImageDestinationLossyCompressionQuality: jpegQuality]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination), data.length > 0, data.length <= maxBytes else { return nil }
        return MCPPicture(data: data as Data, mimeType: mimeType)
    }
}
