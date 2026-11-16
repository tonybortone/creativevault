import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// One picture of several, for Copy for AI: a prompt's results or a board's pictures on a
/// numbered grid, since a chat reads only the first item on the clipboard. Drawn with ImageIO
/// and Core Graphics, off the main thread; each picture is decoded at its cell size, never
/// whole.
public enum ContactSheet {
    /// At most this many cells. Copy for AI says how many more were not attached.
    public static let maxCells = 12
    /// The long side Copy for AI asks for.
    public static let defaultMaxSide = 2048

    /// A PNG of up to 12 pictures in a grid, numbered from 1 when `numbered`. A picture that
    /// cannot be read keeps its empty cell, so the numbers still match the captions.
    public static func render(images: [URL], numbered: Bool, maxSide: Int = defaultMaxSide) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            draw(images: images, numbered: numbered, maxSide: maxSide)
        }.value
    }

    /// Columns and rows for a number of cells: as square as it gets, wider than tall.
    static func grid(for count: Int) -> (columns: Int, rows: Int) {
        guard count > 0 else { return (0, 0) }
        let columns = Int(Double(count).squareRoot().rounded(.up))
        return (columns, Int((Double(count) / Double(columns)).rounded(.up)))
    }

    static func draw(images: [URL], numbered: Bool, maxSide: Int) -> Data? {
        let urls = Array(images.prefix(maxCells))
        guard !urls.isEmpty, maxSide >= 64 else { return nil }
        let (columns, rows) = grid(for: urls.count)
        let gap = max(8, maxSide / 128)
        let longest = max(columns, rows)
        let cell = (maxSide - gap * (longest + 1)) / longest
        guard cell > 0 else { return nil }
        let width = columns * cell + (columns + 1) * gap
        let height = rows * cell + (rows + 1) * gap
        guard let context = Canvas.make(width: width, height: height) else { return nil }
        context.setFillColor(Canvas.white)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        for (index, url) in urls.enumerated() {
            let column = index % columns
            let row = index / columns
            // Core Graphics counts rows from the bottom.
            let frame = CGRect(
                x: gap + column * (cell + gap),
                y: height - (gap + row * (cell + gap)) - cell,
                width: cell, height: cell
            )
            context.setFillColor(Canvas.surface)
            context.fill(frame)
            if let image = ImageFeatures.image(at: url, maxPixel: cell) {
                context.draw(image, in: Canvas.fit(CGSize(width: image.width, height: image.height), in: frame))
            }
            if numbered { drawNumber(index + 1, in: frame, context: context, cell: cell) }
        }
        guard let image = context.makeImage() else { return nil }
        return Canvas.encode(image, type: "public.png", quality: nil)
    }

    /// The number in a black circle at the cell's top left corner, in the system font.
    private static func drawNumber(_ number: Int, in frame: CGRect, context: CGContext, cell: Int) {
        let size = max(14, CGFloat(cell) * 0.07)
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let attributes: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: Canvas.white]
        guard let string = CFAttributedStringCreate(nil, "\(number)" as CFString, attributes as CFDictionary) else { return }
        let line = CTLineCreateWithAttributedString(string)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let diameter = max(size * 1.9, bounds.width + size)
        let inset = size * 0.6
        let badge = CGRect(x: frame.minX + inset, y: frame.maxY - inset - diameter, width: diameter, height: diameter)
        context.setFillColor(Canvas.black)
        context.fillEllipse(in: badge)
        context.textPosition = CGPoint(
            x: badge.midX - bounds.width / 2 - bounds.minX,
            y: badge.midY - bounds.height / 2 - bounds.minY
        )
        CTLineDraw(line, context)
    }
}

/// The cover of a board, `preview.jpg`: its first four pictures in the card's collage, so an
/// older app, the colour index and Find Similar see the board as one picture.
public enum BoardCover {
    /// 16:10, the card's shape, 1600 px on the long side.
    public static let size = CGSize(width: 1600, height: 1000)
    public static let quality = 0.85

