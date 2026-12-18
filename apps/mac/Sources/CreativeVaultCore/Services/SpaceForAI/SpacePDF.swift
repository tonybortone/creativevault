import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Draws a `SpaceForAI` as a PDF: the overview, the saves with their pictures, then the texts and
/// the code in columns. The words are real text, so an AI reads them and a person can search and
/// copy them; every picture is a JPEG of at most twice the size it is shown at. One page at a
/// time, off the main thread.
public enum SpacePDF {
    /// About the size in pixels at which Claude looks at a page, so a point here is close to a
    /// pixel there and 12 point text is easy to read.
    static let page = CGRect(x: 0, y: 0, width: 1200, height: 900)
    static let margin: CGFloat = 40
    static let gap: CGFloat = 24
    static var content: CGRect { page.insetBy(dx: margin, dy: margin) }

    // MARK: Pages of saves

    /// How many saves share a page, and how much room each has for its details.
    struct Layout: Hashable, Sendable {
        var columns: Int
        var rows: Int
        var factSize: CGFloat
        /// Lines of details in each of `factColumns`.
        var factLines: Int
        var factColumns = 1

        var perPage: Int { columns * rows }
        var titleSize: CGFloat { factSize + 4 }
        var lineHeight: CGFloat { (factSize * 1.35).rounded(.up) }

        static let all = [
            Layout(columns: 1, rows: 1, factSize: 13, factLines: 6, factColumns: 2),
            Layout(columns: 2, rows: 1, factSize: 12, factLines: 10),
            Layout(columns: 2, rows: 2, factSize: 11, factLines: 5),
            Layout(columns: 3, rows: 2, factSize: 10, factLines: 5),
            Layout(columns: 3, rows: 3, factSize: 9, factLines: 3),
            Layout(columns: 4, rows: 3, factSize: 9, factLines: 3),
        ]
        static let densest = all[all.count - 1]
        /// Up to this many saves each get a page to themselves.
        static let alone = 50

        /// The roomiest layout that keeps `cells` within `pages`.
        static func fitting(cells: Int, pages: Int) -> Layout {
            if cells <= min(alone, pages) { return all[0] }
            return all.dropFirst().first { cells <= pages * $0.perPage } ?? densest
        }

        func pages(for cells: Int) -> Int { (cells + perPage - 1) / perPage }

        /// Where each save of a page goes, from the top left.
        func frame(_ index: Int) -> CGRect {
            let width = (content.width - CGFloat(columns - 1) * gap) / CGFloat(columns)
            let height = (content.height - CGFloat(rows - 1) * gap) / CGFloat(rows)
            let column = index % columns
            let row = index / columns
            return CGRect(
                x: content.minX + CGFloat(column) * (width + gap),
                y: content.maxY - CGFloat(row + 1) * height - CGFloat(row) * gap,
                width: width, height: height
            )
        }

        var factWidth: CGFloat { (frame(0).width - CGFloat(factColumns - 1) * gap) / CGFloat(factColumns) }
        func wrapped(_ facts: [String]) -> [String] { facts.flatMap { wrap($0, font: .plain(factSize), width: factWidth) } }
        /// The lines of details there is room for.
        func shortened(_ lines: [String]) -> [String] {
            SpacePDF.shortened(lines, to: factLines * factColumns, font: .plain(factSize), width: factWidth)
        }
    }

    // MARK: Columns of text

    static let textSize: CGFloat = 9
    static let textLine: CGFloat = 11
    static let textColumns = 3
    static var columnWidth: CGFloat { (content.width - CGFloat(textColumns - 1) * gap) / CGFloat(textColumns) }
    static var linesPerColumn: Int { Int(content.height / textLine) }
    static var linesPerPage: Int { linesPerColumn * textColumns }
    /// Kept for the overview at the top of the first page: the name, then up to `overviewLines`.
    static let overviewHeight: CGFloat = 380
    static let overviewTop: CGFloat = 50
    static let overviewSize: CGFloat = 14
    static let overviewLine: CGFloat = 20
    static var overviewLines: Int { Int((overviewHeight - overviewTop) / overviewLine) }
    static var contentsLinesPerColumn: Int { Int((content.height - overviewHeight) / textLine) }

    /// Pages the overview and a list of this many saves take.
    static func pages(contents: Int) -> Int {
        let rest = max(0, contents - contentsLinesPerColumn * textColumns)
        return 1 + (rest + linesPerPage - 1) / linesPerPage
    }

