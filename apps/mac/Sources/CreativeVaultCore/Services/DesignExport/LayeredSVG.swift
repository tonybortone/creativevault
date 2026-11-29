import CoreGraphics
import Foundation

/// Editable layers as SVG, from a `DesignLayout`: one group per element, real text with one
/// `<tspan>` per line, boxes with their fills, borders and radii, and images cut from the save's
/// own pictures. Design apps such as Figma turn each part into its own layer.
///
/// Shapes are placed in absolute coordinates with no `transform`, and the output never holds
/// `pattern`, `marker`, `mask`, `use` or `<style>`, which design apps drop or mishandle. Every
/// text and attribute is escaped, and the result is parsed again before it is returned.
public enum LayeredSVG {
    public enum TextMode: Sendable {
        /// One `<text>` per text block, one `<tspan>` per line and style.
        case tspansInOneText
        /// One `<text>` per line.
        case textPerLine
    }

    public struct Options: Sendable {
        public var textMode: TextMode = .tspansInOneText
        /// A clip path for rounded clips; false drops them.
        public var roundedClips: Bool = true
        public var maxBytes = 8_000_000

        public init(textMode: TextMode = .tspansInOneText, roundedClips: Bool = true, maxBytes: Int = 8_000_000) {
            self.textMode = textMode
            self.roundedClips = roundedClips
            self.maxBytes = maxBytes
        }
    }

    /// Why a save went across as one picture instead of layers.
    public enum PictureReason: String, Codable, Sendable {
        /// The save is mostly images, video or embeds, which load from the website (so the
        /// render never shows them) or lie past its own pictures.
        case media
        /// The render has text but did not come out like the page (it lacks the website's
        /// images, fonts and scripts), so its layers would be wrong.
        case layout
    }

    public struct Result: Sendable {
        public var svg: String
        /// The walk stopped at a limit: only the first part is there.
        public var truncated: Bool
        /// Images drawn as grey boxes.
        public var placeholders: Int
        /// The render did not match the pictures, so every image is a grey box.
        public var cropsUntrusted: Bool
        /// Set when the SVG is the save's own picture as one image, not layers.
        public var picture: PictureReason? = nil
    }

    /// Layers that are mostly grey boxes, or nothing at all, help nobody: then the save's own
    /// picture goes across instead, when it has one. The grey share is the part of the saved
    /// part that grey boxes cover where the picture would fill them.
    static let greyShareForPicture = 0.5
    /// With a render that does not match the pictures, a smaller grey share is enough.
    static let untrustedGreyShareForPicture = 0.1

    public static func make(_ layout: DesignLayout, title: String, crops: CropSources?, background: RGBA?, options: Options = .init()) throws -> Result {
        let page = background ?? crops?.pageBackground(layout) ?? CropSources.pageBackground(layout)
        let builder = SVGBuilder(layout: layout, crops: crops, page: page, options: options)
        let body = builder.document(title: title)
        if let crops {
            let size = crops.part ?? CGSize(width: layout.width, height: layout.height)
            if let picture = crops.picture(size: size), let reason = builder.pictureReason(picture: picture.rect, part: size),
               let svg = pictureSVG(title: title, size: size, image: picture.image, rect: picture.rect, page: page, maxBytes: options.maxBytes) {
                guard (try? SafeXML.parse(svg)) != nil else { throw DesignExportError.invalidOutput }
                return Result(svg: svg, truncated: false, placeholders: 0, cropsUntrusted: crops.cropsUntrusted, picture: reason)
            }
        }
        var placeholdersFromBudget = Set<Int>()
        var level = 0
        var svg = builder.serialise(body, level: level, placeholders: placeholdersFromBudget)
        while svg.utf8.count > options.maxBytes && level < 2 {
            level += 1
            svg = builder.serialise(body, level: level, placeholders: placeholdersFromBudget)
        }
        if svg.utf8.count > options.maxBytes {
            // The largest images become grey boxes first.
            var total = svg.utf8.count
            for (slot, bytes) in builder.encodedSizes(level: level).sorted(by: { $0.1 > $1.1 }) where total > options.maxBytes {
                placeholdersFromBudget.insert(slot)
                total -= bytes - 160 // a grey box still takes a line
            }
            svg = builder.serialise(body, level: level, placeholders: placeholdersFromBudget)
        }
        guard (try? SafeXML.parse(svg)) != nil else { throw DesignExportError.invalidOutput }
        let placeholders = builder.slots.indices.filter { builder.slots[$0].isPlaceholder || placeholdersFromBudget.contains($0) }.count
        return Result(svg: svg, truncated: layout.truncated, placeholders: placeholders, cropsUntrusted: crops?.cropsUntrusted ?? false)
    }

    /// The save's own picture of the part as one image layer at `rect`, over the page colour
    /// where the picture does not reach. Nil when it does not fit `maxBytes`.
    static func pictureSVG(title: String, size: CGSize, image: CGImage, rect: CGRect, page: RGBA, maxBytes: Int) -> String? {
        func n(_ value: Double) -> String { SVGNumber.format(value) }
        var names = LayerNames()
        let group = title.isEmpty ? "Layers" : title
        _ = names.unique(group)
        let cssLongest = max(rect.width, rect.height)
        // The same ladder as the layers' images: quality 0.85 at up to twice the CSS size, then
        // 0.7, then the CSS size itself.
        for (quality, factor) in [(0.85, 2.0), (0.7, 2.0), (0.7, 1.0)] {
            guard let jpeg = ImageFiles.jpeg(image, quality: quality, background: page, maxPixelSide: min(4096, factor * cssLongest)) else { return nil }
            var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"\(n(size.width))\" height=\"\(n(size.height))\" viewBox=\"0 0 \(n(size.width)) \(n(size.height))\">\n"
            out += "<g id=\"\(SafeXML.escapeAttribute(group))\">"
            if rect != CGRect(origin: .zero, size: size) {
                out += "<rect id=\"\(SafeXML.escapeAttribute(names.unique("Page background")))\" width=\"\(n(size.width))\" height=\"\(n(size.height))\" fill=\"\(page.hex)\"/>\n"
            }
            out += "<image id=\"\(SafeXML.escapeAttribute(names.unique("Picture")))\" x=\"\(n(rect.minX))\" y=\"\(n(rect.minY))\" width=\"\(n(rect.width))\" height=\"\(n(rect.height))\""
            out += " preserveAspectRatio=\"none\" xlink:href=\"data:image/jpeg;base64,\(jpeg.base64EncodedString())\"/>\n"
            out += "</g>\n</svg>\n"
            if out.utf8.count <= maxBytes { return out }
        }
        return nil
    }
}