    /// One picture fills; two sit side by side; three are one large on the left and two
    /// stacked on the right; four or more are a 2 × 2 grid of the first four.
    public static func frames(count: Int, in canvas: CGSize, gap: CGFloat) -> [CGRect] {
        let w = canvas.width
        let h = canvas.height
        let half = (w - gap) / 2
        let halfHeight = (h - gap) / 2
        // Top left origin; flipped when drawn.
        switch count {
        case ..<1: return []
        case 1: return [CGRect(x: 0, y: 0, width: w, height: h)]
        case 2: return [CGRect(x: 0, y: 0, width: half, height: h), CGRect(x: half + gap, y: 0, width: half, height: h)]
        case 3:
            return [
                CGRect(x: 0, y: 0, width: half, height: h),
                CGRect(x: half + gap, y: 0, width: half, height: halfHeight),
                CGRect(x: half + gap, y: halfHeight + gap, width: half, height: halfHeight),
            ]
        default:
            return [
                CGRect(x: 0, y: 0, width: half, height: halfHeight),
                CGRect(x: half + gap, y: 0, width: half, height: halfHeight),
                CGRect(x: 0, y: halfHeight + gap, width: half, height: halfHeight),
                CGRect(x: half + gap, y: halfHeight + gap, width: half, height: halfHeight),
            ]
        }
    }

    /// A JPEG of the board's first four pictures, or nil when none can be read.
    public static func render(images: [URL]) -> Data? {
        let readable = images.prefix(8).filter { ImageFeatures.pixelSize(of: $0) != nil }
        let urls = Array(readable.prefix(4))
        guard !urls.isEmpty else { return nil }
        let width = Int(size.width)
        let height = Int(size.height)
        guard let context = Canvas.make(width: width, height: height) else { return nil }
        context.setFillColor(Canvas.surface)
        context.fill(CGRect(origin: .zero, size: size))
        for (url, frame) in zip(urls, frames(count: urls.count, in: size, gap: 12)) {
            let flipped = CGRect(x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height)
            guard let pixels = ImageFeatures.pixelSize(of: url), pixels.width > 0, pixels.height > 0 else { continue }
            // Decode just large enough to cover the frame.
            let scale = max(flipped.width / pixels.width, flipped.height / pixels.height)
            let needed = Int((max(pixels.width, pixels.height) * min(scale, 1)).rounded(.up))
            guard let image = ImageFeatures.image(at: url, maxPixel: max(needed, 1)) else { continue }
            context.saveGState()
            context.clip(to: flipped)
            context.draw(image, in: Canvas.fill(CGSize(width: image.width, height: image.height), in: flipped))
            context.restoreGState()
        }
        guard let image = context.makeImage() else { return nil }
        return Canvas.encode(image, type: "public.jpeg", quality: quality)
    }
}

/// Drawing helpers shared by the contact sheet and the board cover.
enum Canvas {
    static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    static let black = CGColor(srgbRed: 0.04, green: 0.04, blue: 0.04, alpha: 1)
    /// The card surface of the light theme (`Theme.surfaceCard`).
    static let surface = CGColor(srgbRed: 0.9608, green: 0.9608, blue: 0.9608, alpha: 1)

    static func make(width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.interpolationQuality = .high
        return context
    }

    /// The largest rect of this aspect inside the frame, centred.
    static func fit(_ size: CGSize, in frame: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return frame }
        let scale = min(frame.width / size.width, frame.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: frame.midX - fitted.width / 2, y: frame.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }

    /// The smallest rect of this aspect that covers the frame, centred.
    static func fill(_ size: CGSize, in frame: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return frame }
        let scale = max(frame.width / size.width, frame.height / size.height)
        let filled = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: frame.midX - filled.width / 2, y: frame.midY - filled.height / 2, width: filled.width, height: filled.height)
    }

    static func encode(_ image: CGImage, type: String, quality: Double?) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type as CFString, 1, nil) else { return nil }
        var properties: [CFString: Any] = [:]
        if let quality { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