    static func columnLines(_ text: String) -> [String] { wrap(text, font: .mono(textSize), width: columnWidth) }

    /// The first lines of `lines`, the last one ending in "…" when there are more. It stays within
    /// `width`: "…" can be wider than the letter it stands for, and a line that breaks again when
    /// it is drawn would lose it.
    static func shortened(_ lines: [String], to count: Int, font: CTFont, width: CGFloat) -> [String] {
        guard lines.count > count, count > 0 else { return Array(lines.prefix(count)) }
        return lines.prefix(count - 1) + [oneLine(lines[count - 1].dropLast(1) + "\u{2026}", font: font, width: width)]
    }

    /// One line of a column, cut with "…" before `ending` when the text is longer.
    static func oneLine(_ text: String, keeping ending: String = "", style: SpaceForAI.Line.Style = .text) -> String {
        oneLine(text, keeping: ending, font: font(style), width: columnWidth)
    }

    /// `text`, or as many of its letters as fit before "…" and `ending`, which `text` ends in.
    static func oneLine(_ text: String, keeping ending: String = "", font: CTFont, width room: CGFloat) -> String {
        guard width(text, font: font) > room else { return text }
        let tail = "\u{2026}" + ending
        let left = room - width(tail, font: font)
        // An ending as wide as the line itself gives way to the text.
        guard left > room / 4 else { return ending.isEmpty ? "\u{2026}" : oneLine(text, font: font, width: room) }
        let string = NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font])
        let count = CTTypesetterSuggestClusterBreak(CTTypesetterCreateWithAttributedString(string), 0, Double(left))
        var kept = (text as NSString).substring(to: min(count, (text as NSString).length))
        while kept.last == " " { kept.removeLast() }
        return kept + tail
    }

    /// Letters given to Core Text at once: its time grows with the square of a line's length, and
    /// minified code is one line.
    private static let stretch = 2_000

    /// `text` broken into lines no wider than `width`, between words where it can.
    static func wrap(_ text: String, font: CTFont, width: CGFloat) -> [String] {
        var lines: [String] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            guard !paragraph.isEmpty else { lines.append(""); continue }
            let characters = String(paragraph) as NSString
            var start = 0
            while start < characters.length {
                let part = characters.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: min(stretch, characters.length - start)))
                let isLast = NSMaxRange(part) == characters.length
                let string = NSAttributedString(string: characters.substring(with: part), attributes: [.init(kCTFontAttributeName as String): font])
                let typesetter = CTTypesetterCreateWithAttributedString(string)
                var inside = 0
                while inside < part.length {
                    let count = min(max(1, CTTypesetterSuggestLineBreak(typesetter, inside, Double(width))), part.length - inside)
                    // A line that reaches the end of the stretch may go on: the next one starts with it.
                    if !isLast, inside > 0, inside + count == part.length { break }
                    var line = characters.substring(with: NSRange(location: start + inside, length: count))
                    while line.last == " " { line.removeLast() }
                    lines.append(line)
                    inside += count
                }
                start += inside
            }
        }
        return lines
    }

    static func width(_ text: String, font: CTFont) -> CGFloat {
        let string = NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font])
        return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(string), nil, nil, nil))
    }

    /// One kind of line end, spaces for tabs, and no control characters, which a PDF shows as boxes.
    static func clean(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            switch scalar {
            case "\n", "\r", "\u{2028}", "\u{2029}", "\u{0B}", "\u{0C}", "\u{85}": scalars.append("\n")
            case "\t": scalars.append(contentsOf: "  ".unicodeScalars)
            case _ where scalar.properties.generalCategory == .control || scalar == "\u{FEFF}": break
            default: scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    // MARK: Drawing

    /// The PDF, or nil when it cannot be made.
    public static func data(for space: SpaceForAI) async -> Data? {
        let output = NSMutableData()
        var box = page
        let information = [kCGPDFContextTitle: space.name, kCGPDFContextCreator: "CreativeVault"] as CFDictionary
        guard let consumer = CGDataConsumer(data: output), let context = CGContext(consumer: consumer, mediaBox: &box, information) else { return nil }

        drawOverview(space, context: context)
        let perPage = space.layout.perPage
        for start in stride(from: 0, to: space.cells.count, by: perPage) {
            // Another library was opened: no one waits for this any more.
            if Task.isCancelled { return nil }
            let cells = space.cells[start..<min(start + perPage, space.cells.count)]
            var pictures: [[Tile]] = []
            for (index, cell) in cells.enumerated() {
                pictures.append(await tiles(of: cell, in: pictureFrame(space.layout.frame(index), layout: space.layout).size))
            }
            autoreleasepool {
                context.beginPDFPage(nil)
                for (index, cell) in cells.enumerated() {
                    draw(cell, tiles: pictures[index], in: space.layout.frame(index), layout: space.layout, context: context)
                }
                context.endPDFPage()
            }
        }
        for start in stride(from: 0, to: space.flow.count, by: linesPerPage) {
            context.beginPDFPage(nil)
            drawColumns(space.flow[start..<min(start + linesPerPage, space.flow.count)], from: content.maxY, perColumn: linesPerColumn, context: context)
            context.endPDFPage()
        }
        context.closePDF()
        return output.length > 0 ? output as Data : nil
    }

    private static func drawOverview(_ space: SpaceForAI, context: CGContext) {
        let onFirst = contentsLinesPerColumn * textColumns
        context.beginPDFPage(nil)
        var y = content.maxY
        let title = oneLine(clean(space.name), font: .bold(34), width: content.width)
        y -= 34
        draw(title, font: .bold(34), colour: ink, at: CGPoint(x: content.minX, y: y), context: context)
        y = content.maxY - overviewTop
        let lines = space.overview.flatMap { wrap($0, font: .plain(overviewSize), width: content.width) }
        for line in shortened(lines, to: overviewLines, font: .plain(overviewSize), width: content.width) {
            y -= overviewLine
            draw(line, font: .plain(overviewSize), colour: ink, at: CGPoint(x: content.minX, y: y), context: context)
        }
        drawColumns(space.contents.prefix(onFirst), from: y - 24, perColumn: contentsLinesPerColumn, context: context)
        context.endPDFPage()
        for start in stride(from: onFirst, to: space.contents.count, by: linesPerPage) {
            context.beginPDFPage(nil)
            drawColumns(space.contents[start..<min(start + linesPerPage, space.contents.count)], from: content.maxY, perColumn: linesPerColumn, context: context)
            context.endPDFPage()
        }
    }

    private static func drawColumns(_ lines: ArraySlice<SpaceForAI.Line>, from top: CGFloat, perColumn: Int, context: CGContext) {
        for (index, line) in lines.enumerated() where !line.text.isEmpty {
            let x = content.minX + CGFloat(index / perColumn) * (columnWidth + gap)
            let y = top - CGFloat(index % perColumn + 1) * textLine + 2
            draw(line.text, font: font(line.style), colour: line.style == .label ? faint : ink, at: CGPoint(x: x, y: y), context: context)
        }
    }

    // MARK: A save

    /// Where its pictures go: between the heading and the details.
    static func pictureFrame(_ frame: CGRect, layout: Layout) -> CGRect {
        let heading = layout.titleSize + 12
        let facts = CGFloat(layout.factLines) * layout.lineHeight + 12
        return CGRect(x: frame.minX, y: frame.minY + facts, width: frame.width, height: frame.height - heading - facts)
    }

    private static func draw(_ cell: SpaceForAI.Cell, tiles: [Tile], in frame: CGRect, layout: Layout, context: CGContext) {
        let bold = CTFont.bold(layout.titleSize)
        let heading = oneLine(cell.heading, keeping: cell.ending, font: bold, width: frame.width)
        draw(heading, font: bold, colour: ink, at: CGPoint(x: frame.minX, y: frame.maxY - layout.titleSize), context: context)

        let area = pictureFrame(frame, layout: layout)
        if tiles.isEmpty {
            draw("Its picture could not be read.", font: .plain(layout.factSize), colour: faint, at: CGPoint(x: area.minX, y: area.maxY - layout.lineHeight), context: context)
        }
        let grid = Grid.best(for: tiles.map(\.size), labelled: tiles.contains { $0.label != nil }, in: area.size)
        for (index, tile) in tiles.enumerated() {
            let place = grid.frame(index, in: area)
            let picture = place.picture(tile.size)
            if let image = tile.image {
                context.draw(image, in: picture)
            } else {
                let said = oneLine("Could not be read.", font: .plain(layout.factSize), width: picture.width - 8)
                draw(said, font: .plain(layout.factSize), colour: faint, at: CGPoint(x: picture.minX + 4, y: picture.midY), context: context)
            }
            context.setStrokeColor(hairline)
            context.setLineWidth(1)
            context.stroke(picture.insetBy(dx: -0.5, dy: -0.5))
            if let label = tile.label {
                draw(sign(label, width: place.frame.width), font: .bold(signSize), colour: ink, at: CGPoint(x: picture.minX, y: picture.maxY + 5), context: context)
            }
        }

        for (index, line) in layout.wrapped(cell.facts).prefix(layout.factLines * layout.factColumns).enumerated() {
            let x = frame.minX + CGFloat(index / layout.factLines) * (layout.factWidth + gap)
            let y = area.minY - 12 - CGFloat(index % layout.factLines + 1) * layout.lineHeight + 4
            draw(line, font: .plain(layout.factSize), colour: ink, at: CGPoint(x: x, y: y), context: context)
        }
    }

    // MARK: Signs

    static let signSize: CGFloat = 11

    /// What is written over a picture. In a narrow place "Part 1 of 3, top to bottom" is
    /// "Part 1 of 3".
    static func sign(_ label: String, width room: CGFloat) -> String {
        let short = width(label, font: .bold(signSize)) > room ? String(label.prefix { $0 != "," }) : label
        return oneLine(short, font: .bold(signSize), width: room)
    }

    static func partLabel(_ part: Int, of parts: Int) -> String { "Part \(part) of \(parts), top to bottom" }

    /// The signs over the pictures of a place, before any is read: a number on each picture of a
    /// board, a time on each frame, and the parts of a tall picture, `natural` being its size.
    static func signs(over cell: SpaceForAI.Cell, natural: CGSize?, layout: Layout) -> [String] {
        guard cell.pictures.count == 1, let only = cell.pictures.first else { return cell.pictures.compactMap(\.label) }
        if case .video = only.source { return Array(repeating: seconds(0), count: frames) }
        let area = pictureFrame(layout.frame(0), layout: layout).size
        let parts = natural.map { Self.parts(of: $0, in: area) } ?? 1
        guard parts > 1 else { return [] }
        let room = Grid(columns: parts, rows: 1, labelled: true).size(in: area).width
        return (1...parts).map { sign(partLabel($0, of: parts), width: room) }
    }

    // MARK: Pictures

    /// A picture ready to draw, with what it says above it. Without an image, the place of one that
    /// could not be read.
    struct Tile {
        var image: CGImage?
        var label: String?
        var size: CGSize { image.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 320, height: 240) }
    }

    /// The pixels worth keeping for a picture shown in this room.
    static func pixels(in size: CGSize, atMost most: Int) -> Int {
        min(most, max(64, Int((2 * max(size.width, size.height)).rounded(.up))))
    }

    /// Frames of a recording on one page.
    static let frames = 6
    /// A picture this many times taller than wide is cut in parts, side by side, so a long page
    /// is not a thin strip no one can read.
    static let tallest: CGFloat = 2.2

    static func tiles(of cell: SpaceForAI.Cell, in size: CGSize) async -> [Tile] {
        guard cell.pictures.count == 1, let only = cell.pictures.first else { return several(cell.pictures, in: size) }
        switch only.source {
        case .file(let urls): return whole(urls, in: size)
        case .video(let video, let otherwise):
            let shown = await MotionPoster.frames(of: video, count: frames, maxPixel: pixels(in: size, atMost: 900))
            let sizes = shown.map { CGSize(width: $0.image.width, height: $0.image.height) }
            let grid = Grid.best(for: sizes, labelled: shown.count > 1, in: size)
            let ready = shown.enumerated().compactMap { index, frame in
                embedded(frame.image, maxPixel: pixels(in: grid.shown(index, sizes[index], in: size), atMost: 900))
                    .map { Tile(image: $0, label: shown.count > 1 ? seconds(frame.seconds) : nil) }
            }
            return ready.isEmpty ? whole(otherwise, in: size) : ready
        }
    }

    /// The pictures of a board or a prompt, each kept at the size of its own place in the grid.
    /// Empty when not one could be read: the place says it once.
    private static func several(_ pictures: [SpaceForAI.Picture], in size: CGSize) -> [Tile] {
        let files = pictures.map { picture -> [URL] in
            switch picture.source {
            case .file(let urls): urls
            case .video(_, let otherwise): otherwise
            }
        }
        let sizes = files.map { natural($0) ?? Tile().size }
        let grid = Grid.best(for: sizes, labelled: pictures.contains { $0.label != nil }, in: size)
        let tiles = pictures.indices.map { index in
            Tile(image: read(files[index], maxPixel: pixels(in: grid.shown(index, sizes[index], in: size), atMost: 1000)), label: pictures[index].label)
        }
        return tiles.contains { $0.image != nil } ? tiles : []
    }

    /// "0.4 s", "12 s".
    static func seconds(_ value: Double) -> String {
        value >= 10 ? "\(Int(value.rounded())) s" : String(format: "%.1f s", value)
    }

    /// The size of a picture in its file, or of the first stand in that has one.
    static func natural(_ urls: [URL]) -> CGSize? { urls.lazy.compactMap(ImageFeatures.pixelSize).first }

    /// One picture on its own, in parts when it is tall.
    static func whole(_ urls: [URL], in area: CGSize) -> [Tile] {
        let parts = natural(urls).map { Self.parts(of: $0, in: area) } ?? 1
        guard parts > 1 else { return read(urls, maxPixel: pixels(in: area, atMost: 1600)).map { [Tile(image: $0)] } ?? [] }
        guard let image = read(urls, maxPixel: min(8000, pixels(in: CGSize(width: 0, height: area.height), atMost: 1000) * parts)) else { return [] }
        let height = (image.height + parts - 1) / parts
        return (0..<parts).compactMap { part in
            let top = part * height
            guard top < image.height, let piece = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: min(height, image.height - top))) else { return nil }
            return embedded(piece).map { Tile(image: $0, label: partLabel(part + 1, of: parts)) }
        }
    }

    /// The fewest parts side by side that show a tall picture at half its pixels or more, which is
    /// its real size for a capture at two pixels a point; else as many as show it largest. One
    /// for a picture that is not tall.
    static func parts(of natural: CGSize, in area: CGSize) -> Int {
        guard natural.height > natural.width * tallest else { return 1 }
        func scale(_ parts: Int) -> CGFloat {
            let width = (area.width - CGFloat(parts - 1) * Grid.gap) / CGFloat(parts)
            let height = area.height - (parts > 1 ? Grid.label : 0)
            return min(width / natural.width, height * CGFloat(parts) / natural.height)
        }
        return (1...8).first { scale($0) >= 0.5 } ?? (1...8).max { scale($0) < scale($1) } ?? 1
    }

    /// The first of the files that is a picture, at most `maxPixel` on its long side. What ImageIO
    /// does not read (SVG) is drawn by AppKit when no other file can stand in.
    static func read(_ urls: [URL], maxPixel: Int) -> CGImage? {
        for url in urls {
            if let ready = autoreleasepool(invoking: { ImageFeatures.image(at: url, maxPixel: maxPixel).flatMap { embedded($0) } }) { return ready }
        }
        for url in urls {
            if let ready = autoreleasepool(invoking: { drawn(url, maxPixel: maxPixel).flatMap { embedded($0) } }) { return ready }
        }
        return nil
    }

    /// An SVG, drawn at `maxPixel` whatever the screen's scale.
    private static func drawn(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = CGFloat(maxPixel) / max(image.size.width, image.size.height)
        let size = CGSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        guard let canvas = Canvas.make(width: Int(size.width), height: Int(size.height)) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
        image.draw(in: CGRect(origin: .zero, size: size))
        return canvas.makeImage()
    }

    /// The picture as a JPEG the PDF keeps as it is, so a page weighs what the JPEG does, at most
    /// `maxPixel` on its long side. What is transparent goes on white, or on black when the
    /// picture itself is light.
    static func embedded(_ image: CGImage, maxPixel: Int = .max) -> CGImage? {
        let scale = min(1, Double(maxPixel) / Double(max(image.width, image.height)))
        let rect = CGRect(x: 0, y: 0, width: max(1, (Double(image.width) * scale).rounded()), height: max(1, (Double(image.height) * scale).rounded()))
        guard let context = Canvas.make(width: Int(rect.width), height: Int(rect.height)) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(isLightOnClear(image) ? Canvas.black : Canvas.white)
        context.fill(rect)
        context.draw(image, in: rect)
        guard let flat = context.makeImage(), let data = Canvas.encode(flat, type: "public.jpeg", quality: 0.82),
              let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// A white logo on a clear background would vanish on a white page.
    static func isLightOnClear(_ image: CGImage) -> Bool {
        guard ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) else { return false }
        let side = 32
        guard let context = Canvas.make(width: side, height: side) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return false }
        let stride = context.bytesPerRow
        var alpha = 0.0
        var light = 0
        var dark = 0
        var seen = 0
        for y in 0..<side {
            let row = data.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            for x in 0..<side {
                let pixel = row + x * 4
                let opacity = Double(pixel[3])
                alpha += opacity
                guard opacity > 64 else { continue }
                // The colours are multiplied by their alpha.
                let brightness = (0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])) / opacity
                seen += 1
                if brightness > 0.85 { light += 1 } else if brightness < 0.2 { dark += 1 }
            }
        }
        // White words beside a coloured sign are light too: what counts is what would vanish.
        return alpha < 0.95 * 255 * Double(side * side) && light > dark && Double(light) > 0.15 * Double(seen)
    }

    // MARK: A grid of pictures

    struct Grid: Equatable {
        static let gap: CGFloat = 12
        static let label: CGFloat = 18
        var columns: Int
        var rows: Int
        var labelled: Bool

        struct Place {
            var frame: CGRect
            /// The picture whole, at the top left, never more than twice its own pixels.
            func picture(_ size: CGSize) -> CGRect {
                let scale = min(frame.width / size.width, frame.height / size.height, 2)
                let width = size.width * scale
                let height = size.height * scale
                return CGRect(x: frame.minX, y: frame.maxY - height, width: width, height: height)
            }
        }

        func size(in area: CGSize) -> CGSize {
            CGSize(
                width: (area.width - CGFloat(columns - 1) * Self.gap) / CGFloat(columns),
                height: (area.height - CGFloat(rows - 1) * Self.gap) / CGFloat(rows) - (labelled ? Self.label : 0)
            )
        }

        func frame(_ index: Int, in area: CGRect) -> Place {
            let size = size(in: area.size)
            let step = size.height + Self.gap + (labelled ? Self.label : 0)
            return Place(frame: CGRect(
                x: area.minX + CGFloat(index % columns) * (size.width + Self.gap),
                y: area.maxY - CGFloat(index / columns) * step - (labelled ? Self.label : 0) - size.height,
                width: size.width, height: size.height
            ))
        }

        /// The size at which a picture is shown in its place.
        func shown(_ index: Int, _ size: CGSize, in area: CGSize) -> CGSize {
            frame(index, in: CGRect(origin: .zero, size: area)).picture(size).size
        }

        /// The number of columns that shows the pictures largest.
        static func best(for sizes: [CGSize], labelled: Bool, in area: CGSize) -> Grid {
            let grids = (1...max(1, sizes.count)).map { Grid(columns: $0, rows: (max(1, sizes.count) + $0 - 1) / $0, labelled: labelled) }
            func shown(_ grid: Grid) -> CGFloat {
                let place = Place(frame: CGRect(origin: .zero, size: grid.size(in: area)))
                guard place.frame.width > 0, place.frame.height > 0 else { return 0 }
                return sizes.reduce(0) { sum, size in
                    let picture = place.picture(size)
                    return sum + picture.width * picture.height
                }
            }
            return grids.max { shown($0) < shown($1) } ?? grids[0]
        }
    }

    // MARK: Words

    static let ink = CGColor(srgbRed: 0.04, green: 0.04, blue: 0.04, alpha: 1)
    static let faint = CGColor(srgbRed: 0.38, green: 0.38, blue: 0.38, alpha: 1)
    static let hairline = CGColor(srgbRed: 0.85, green: 0.85, blue: 0.85, alpha: 1)

    static func font(_ style: SpaceForAI.Line.Style) -> CTFont {
        switch style {
        case .heading, .label: .bold(textSize)
        case .text: .mono(textSize)
        }
    }

    private static func draw(_ text: String, font: CTFont, colour: CGColor, at point: CGPoint, context: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            .init(kCTForegroundColorAttributeName as String): colour,
            // Letters stay letters when the text is read back: "fi", never one sign for both.
            .init(kCTLigatureAttributeName as String): 0,
        ]
        context.textPosition = point
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes)), context)
    }
}

extension CTFont {
    static func plain(_ size: CGFloat) -> CTFont { CTFontCreateWithName("Helvetica" as CFString, size, nil) }
    static func bold(_ size: CGFloat) -> CTFont { CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil) }
    static func mono(_ size: CGFloat) -> CTFont { CTFontCreateWithName("Menlo-Regular" as CFString, size, nil) }
}