extension LayeredSVG {
    /// The layers of a save from its layout, with images cut from the save's own preview and
    /// screenshot, over the colour of the page it came from. Decodes pictures: call it off the
    /// main actor.
    public static func make(item: SavedItem, layout: DesignLayout, options: Options = .init()) throws -> Result {
        let crops = CropSources(item: item, layout: layout)
        return try make(layout, title: item.title, crops: crops, background: crops.pageBackground(layout), options: options)
    }
}

/// A piece of the output before it is written out.
indirect enum SVGLayer {
    case group(id: String, attributes: String, children: [SVGLayer])
    /// A shape: `<tag id attributes/>`.
    case shape(id: String, tag: String, attributes: String)
    /// An image slot, written at the size ladder's level.
    case image(slot: Int)
    /// Finished markup: text and nested SVG.
    case markup(String)

    func renamed(_ name: String) -> SVGLayer {
        switch self {
        case .shape(_, let tag, let attributes): .shape(id: name, tag: tag, attributes: attributes)
        case .group(_, let attributes, let children): .group(id: name, attributes: attributes, children: children)
        default: self
        }
    }
}

/// An image in the output: a crop, a data address used as it is, or a grey box.
struct ImageSlot {
    enum Content {
        case crop(CGImage)
        case data(String)
        case placeholder
    }

    var name: String
    var placeholderName: String
    var rect: CGRect
    var content: Content
    var cache: [Int: String] = [:]

    var isPlaceholder: Bool {
        if case .placeholder = content { return true }
        return false
    }
}

final class SVGBuilder {
    typealias Element = DesignLayout.Element
    typealias Node = DesignLayout.Node

    let layout: DesignLayout
    let crops: CropSources?
    let page: RGBA
    let options: LayeredSVG.Options
    var names = LayerNames()
    var defs: [String] = []
    var slots: [ImageSlot] = []
    private var gradients = 0, clips = 0, shadows = 0
    /// For `pictureReason`: text layers, nested SVGs and painted boxes made; media met (an
    /// image, video, embed or `url()` background, loaded or not); media that collapsed in the
    /// render, as an image or video from the website does when it cannot load.
    private(set) var texts = 0, vectors = 0, shapes = 0, media = 0, collapsed = 0

    static let replaced: Set<String> = ["img", "video", "iframe", "canvas", "object", "embed"]
    static let placeholderFill = "#D9D9D9"

    struct Context {
        /// A square clip from an ancestor: shapes and images are cut to it.
        var clip: CGRect? = nil
        /// The gradient fill of `background-clip: text`, for text with a transparent fill.
        var textGradient: String? = nil
    }

    init(layout: DesignLayout, crops: CropSources?, page: RGBA, options: LayeredSVG.Options) {
        self.layout = layout
        self.crops = crops
        self.page = page
        self.options = options
    }

    var untrusted: Bool { crops?.cropsUntrusted ?? false }

    // MARK: Document

    func document(title: String) -> [SVGLayer] {
        let root = layout.root
        var children: [SVGLayer] = []
        if root.backgroundColour == nil && !root.hasBackgroundImage {
            let name = names.unique("Page background")
            children.append(.shape(id: name, tag: "rect", attributes: rectAttributes(CGRect(x: 0, y: 0, width: layout.width, height: layout.height)) + " fill=\"\(page.hex)\""))
        }
        _ = names.unique(title)
        // A cut layout (a page longer than its screenshot, or a walk that hit a limit) stops at
        // the canvas: what crosses its edge is cut there, as the walk cut what lies past it.
        let canvas = CGRect(x: 0, y: 0, width: layout.width, height: layout.height)
        children += element(root, Context(clip: layout.truncated ? canvas : nil))
        return [.group(id: title.isEmpty ? "Layers" : title, attributes: "", children: children)]
    }

    /// Why the layers should give way to the save's own picture, after `document`, or nil to
    /// keep them. `picture` is where the picture lands on the part of size `part`.
    ///
    /// The picture wins when the render is empty; when nothing in it can be edited and it met
    /// media (shapes alone, such as CSS art, stay layers); when its render does not fit and
    /// media collapsed in it; or when grey boxes would cover much of the part where the picture
    /// fills them (less is enough when the render does not fit). With text and a render that
    /// does not fit, the layout came out wrong; otherwise the save is media.
    func pictureReason(picture: CGRect, part: CGSize) -> LayeredSVG.PictureReason? {
        let canvas = CGRect(x: 0, y: 0, width: layout.width, height: layout.height)
        let reason: LayeredSVG.PictureReason = texts > 0 && untrusted ? .layout : .media
        guard canvas.width >= 1, canvas.height >= 1, part.width > 0, part.height > 0 else { return reason }
        let pictures = slots.filter { !$0.isPlaceholder }.count
        if texts == 0 && pictures == 0 && vectors == 0 && (shapes == 0 || media > 0) { return reason }
        if untrusted && collapsed > 0 { return reason }
        // Grey boxes often repeat one box (an element and its wrapper): each box counts once.
        // With a render that fits, a box counts only where the picture would fill it: grey past
        // the picture's edge stays grey either way. A render that does not fit has no such map.
        let k = crops?.k ?? 1
        var seen = Set<[Double]>()
        var grey = 0.0
        for slot in slots where slot.isPlaceholder {
            var box = slot.rect.intersection(canvas)
            guard !box.isNull, seen.insert([box.minX, box.minY, box.width, box.height]).inserted else { continue }
            if untrusted {
                grey += box.width * box.height / (canvas.width * canvas.height)
            } else {
                box = CGRect(x: box.minX, y: box.minY * k, width: box.width, height: box.height * k).intersection(picture)
                if !box.isNull { grey += box.width * box.height / (part.width * part.height) }
            }
        }
        let share = min(1, grey)
        if share >= LayeredSVG.greyShareForPicture { return reason }
        if untrusted && share >= LayeredSVG.untrustedGreyShareForPicture { return reason }
        return nil
    }

    func serialise(_ layers: [SVGLayer], level: Int, placeholders: Set<Int>) -> String {
        var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"\(n(layout.width))\" height=\"\(n(layout.height))\" viewBox=\"0 0 \(n(layout.width)) \(n(layout.height))\">\n"
        if !defs.isEmpty { out += "<defs>" + defs.joined() + "</defs>\n" }
        for layer in layers { write(layer, into: &out, level: level, placeholders: placeholders) }
        out += "</svg>\n"
        return out
    }

    private func write(_ layer: SVGLayer, into out: inout String, level: Int, placeholders: Set<Int>) {
        switch layer {
        case .group(let id, let attributes, let children):
            out += "<g id=\"\(SafeXML.escapeAttribute(id))\"\(attributes)>"
            for child in children { write(child, into: &out, level: level, placeholders: placeholders) }
            out += "</g>\n"
        case .shape(let id, let tag, let attributes):
            out += "<\(tag) id=\"\(SafeXML.escapeAttribute(id))\"\(attributes)/>\n"
        case .markup(let markup):
            out += markup + "\n"
        case .image(let slot):
            out += imageMarkup(slot, level: level, placeholder: placeholders.contains(slot)) + "\n"
        }
    }

    /// The encoded size of each image at a level, in bytes.
    func encodedSizes(level: Int) -> [(Int, Int)] {
        slots.indices.compactMap { index in
            guard !slots[index].isPlaceholder else { return nil }
            return (index, imageMarkup(index, level: level, placeholder: false).utf8.count)
        }
    }

    private func imageMarkup(_ index: Int, level: Int, placeholder: Bool) -> String {
        let slot = slots[index]
        let geometry = rectAttributes(slot.rect)
        func grey() -> String {
            "<rect id=\"\(SafeXML.escapeAttribute(slot.placeholderName))\"\(geometry) fill=\"\(Self.placeholderFill)\"/>"
        }
        if placeholder { return grey() }
        let href: String
        switch slot.content {
        case .placeholder:
            return grey()
        case .data(let data):
            href = data
        case .crop(let image):
            if let cached = slots[index].cache[level] {
                href = cached
            } else {
                // Level 0: quality 0.85 at up to twice the CSS size. 1: quality 0.7. 2: 1x.
                let cssLongest = max(slot.rect.width, slot.rect.height)
                let side = min(4096, level >= 2 ? cssLongest : 2 * cssLongest)
                guard let jpeg = ImageFiles.jpeg(image, quality: level >= 1 ? 0.7 : 0.85, background: page, maxPixelSide: side) else { return grey() }
                href = "data:image/jpeg;base64," + jpeg.base64EncodedString()
                slots[index].cache[level] = href
            }
        }
        return "<image id=\"\(SafeXML.escapeAttribute(slot.name))\"\(geometry) preserveAspectRatio=\"none\" xlink:href=\"\(SafeXML.escapeAttribute(href))\"/>"
    }

    // MARK: Elements

    func element(_ e: Element, _ ctx: Context) -> [SVGLayer] {
        if e.opacity <= 0 { return [] }
        if e.display == "contents" { return children(of: e, ctx) }
        let name = names.unique(Self.replaced.contains(e.tag) && LayerNames.base(for: e) == "Group" ? "Image" : LayerNames.base(for: e))
        let opacity = e.opacity < 1 ? " opacity=\"\(n(e.opacity))\"" : ""

        // A rotated or scaled element: one picture of it.
        if e.xf == true {
            guard e.isVisible, let layer = imageLayer(name: name, rect: e.rect, ctx: ctx) else { return [] }
            return wrap(name: name, opacity: opacity, own: [layer], kids: [], clip: nil)
        }

        var own = ownPaint(e, name: name, ctx: ctx)
        var childContext = ctx
        if isGradientText(e), let gradient = gradientFill(e) { childContext.textGradient = gradient }

        if Self.replaced.contains(e.tag) {
            media += 1
            if e.isVisible {
                let box = inset(inset(e.rect, e.borderWidths), e.paddings)
                if box.width < 0.5 || box.height < 0.5 {
                    collapsed += 1
                } else if let image = replacedImage(e, name: name, ctx: ctx) {
                    own.append(image)
                }
            }
            return wrap(name: name, opacity: opacity, own: own, kids: [], clip: nil)
        }
        if e.tag == "svg" {
            if e.isVisible, let svg = nestedSVG(e, name: name, ctx: ctx) { own.append(svg) }
            return wrap(name: name, opacity: opacity, own: own, kids: [], clip: nil)
        }

        var clip: String?
        if e.clipsOverflow {
            let box = paddingBox(e)
            childContext.clip = intersect(ctx.clip, box)
            let radii = innerRadii(e)
            if !radii.isZero, options.roundedClips, needsRoundedClip(e, box: box, radii: radii) {
                clip = clipPath(box, radii: radii)
            }
        }
        let kids = children(of: e, childContext)
        return wrap(name: name, opacity: opacity, own: own, kids: kids, clip: clip)
    }

    /// The element's layers: one shape named after it, its only child, or a group.
    private func wrap(name: String, opacity: String, own: [SVGLayer], kids: [SVGLayer], clip: String?) -> [SVGLayer] {
        if own.isEmpty && kids.isEmpty { return [] }
        if opacity.isEmpty && clip == nil {
            if kids.isEmpty && own.count == 1 { return [own[0].renamed(name)] }
            if own.isEmpty && kids.count == 1 { return kids }
        }
        var children = own
        if let clip, !kids.isEmpty {
            children.append(.group(id: names.unique("\(name) content"), attributes: " clip-path=\"url(#\(clip))\"", children: kids))
        } else {
            children += kids
        }
        return [.group(id: name, attributes: opacity, children: children)]
    }

    // MARK: Children, text blocks and paint order

    private struct Segment {
        var text: String
        var rect: CGRect
        var baseline: Double
        var style: Element
        var fill: String
        var fillOpacity: Double
    }

    private struct Ordered {
        var bucket: Int
        var z: Int
        var index: Int
        var layers: [SVGLayer]
    }

    /// The layers inside an element: its children in paint order, with each run of inline
    /// content (text and unpainted inline elements) as one text block at its place.
    func children(of e: Element, _ ctx: Context) -> [SVGLayer] {
        var ordered: [Ordered] = []
        var run: [[Segment]] = []
        var runLeads: [Bool] = []
        var runTrails: [Bool] = []
        var index = 0

        func flush() {
            defer { run = []; runLeads = []; runTrails = [] }
            let layers = textLayers(run, leads: runLeads, trails: runTrails, ctx: ctx)
            if !layers.isEmpty {
                ordered.append(Ordered(bucket: 1, z: 0, index: index, layers: layers))
                index += 1
            }
        }

        func add(_ node: Node, parent: Element) {
            switch node {
            case .text(let textRun):
                let segments = textRun.l.compactMap { line -> Segment? in
                    guard ctx.clip.map({ $0.intersects(line.rect) }) ?? true else { return nil }
                    return segment(line, style: parent, ctx: ctx)
                }
                if !segments.isEmpty {
                    run.append(segments)
                    runLeads.append(textRun.lead)
                    runTrails.append(textRun.trail)
                }
            case .element(let child):
                if child.display == "contents" {
                    for grandchild in child.k { add(grandchild, parent: child) }
                } else if isInlineContent(child) {
                    for grandchild in child.k { add(grandchild, parent: child) }
                } else {
                    flush()
                    let layers = element(child, ctx)
                    guard !layers.isEmpty else { return }
                    let (bucket, z) = paintBucket(child)
                    ordered.append(Ordered(bucket: bucket, z: z, index: index, layers: layers))
                    index += 1
                }
            }
        }

        for node in e.k { add(node, parent: e) }
        flush()
        return ordered.sorted { ($0.bucket, $0.z, $0.index) < ($1.bucket, $1.z, $1.index) }.flatMap(\.layers)
    }

    /// 0: positioned with a negative z-index, 1: in flow, 2: positioned at auto or 0,
    /// 3: positive z-index, ascending.
    private func paintBucket(_ e: Element) -> (Int, Int) {
        guard e.isPositioned else { return (1, 0) }
        let z = e.zIndex ?? 0
        if z < 0 { return (0, z) }
        if z == 0 { return (2, 0) }
        return (3, z)
    }

    private func isInlineContent(_ e: Element) -> Bool {
        e.isInline && !e.hasOwnPaint && e.xf != true && e.opacity >= 1 && !Self.replaced.contains(e.tag) && e.tag != "svg" && e.fr == nil
    }

    private func segment(_ line: DesignLayout.Line, style: Element, ctx: Context) -> Segment? {
        let text = SafeXML.stripInvalid(line.s)
        guard !text.isEmpty else { return nil }
        var fill = CSSColour.parse(style.style("-webkit-text-fill-color")) ?? CSSColour.parse(style.style("color")) ?? RGBA(r: 0, g: 0, b: 0)
        if fill.a <= 0 {
            if let gradient = ctx.textGradient {
                return Segment(text: text, rect: line.rect, baseline: line.b, style: style, fill: "url(#\(gradient))", fillOpacity: 1)
            }
            guard let colour = CSSColour.parse(style.style("color")), colour.a > 0 else { return nil }
            fill = colour
        }
        return Segment(text: text, rect: line.rect, baseline: line.b, style: style, fill: fill.hex, fillOpacity: fill.a)
    }

    /// One `<text>` per block (or per line), each line a flat `<tspan>` with its own x and y.
    private func textLayers(_ nodes: [[Segment]], leads: [Bool], trails: [Bool], ctx: Context) -> [SVGLayer] {
        guard !nodes.isEmpty else { return [] }
        // Whitespace between two text nodes on one line becomes a space.
        var flat: [Segment] = []
        for (i, segments) in nodes.enumerated() {
            if i > 0, var previous = flat.last, let first = segments.first,
               abs(previous.baseline - first.baseline) <= 1, trails[i - 1] || leads[i],
               !previous.text.hasSuffix(" ") {
                previous.text += " "
                flat[flat.count - 1] = previous
            }
            flat += segments
        }
        // Rows by baseline, within 1 px, each ordered by x.
        var rows: [[Segment]] = []
        for segment in flat.sorted(by: { $0.baseline < $1.baseline }) {
            if let last = rows.last?.first, abs(last.baseline - segment.baseline) <= 1 {
                rows[rows.count - 1].append(segment)
            } else {
                rows.append([segment])
            }
        }
        rows = rows.map { $0.sorted { $0.rect.minX < $1.rect.minX } }
        switch options.textMode {
        case .tspansInOneText:
            return [textElement(rows.flatMap { $0 })]
        case .textPerLine:
            return rows.map { textElement($0) }
        }
    }

    private func textElement(_ segments: [Segment]) -> SVGLayer {
        texts += 1
        let first = segments[0]
        let name = names.unique(LayerNames.text(segments.map(\.text).joined(separator: " ")))
        let base = textAttributes(first)
        var out = "<text id=\"\(SafeXML.escapeAttribute(name))\" xml:space=\"preserve\""
        out += " font-family=\"\(SafeXML.escapeAttribute(base.family))\" font-size=\"\(base.size)\""
        if base.weight != "400" { out += " font-weight=\"\(base.weight)\"" }
        if base.italic { out += " font-style=\"italic\"" }
        if let spacing = CSSLength.px(first.style.style("letter-spacing")), spacing != 0 {
            out += " letter-spacing=\"\(n(spacing))\""
        }
        out += " fill=\"\(first.fill)\""
        if first.fillOpacity < 1 { out += " fill-opacity=\"\(n(first.fillOpacity))\"" }
        out += ">"
        for segment in segments {
            let own = textAttributes(segment)
            out += "<tspan x=\"\(n(segment.rect.minX))\" y=\"\(n(segment.baseline))\""
            if own.family != base.family { out += " font-family=\"\(SafeXML.escapeAttribute(own.family))\"" }
            if own.size != base.size { out += " font-size=\"\(own.size)\"" }
            if own.weight != base.weight { out += " font-weight=\"\(own.weight)\"" }
            if own.italic != base.italic { out += " font-style=\"\(own.italic ? "italic" : "normal")\"" }
            if segment.fill != first.fill { out += " fill=\"\(segment.fill)\"" }
            if segment.fillOpacity != first.fillOpacity { out += " fill-opacity=\"\(n(segment.fillOpacity))\"" }
            out += ">" + SafeXML.escapeText(segment.text) + "</tspan>"
        }
        out += "</text>"
        return .markup(out)
    }

    private func textAttributes(_ segment: Segment) -> (family: String, size: String, weight: String, italic: Bool) {
        let style = segment.style
        let family = CSSFont.firstFamily(style.style("font-family"))
        let size = n(CSSLength.px(style.style("font-size")) ?? 16)
        var weight = style.style("font-weight")
        if weight == "normal" { weight = "400" }
        if weight == "bold" { weight = "700" }
        let fontStyle = style.style("font-style")
        return (family, size, weight, fontStyle.hasPrefix("italic") || fontStyle.hasPrefix("oblique"))
    }

    // MARK: Own paint

    private func ownPaint(_ e: Element, name: String, ctx: Context) -> [SVGLayer] {
        guard e.isVisible else { return [] }
        if e.isInline, let fragments = e.fr, !fragments.isEmpty {
            let rects = fragments.map { DesignLayout.rect($0) }
            var out: [SVGLayer] = []
            for (i, rect) in rects.enumerated() {
                let suffix = rects.count > 1 ? " \(i + 1)" : ""
                out += boxPaint(e, box: rect, radii: rects.count == 1 ? CSSRadii.of(e, size: rect.size) : .zero, name: name, suffix: suffix, ctx: ctx, shadow: i == 0)
            }
            return out
        }
        return boxPaint(e, box: e.rect, radii: CSSRadii.of(e, size: e.rect.size), name: name, suffix: "", ctx: ctx, shadow: true)
    }

    private func boxPaint(_ e: Element, box: CGRect, radii: CSSRadii, name: String, suffix: String, ctx: Context, shadow: Bool) -> [SVGLayer] {
        var out: [SVGLayer] = []
        let borders = e.borderWidths
        let paddings = e.paddings
        let gradientText = isGradientText(e)
        var paintBox = box
        var paintRadii = radii
        switch e.style("background-clip") {
        case "padding-box":
            paintBox = inset(box, borders)
            paintRadii = radii.inset(top: borders[0], right: borders[1], bottom: borders[2], left: borders[3])
        case "content-box":
            paintBox = inset(inset(box, borders), paddings)
            paintRadii = radii.inset(top: borders[0] + paddings[0], right: borders[1] + paddings[1], bottom: borders[2] + paddings[2], left: borders[3] + paddings[3])
        default: break
        }
        var filter = shadow ? shadowFilter(e) : nil

        if !gradientText, let colour = e.backgroundColour {
            var attributes = " fill=\"\(colour.hex)\""
            if colour.a < 1 { attributes += " fill-opacity=\"\(n(colour.a))\"" }
            if let f = filter { attributes += " filter=\"url(#\(f))\""; filter = nil }
            if let shape = boxShape(name: "\(name) background\(suffix)", box: paintBox, radii: paintRadii, attributes: attributes, ctx: ctx) {
                out.append(shape)
            }
        }
        if !gradientText {
            let layers = CSSBackground.layers(e.style("background-image"))
            for (i, layer) in layers.reversed().enumerated() {
                let layerName = layers.count > 1 ? "\(name) background image\(suffix) \(i + 1)" : "\(name) background image\(suffix)"
                if let gradient = CSSGradient.parse(layer, box: paintBox) {
                    var attributes = " fill=\"url(#\(gradientDef(gradient)))\""
                    if let f = filter { attributes += " filter=\"url(#\(f))\""; filter = nil }
                    if let shape = boxShape(name: layerName, box: paintBox, radii: paintRadii, attributes: attributes, ctx: ctx) {
                        out.append(shape)
                    }
                } else if let picture = backgroundPicture(e, name: layerName, ctx: ctx) {
                    out.append(picture)
                }
            }
        }
        out += borderLayers(e, box: box, radii: radii, name: name, suffix: suffix, ctx: ctx)
        return out
    }

    /// A `url()`, conic, repeating or unknown background: the picture of the padding box when no
    /// text lies on it, else its average colour, so the text is not baked into a second copy.
    private func backgroundPicture(_ e: Element, name: String, ctx: Context) -> SVGLayer? {
        media += 1
        let box = paddingBox(e)
        guard let visible = visibleRect(box, ctx) else { return nil }
        if untrusted || crops == nil {
            return containsText(e) ? nil : imageSlot(name: name, rect: visible, content: .placeholder)
        }
        if !containsText(e) {
            if let picture = crops?.crop(visible) { return imageSlot(name: name, rect: visible, content: .crop(picture)) }
            return imageSlot(name: name, rect: visible, content: .placeholder)
        }
        guard let colour = crops?.averageColour(visible) else { return nil }
        var attributes = rectAttributes(visible) + " fill=\"\(colour.hex)\""
        if colour.a < 1 { attributes += " fill-opacity=\"\(n(colour.a))\"" }
        return .shape(id: names.unique(name), tag: "rect", attributes: attributes)
    }

    private func borderLayers(_ e: Element, box: CGRect, radii: CSSRadii, name: String, suffix: String, ctx: Context) -> [SVGLayer] {
        let widths = e.borderWidths
        guard widths.contains(where: { $0 > 0 }) else { return [] }
        let sides = ["top", "right", "bottom", "left"]
        let colours = sides.map { e.style("border-\($0)-color") }
        let styles = sides.map { e.style("border-\($0)-style") }
        if widths.allSatisfy({ $0 == widths[0] }), Set(colours).count == 1, Set(styles).count == 1 {
            let w = widths[0]
            guard let colour = CSSColour.parse(colours[0]), colour.a > 0 else { return [] }
            var attributes = " fill=\"none\" stroke=\"\(colour.hex)\""
            if colour.a < 1 { attributes += " stroke-opacity=\"\(n(colour.a))\"" }
            attributes += " stroke-width=\"\(n(w))\""
            if styles[0] == "dashed" { attributes += " stroke-dasharray=\"\(n(3 * w)) \(n(3 * w))\"" }
            if styles[0] == "dotted" { attributes += " stroke-dasharray=\"\(n(w)) \(n(w))\"" }
            let half = w / 2
            let shape = boxShape(name: "\(name) border\(suffix)", box: box.insetBy(dx: half, dy: half),
                                 radii: radii.inset(top: half, right: half, bottom: half, left: half), attributes: attributes, ctx: ctx)
            return shape.map { [$0] } ?? []
        }
        var out: [SVGLayer] = []
        for (i, side) in sides.enumerated() where widths[i] > 0 {
            guard let colour = CSSColour.parse(colours[i]), colour.a > 0 else { continue }
            let w = widths[i]
            let rect: CGRect
            switch side {
            case "top": rect = CGRect(x: box.minX, y: box.minY, width: box.width, height: w)
            case "right": rect = CGRect(x: box.maxX - w, y: box.minY, width: w, height: box.height)
            case "bottom": rect = CGRect(x: box.minX, y: box.maxY - w, width: box.width, height: w)
            default: rect = CGRect(x: box.minX, y: box.minY, width: w, height: box.height)
            }
            var attributes = " fill=\"\(colour.hex)\""
            if colour.a < 1 { attributes += " fill-opacity=\"\(n(colour.a))\"" }
            if let shape = boxShape(name: "\(name) border \(side)\(suffix)", box: rect, radii: .zero, attributes: attributes, ctx: ctx) {
                out.append(shape)
            }
        }
        return out
    }

    /// The outer shadow with the largest blur, as a drop shadow filter. Spread is left out.
    private func shadowFilter(_ e: Element) -> String? {
        guard let shadow = CSSShadow.parse(e.style("box-shadow")).filter({ !$0.inset }).max(by: { $0.blur < $1.blur }),
              shadow.colour.a > 0 else { return nil }
        shadows += 1
        let id = "cv-s\(shadows)"
        var def = "<filter id=\"\(id)\" x=\"-50%\" y=\"-50%\" width=\"200%\" height=\"200%\">"
        def += "<feDropShadow dx=\"\(n(shadow.x))\" dy=\"\(n(shadow.y))\" stdDeviation=\"\(n(shadow.blur / 2))\" flood-color=\"\(shadow.colour.hex)\""
        if shadow.colour.a < 1 { def += " flood-opacity=\"\(n(shadow.colour.a))\"" }
        def += "/></filter>"
        defs.append(def)
        return id
    }

    // MARK: Gradient text

    private func isGradientText(_ e: Element) -> Bool {
        let clip = e.style("background-clip") == "text" || e.style("-webkit-background-clip") == "text"
        guard clip, let fill = CSSColour.parse(e.style("-webkit-text-fill-color")) else { return false }
        return fill.a <= 0
    }

    private func gradientFill(_ e: Element) -> String? {
        for layer in CSSBackground.layers(e.style("background-image")) {
            if let gradient = CSSGradient.parse(layer, box: e.rect) { return gradientDef(gradient) }
        }
        return nil
    }

    private func gradientDef(_ gradient: CSSGradient) -> String {
        gradients += 1
        let id = "cv-g\(gradients)"
        var def: String
        switch gradient.kind {
        case .linear(let x1, let y1, let x2, let y2):
            def = "<linearGradient id=\"\(id)\" gradientUnits=\"userSpaceOnUse\" x1=\"\(n(x1))\" y1=\"\(n(y1))\" x2=\"\(n(x2))\" y2=\"\(n(y2))\">"
        case .radial(let cx, let cy, let r, let ry):
            def = "<radialGradient id=\"\(id)\" gradientUnits=\"userSpaceOnUse\" cx=\"\(n(cx))\" cy=\"\(n(cy))\" r=\"\(n(r))\""
            if abs(ry - r) > 0.01 {
                def += " gradientTransform=\"translate(\(n(cx)) \(n(cy))) scale(1 \(n4(ry / r))) translate(\(n(-cx)) \(n(-cy)))\""
            }
            def += ">"
        }
        for stop in gradient.stops {
            def += "<stop offset=\"\(n4(stop.offset))\" stop-color=\"\(stop.colour.hex)\""
            if stop.colour.a < 1 { def += " stop-opacity=\"\(n(stop.colour.a))\"" }
            def += "/>"
        }
        switch gradient.kind {
        case .linear: def += "</linearGradient>"
        case .radial: def += "</radialGradient>"
        }
        defs.append(def)
        return id
    }

    // MARK: Images

    private func imageSlot(name: String, rect: CGRect, content: ImageSlot.Content) -> SVGLayer {
        let placeholderName = names.unique("Image placeholder")
        slots.append(ImageSlot(name: name, placeholderName: placeholderName, rect: rect, content: content))
        return .image(slot: slots.count - 1)
    }

    /// A picture of a rectangle, or a grey box when there is none to trust.
    private func imageLayer(name: String, rect: CGRect, ctx: Context) -> SVGLayer? {
        guard let visible = visibleRect(rect, ctx) else { return nil }
        if !untrusted, let picture = crops?.crop(visible) {
            return imageSlot(name: name, rect: visible, content: .crop(picture))
        }
        return imageSlot(name: name, rect: visible, content: .placeholder)
    }

    private func replacedImage(_ e: Element, name: String, ctx: Context) -> SVGLayer? {
        let box = inset(inset(e.rect, e.borderWidths), e.paddings)
        guard let visible = visibleRect(box, ctx) else { return nil }
        let layer: SVGLayer
        if let src = e.a["src"], visible == box,
           src.range(of: #"^data:image/(png|jpeg|gif|webp);base64,[A-Za-z0-9+/=\s]+$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            layer = imageSlot(name: name, rect: box, content: .data(src))
        } else if let picture = imageLayer(name: name, rect: visible, ctx: ctx) {
            layer = picture
        } else {
            return nil
        }
        // An image with its own radius keeps its rounded corners.
        let radii = CSSRadii.of(e, size: e.rect.size).inset(top: e.borderWidths[0] + e.paddings[0], right: e.borderWidths[1] + e.paddings[1],
                                                           bottom: e.borderWidths[2] + e.paddings[2], left: e.borderWidths[3] + e.paddings[3])
        if !radii.isZero, options.roundedClips {
            let clip = clipPath(box, radii: radii)
            return .group(id: names.unique("\(name) clip"), attributes: " clip-path=\"url(#\(clip))\"", children: [layer])
        }
        return layer
    }

    /// An inline `svg`, cleaned, placed at its box as a nested `<svg>`. A refused or broken one
    /// is cut from the pictures instead.
    private func nestedSVG(_ e: Element, name: String, ctx: Context) -> SVGLayer? {
        let rect = e.rect
        guard rect.width >= 0.5, rect.height >= 0.5, ctx.clip.map({ $0.intersects(rect) }) ?? true else { return nil }
        // An svg the cleaner emptied (a sprite or picture from outside that it dropped) draws
        // nothing: it goes like one it refused.
        guard let markup = e.svg, let clean = SVGSanitizer.clean(markup, mode: .nested),
              let document = try? SafeXML.parse(clean), let root = document.rootElement(), Self.paints(root) else {
            return imageLayer(name: name, rect: rect, ctx: ctx)
        }
        let colour = (CSSColour.parse(e.style("color")) ?? RGBA(r: 0, g: 0, b: 0)).hex
        replaceCurrentColor(root, with: colour)
        let label = e.a["aria-label"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = root.elements(forName: "title").first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = (label?.isEmpty == false ? label : nil) ?? (title?.isEmpty == false ? title : nil).map { LayerNames.text($0) } ?? name
        let finalName = id == name ? name : names.unique(id)
        for attr in ["id", "x", "y", "width", "height", "style", "class"] { root.removeAttribute(forName: attr) }
        if root.attribute(forName: "viewBox") == nil {
            root.addAttribute(SVGSanitizer.attribute("viewBox", "0 0 \(n(rect.width)) \(n(rect.height))"))
        }
        root.addAttribute(SVGSanitizer.attribute("id", SafeXML.stripInvalid(finalName)))
        root.addAttribute(SVGSanitizer.attribute("x", n(rect.minX)))
        root.addAttribute(SVGSanitizer.attribute("y", n(rect.minY)))
        root.addAttribute(SVGSanitizer.attribute("width", n(rect.width)))
        root.addAttribute(SVGSanitizer.attribute("height", n(rect.height)))
        vectors += 1
        return .markup(root.xmlString(options: [.nodeCompactEmptyElement]))
    }

    /// What draws on its own in an svg, and what never does.
    private static let painting: Set<String> = ["path", "rect", "circle", "ellipse", "line", "polyline", "polygon", "text", "image", "use"]
    private static let unpainted: Set<String> = ["defs", "clippath", "mask", "symbol", "pattern", "lineargradient", "radialgradient", "filter", "title", "desc", "metadata", "style"]

    /// True when something in the cleaned svg draws.
    static func paints(_ element: XMLElement) -> Bool {
        for case let child as XMLElement in element.children ?? [] {
            let tag = SVGSanitizer.local(child)
            if painting.contains(tag) { return true }
            if !unpainted.contains(tag), paints(child) { return true }
        }
        return false
    }

    private func replaceCurrentColor(_ element: XMLElement, with colour: String) {
        for attr in element.attributes ?? [] {
            if let value = attr.stringValue, value.range(of: "currentcolor", options: .caseInsensitive) != nil {
                attr.stringValue = value.replacingOccurrences(of: "currentcolor", with: colour, options: .caseInsensitive)
            }
        }
        for child in element.children ?? [] {
            if let el = child as? XMLElement { replaceCurrentColor(el, with: colour) }
        }
    }

    // MARK: Clips

    private func needsRoundedClip(_ e: Element, box: CGRect, radii: CSSRadii) -> Bool {
        let corners = [
            CGRect(x: box.minX, y: box.minY, width: radii.topLeft.width, height: radii.topLeft.height),
            CGRect(x: box.maxX - radii.topRight.width, y: box.minY, width: radii.topRight.width, height: radii.topRight.height),
            CGRect(x: box.maxX - radii.bottomRight.width, y: box.maxY - radii.bottomRight.height, width: radii.bottomRight.width, height: radii.bottomRight.height),
            CGRect(x: box.minX, y: box.maxY - radii.bottomLeft.height, width: radii.bottomLeft.width, height: radii.bottomLeft.height),
        ].filter { $0.width > 0 && $0.height > 0 }
        func check(_ el: Element) -> Bool {
            for node in el.k {
                guard case .element(let child) = node else { continue }
                if child.opacity <= 0 { continue }
                let paints = child.hasOwnPaint || Self.replaced.contains(child.tag) || child.tag == "svg" || child.xf == true
                if paints {
                    let r = child.rect
                    if !box.insetBy(dx: -0.5, dy: -0.5).contains(r) { return true }
                    if corners.contains(where: { $0.intersection(r).width > 0.5 && $0.intersection(r).height > 0.5 }) { return true }
                }
                if check(child) { return true }
            }
            return false
        }
        return check(e)
    }

    private func clipPath(_ box: CGRect, radii: CSSRadii) -> String {
        clips += 1
        let id = "cv-c\(clips)"
        let shape: String
        if radii.isUniform {
            shape = "<rect\(rectAttributes(box)) rx=\"\(n(radii.topLeft.width))\" ry=\"\(n(radii.topLeft.height))\"/>"
        } else {
            shape = "<path d=\"\(roundedPath(box, radii))\"/>"
        }
        defs.append("<clipPath id=\"\(id)\">\(shape)</clipPath>")
        return id
    }

    private func containsText(_ e: Element) -> Bool {
        e.k.contains { node in
            switch node {
            case .text: true
            case .element(let child): containsText(child)
            }
        }
    }

    // MARK: Geometry

    /// A box as a rect, a rect with equal corners, or a path, cut to the context's clip.
    private func boxShape(name: String, box: CGRect, radii: CSSRadii, attributes: String, ctx: Context) -> SVGLayer? {
        guard let visible = visibleRect(box, ctx) else { return nil }
        // A plain fill over about the whole canvas is a backdrop, not something drawn: a section
        // whose media collapsed is just that.
        let canvas = CGRect(x: 0, y: 0, width: layout.width, height: layout.height)
        let covered = visible.intersection(canvas)
        let backdrop = !attributes.contains("url(#") && !attributes.contains("stroke=")
            && !covered.isNull && covered.width * covered.height >= 0.9 * canvas.width * canvas.height
        if !backdrop { shapes += 1 }
        let id = names.unique(name)
        // A square clip that cuts the box drops its corners.
        let corners = visible == box ? radii : .zero
        if corners.isZero {
            return .shape(id: id, tag: "rect", attributes: rectAttributes(visible) + attributes)
        }
        if corners.isUniform {
            var geometry = rectAttributes(visible) + " rx=\"\(n(corners.topLeft.width))\""
            if abs(corners.topLeft.height - corners.topLeft.width) > 0.01 { geometry += " ry=\"\(n(corners.topLeft.height))\"" }
            return .shape(id: id, tag: "rect", attributes: geometry + attributes)
        }
        return .shape(id: id, tag: "path", attributes: " d=\"\(roundedPath(visible, corners))\"" + attributes)
    }

    private func roundedPath(_ b: CGRect, _ r: CSSRadii) -> String {
        var d = "M\(n(b.minX + r.topLeft.width)),\(n(b.minY))"
        d += " H\(n(b.maxX - r.topRight.width))"
        if r.topRight.width > 0 && r.topRight.height > 0 {
            d += " A\(n(r.topRight.width)),\(n(r.topRight.height)) 0 0 1 \(n(b.maxX)),\(n(b.minY + r.topRight.height))"
        }
        d += " V\(n(b.maxY - r.bottomRight.height))"
        if r.bottomRight.width > 0 && r.bottomRight.height > 0 {
            d += " A\(n(r.bottomRight.width)),\(n(r.bottomRight.height)) 0 0 1 \(n(b.maxX - r.bottomRight.width)),\(n(b.maxY))"
        }
        d += " H\(n(b.minX + r.bottomLeft.width))"
        if r.bottomLeft.width > 0 && r.bottomLeft.height > 0 {
            d += " A\(n(r.bottomLeft.width)),\(n(r.bottomLeft.height)) 0 0 1 \(n(b.minX)),\(n(b.maxY - r.bottomLeft.height))"
        }
        d += " V\(n(b.minY + r.topLeft.height))"
        if r.topLeft.width > 0 && r.topLeft.height > 0 {
            d += " A\(n(r.topLeft.width)),\(n(r.topLeft.height)) 0 0 1 \(n(b.minX + r.topLeft.width)),\(n(b.minY))"
        }
        return d + " Z"
    }

    /// The box cut to the clip, or nil when nothing of it shows or it is under half a pixel.
    private func visibleRect(_ box: CGRect, _ ctx: Context) -> CGRect? {
        var rect = box
        if let clip = ctx.clip {
            rect = rect.intersection(clip)
            if rect.isNull { return nil }
        }
        guard rect.width >= 0.5, rect.height >= 0.5 else { return nil }
        return rect
    }

    private func intersect(_ clip: CGRect?, _ box: CGRect) -> CGRect {
        guard let clip else { return box }
        let r = clip.intersection(box)
        return r.isNull ? .zero : r
    }

    private func paddingBox(_ e: Element) -> CGRect { inset(e.rect, e.borderWidths) }

    private func innerRadii(_ e: Element) -> CSSRadii {
        let b = e.borderWidths
        return CSSRadii.of(e, size: e.rect.size).inset(top: b[0], right: b[1], bottom: b[2], left: b[3])
    }

    private func inset(_ rect: CGRect, _ by: [Double]) -> CGRect {
        guard by.count == 4 else { return rect }
        return CGRect(x: rect.minX + by[3], y: rect.minY + by[0], width: max(0, rect.width - by[1] - by[3]), height: max(0, rect.height - by[0] - by[2]))
    }

    private func rectAttributes(_ r: CGRect) -> String {
        var out = ""
        if r.minX != 0 { out += " x=\"\(n(r.minX))\"" }
        if r.minY != 0 { out += " y=\"\(n(r.minY))\"" }
        return out + " width=\"\(n(r.width))\" height=\"\(n(r.height))\""
    }

    private func n(_ value: Double) -> String { SVGNumber.format(value) }

    /// Four decimals, for offsets and scales.
    private func n4(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let rounded = (value * 10000).rounded() / 10000
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var text = String(format: "%.4f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }
}
