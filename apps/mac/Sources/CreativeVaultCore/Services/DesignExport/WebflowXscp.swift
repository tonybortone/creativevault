import CoreGraphics
import Foundation

/// Webflow's own clipboard data (`@webflow/XscpData`), built from the same walk as the layered
/// SVG. The Webflow Designer turns it into real elements: blocks, headings, text, links and
/// images, each with one generated class.
///
/// Styles are the flattened computed values at the desktop breakpoint, so a paste looks like
/// the save without media queries, states or interactions. Images stay links to the website
/// they came from. Links keep only web, mail and phone addresses. Only `aria-*` and `role`
/// attributes go across, never `data-*`. An inline SVG becomes an embed only after the
/// sanitiser cleaned it. The output is checked by `validate` before it is returned.
public enum WebflowXscp {
    public static let type = "@webflow/XscpData"
    /// Element nodes in one copy. Past this the copy is cut and `truncated` is set.
    public static let maxElements = 3000
    /// Webflow's limit for one embed, in characters.
    public static let embedLimit = 50_000
    /// The largest `data:` image kept as an image source.
    public static let dataImageLimit = 600 * 1024

    public struct Result: Sendable, Equatable {
        public var json: String
        /// The walk or the element limit cut the copy: only the first part is there.
        public var truncated: Bool
        /// What could not go across, such as an image without a web address.
        public var dropped: [String]
    }

    /// The copy for a save's layout. `background` is the colour of the page the part came
    /// from; without it the layout's own backdrop, else white. Throws `invalidOutput` when the
    /// result fails `validate`, which is always a bug.
    public static func make(_ layout: DesignLayout, saveID: String, title: String, background: RGBA?,
                            newID: () -> String = { UUID().uuidString.lowercased() }) throws -> Result {
        let page = background ?? CropSources.pageBackground(layout)
        return try withoutActuallyEscaping(newID) { newID in
            let builder = XscpBuilder(layout: layout, saveID: saveID, title: title, page: page, newID: newID)
            builder.build()
            let json = try envelope(nodes: builder.nodes, styles: builder.styles).encoded()
            guard validate(Data(json.utf8)).isEmpty else { throw DesignExportError.invalidOutput }
            return Result(json: json, truncated: layout.truncated || builder.truncated, dropped: builder.dropped)
        }
    }

    /// The copy for an icon: a block holding one embed with the icon's SVG. The SVG is cleaned
    /// again as nested markup, so no `<style>` element reaches the site, where it would style
    /// every page. Nil when nothing is left or it is over the embed limit.
    public static func icon(svg: String, saveID: String, title: String,
                            newID: () -> String = { UUID().uuidString.lowercased() }) throws -> Result? {
        guard let first = SVGSanitizer.clean(svg, mode: .nested, limit: SVGSanitizer.iconLimit),
              let document = try? SafeXML.parse(first), let root = document.rootElement() else { return nil }
        root.removeAttribute(forName: "id")
        XscpBuilder.removeDataAttributes(root)
        XscpBuilder.prefixIDs(root, prefix: XscpBuilder.classPrefix(saveID: saveID) + "e1-")
        guard let markup = SVGSanitizer.clean(root.xmlString(options: [.nodeCompactEmptyElement]), mode: .nested, limit: SVGSanitizer.iconLimit),
              markup.utf16.count <= embedLimit else { return nil }
        let rootID = newID()
        let embedID = newID()
        var embedData = XscpBuilder.boilerplate(id: "", xattr: [])
        embedData["insideRTE"] = false
        embedData["embed"] = XscpBuilder.embedData(markup, iframe: false)
        var blockData = XscpBuilder.boilerplate(id: "", xattr: [])
        blockData["tag"] = "div"
        blockData["text"] = false
        let nodes: [WebflowJSON] = [
            .object(["_id": .string(rootID), "type": "Block", "tag": "div", "classes": [], "children": [.string(embedID)], "data": .object(blockData)]),
            .object(["_id": .string(embedID), "type": "HtmlEmbed", "tag": "div", "classes": [], "children": [], "v": .string(markup), "data": .object(embedData)]),
        ]
        let json = try envelope(nodes: nodes, styles: []).encoded()
        guard validate(Data(json.utf8)).isEmpty else { throw DesignExportError.invalidOutput }
        return Result(json: json, truncated: false, dropped: [])
    }

    static func envelope(nodes: [WebflowJSON], styles: [WebflowJSON]) -> WebflowJSON {
        [
            "type": .string(type),
            "payload": [
                "nodes": .array(nodes),
                "styles": .array(styles),
                "assets": [],
                "ix1": [],
                "ix2": ["interactions": [], "events": [], "actionLists": []],
            ],
            // The counters of a recent Designer copy, all zero: nothing here is bound to a site.
            "meta": [
                "unlinkedSymbolCount": .int(0), "droppedLinks": .int(0), "dynBindRemovedCount": .int(0),
                "dynListBindRemovedCount": .int(0), "paginationRemovedCount": .int(0),
                "universalBindingsRemovedCount": .int(0), "codeComponentsRemovedCount": .int(0),
            ],
        ]
    }
}

// MARK: Addresses

extension WebflowXscp {
    /// Link addresses that may go across: web, mail, phone and in page anchors.
    public static func allowedHref(_ value: String) -> Bool {
        let v = SVGSanitizer.squeeze(value).lowercased()
        return v.hasPrefix("#") || v.hasPrefix("https://") || v.hasPrefix("http://") || v.hasPrefix("mailto:") || v.hasPrefix("tel:")
    }

    /// Image sources that may go across: a web address, or a PNG, JPEG, GIF or WebP data
    /// address under 600 KB.
    public static func allowedImage(_ value: String) -> Bool {
        let v = SVGSanitizer.squeeze(value)
        let lower = v.lowercased()
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") {
            return URL(string: v)?.host?.isEmpty == false
        }
        return v.utf8.count <= dataImageLimit
            && v.range(of: #"^data:image/(png|jpeg|gif|webp);base64,[A-Za-z0-9+/=]+$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func httpsAddress(_ value: String?) -> String? {
        guard let value else { return nil }
        let v = SVGSanitizer.squeeze(value)
        guard v.lowercased().hasPrefix("https://"), let url = URL(string: v), url.host?.isEmpty == false else { return nil }
        return v
    }
}

// MARK: Builder

/// Walks a layout once and collects the nodes and classes of one copy.
final class XscpBuilder {
    typealias Element = DesignLayout.Element
    typealias Node = DesignLayout.Node
    typealias JSON = WebflowJSON

    /// How an element's class is sized.
    enum Role { case normal, image, embed, placeholder, button, dom }

    struct Kid {
        var node: Node
        var parent: Element
    }

    enum Group {
        case block(Element)
        case run([Kid])
    }

    /// The edges of one inline item, for the space between two of them.
    struct Edge {
        var first: CGRect
        var last: CGRect
        var leadSpace: Bool
        var trailSpace: Bool
        var fontSize: Double
        var marginLeft: Double
        var marginRight: Double
        var isBreak: Bool
    }

    static let maxDepth = 200
    static let zeroWidthSpace = "\u{200B}"
    static let placeholderColour = "#d9d9d9"

    static let skipped: Set<String> = ["source", "track", "wbr", "param", "area", "map", "noscript", "template", "script", "style", "link", "meta", "title", "base", "head"]
    static let inlineTags: Set<String> = ["a", "span", "strong", "b", "em", "i", "code", "br", "small", "sup", "sub", "mark", "u", "s", "del",
                                          "ins", "abbr", "time", "cite", "q", "kbd", "samp", "var", "dfn", "bdi", "bdo", "data", "font", "big", "tt"]
    static let semanticBlocks: Set<String> = ["section", "header", "footer", "nav", "main", "article", "aside"]
    static let replacedTags: Set<String> = ["img", "video", "iframe", "svg", "embed", "input", "select", "textarea"]
    static let dropTags: Set<String> = ["canvas", "object", "embed", "audio"]
    static let handled: Set<String> = Set(["display", "overflow-x", "overflow-y", "box-sizing", "-webkit-text-fill-color"] + CSSTable.inherited)
    static let rootDropped: Set<String> = ["position", "top", "right", "bottom", "left", "z-index", "float"]
    static let renamed = ["row-gap": "grid-row-gap", "column-gap": "grid-column-gap"]
    static let offsets: Set<String> = ["top", "right", "bottom", "left"]

    let layout: DesignLayout
    let prefix: String
    let title: String
    let page: RGBA
    let newID: () -> String

    var nodes: [JSON] = []
    var styles: [JSON] = []
    var dropped: [String] = []
    var truncated = false
    private var elementCount = 0
    private var styleIDs: [String: String] = [:]
    private var classNames: Set<String> = []
    private var htmlIDs: Set<String> = []
    private var embeds = 0

    init(layout: DesignLayout, saveID: String, title: String, page: RGBA, newID: @escaping () -> String) {
        self.layout = layout
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.page = page
        self.newID = newID
        prefix = Self.classPrefix(saveID: saveID)
    }

    /// `cv-` and the last four letters or digits of the save id: the start of every class and
    /// embed id of one copy, so a paste never meets the site's own names.
    static func classPrefix(saveID: String) -> String {
        let tail = String(saveID.lowercased().unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.suffix(4))
        return "cv-\(tail.isEmpty ? "save" : tail)-"
    }

    func build() {
        if element(layout.root, inherit: nil, parent: nil, isRoot: true, inList: false, depth: 0) == nil {
            // Nothing of the root could go across: an empty block still makes a valid copy.
            nodes.removeAll()
            styles.removeAll()
            var data = Self.boilerplate(id: "", xattr: [])
            data["tag"] = "div"
            data["text"] = false
            nodes = [.object(["_id": .string(newID()), "type": "Block", "tag": "div", "classes": [], "children": [], "data": .object(data)])]
        }
    }

    // MARK: Nodes

    /// Reserves the next node slot, or nil past the element limit. A parent is reserved before
    /// its children, so the list stays in document order with parents first.
    private func reserve() -> Int? {
        guard elementCount < WebflowXscp.maxElements else {
            truncated = true
            return nil
        }
        elementCount += 1
        nodes.append(.null)
        return nodes.count - 1
    }

    private func textNode(_ value: String) -> String {
        let id = newID()
        nodes.append(["_id": .string(id), "text": true, "v": .string(value)])
        return id
    }

    private func put(_ index: Int, id: String, type: String, tag: String, classes: [String], children: [String], data: [String: JSON], v: String? = nil) {
        var node: [String: JSON] = [
            "_id": .string(id), "type": .string(type), "tag": .string(tag),
            "classes": .array(classes.map { .string($0) }), "children": .array(children.map { .string($0) }), "data": .object(data),
        ]
        if let v { node["v"] = .string(v) }
        nodes[index] = .object(node)
    }

    static func boilerplate(id: String, xattr: [JSON]) -> [String: JSON] {
        [
            "attr": ["id": .string(id)],
            "xattr": .array(xattr),
            "displayName": "",
            "devlink": ["runtimeProps": [:], "slot": ""],
            "search": ["exclude": false],
            "visibility": ["conditions": []],
        ]
    }

    static func embedData(_ html: String, iframe: Bool) -> JSON {
        ["type": "html", "meta": ["html": .string(html), "div": false, "script": false, "compilable": false, "iframe": .bool(iframe)]]
    }

    /// The node data every element carries: its id when it is safe and unique, and only its
    /// `aria-*` and `role` attributes.
    private func data(_ e: Element, role extraRole: String? = nil) -> [String: JSON] {
        var xattr: [JSON] = []
        var hasRole = false
        for (name, value) in e.a.sorted(by: { $0.key < $1.key }) {
            let lower = name.lowercased()
            guard lower == "role" || lower.range(of: #"^aria-[a-z]+(-[a-z]+)*$"#, options: .regularExpression) != nil else { continue }
            if lower == "role" { hasRole = true }
            xattr.append(["name": .string(lower), "value": .string(SafeXML.stripInvalid(value))])
        }
        if let extraRole, !hasRole { xattr.append(["name": "role", "value": .string(extraRole)]) }
        return Self.boilerplate(id: htmlID(e.id), xattr: xattr)
    }

    private func htmlID(_ raw: String) -> String {
        let id = raw.trimmingCharacters(in: .whitespaces)
        guard id.range(of: #"^[A-Za-z][A-Za-z0-9_-]{0,63}$"#, options: .regularExpression) != nil, !htmlIDs.contains(id) else { return "" }
        htmlIDs.insert(id)
        return id
    }

    private func linkData(_ e: Element, url: String, button: Bool, block: Bool, role: String? = nil) -> [String: JSON] {
        var d = data(e, role: role)
        d["button"] = .bool(button)
        d["block"] = .string(block ? "block" : "")
        d["link"] = ["mode": "external", "url": .string(url)]
        d["eventIds"] = []
        return d
    }

    private func href(_ e: Element) -> String {
        guard let raw = e.a["href"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty, WebflowXscp.allowedHref(raw) else { return "#" }
        return SafeXML.stripInvalid(raw)
    }

    // MARK: Elements

    /// One element and everything inside it. Returns its node id, or nil when it was dropped.
    @discardableResult
    func element(_ e: Element, inherit: Element?, parent: Element?, isRoot: Bool, inList: Bool, depth: Int) -> String? {
        guard depth < Self.maxDepth else {
            truncated = true
            return nil
        }
        var name = isRoot && e.tag == "body" ? "Page" : LayerNames.base(for: e)
        // A root with nothing better to go by is named after the save.
        if isRoot, name == "Group", !title.isEmpty { name = title }
        switch e.tag {
        case "img":
            return image(e, name: name, inherit: inherit, parent: parent, isRoot: isRoot)
        case "svg":
            guard let markup = svgMarkup(e) else {
                dropped.append("Icon: \(name)")
                return nil
            }
            return embed(e, html: markup, name: name, inherit: inherit, parent: parent, isRoot: isRoot, iframe: false)
        case "video":
            guard let src = WebflowXscp.httpsAddress(e.a["src"]) else {
                dropped.append("Video: \(name)")
                return nil
            }
            var html = "<video src=\"\(SafeXML.escapeAttribute(src))\""
            if let poster = WebflowXscp.httpsAddress(e.a["poster"]) { html += " poster=\"\(SafeXML.escapeAttribute(poster))\"" }
            html += " controls muted playsinline></video>"
            return embed(e, html: html, name: name, inherit: inherit, parent: parent, isRoot: isRoot, iframe: false)
        case "iframe":
            guard let src = WebflowXscp.httpsAddress(e.a["src"]) else {
                dropped.append("Frame: \(name)")
                return nil
            }
            var html = "<iframe src=\"\(SafeXML.escapeAttribute(src))\""
            for size in ["width", "height"] {
                if let value = e.a[size], value.range(of: #"^[0-9]{1,5}$"#, options: .regularExpression) != nil { html += " \(size)=\"\(value)\"" }
            }
            if let title = e.a["title"]?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                html += " title=\"\(SafeXML.escapeAttribute(String(title.prefix(200))))\""
            }
            html += " loading=\"lazy\"></iframe>"
            return embed(e, html: html, name: name, inherit: inherit, parent: parent, isRoot: isRoot, iframe: true)
        case _ where Self.dropTags.contains(e.tag):
            dropped.append("Media: \(name)")
            return nil
        case "input" where ["submit", "button", "reset"].contains(e.a["type"]?.lowercased() ?? ""):
            guard let index = reserve() else { return nil }
            let id = newID()
            let label = [e.a["aria-label"], e.a["title"]].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
            let text = textNode(label.map(SafeXML.stripInvalid) ?? Self.zeroWidthSpace)
            let classes = classList(e, name: name, outputTag: "a", role: .button, inherit: inherit, parent: parent, isRoot: isRoot)
            put(index, id: id, type: "Link", tag: "a", classes: classes, children: [text], data: linkData(e, url: "#", button: true, block: false, role: "button"))
            return id
        case "input", "textarea", "select":
            guard let index = reserve() else { return nil }
            let id = newID()
            var d = data(e)
            d["tag"] = .string(e.tag)
            d["attributes"] = .array(domAttributes(e))
            let classes = classList(e, name: name, outputTag: e.tag, role: .dom, inherit: inherit, parent: parent, isRoot: isRoot)
            put(index, id: id, type: "DOM", tag: "div", classes: classes, children: [], data: d)
            return id
        case "br":
            return nil
        default:
            return container(e, name: name, inherit: inherit, parent: parent, isRoot: isRoot, inList: inList, depth: depth)
        }
    }

    private func domAttributes(_ e: Element) -> [JSON] {
        var out: [JSON] = []
        for name in ["type", "placeholder", "title"] {
            guard let value = e.a[name]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty, SVGSanitizer.safeValue(value) else { continue }
            if name == "type", value.range(of: #"^[A-Za-z-]{1,20}$"#, options: .regularExpression) == nil { continue }
            out.append(["name": .string(name), "value": .string(SafeXML.stripInvalid(String(value.prefix(200))))])
        }
        return out
    }

    /// Blocks, headings, paragraphs, links, lists and the like: an element with children.
    private func container(_ e: Element, name: String, inherit: Element?, parent: Element?, isRoot: Bool, inList: Bool, depth: Int) -> String? {
        let groups = groups(e)
        let hasBlock = groups.contains { if case .block = $0 { return true } else { return false } }
        let hasRun = groups.contains { if case .run = $0 { return true } else { return false } }

        var type = "Block"
        var tag = "div"
        var d = data(e)
        var wrapRuns = true
        var emptyText = false
        var childrenInList = false
        var role = Role.normal

        func textBlockRule() {
            d["tag"] = "div"
            d["text"] = .bool(!hasBlock && hasRun)
            wrapRuns = hasBlock
        }

        switch e.tag {
        case "h1", "h2", "h3", "h4", "h5", "h6", "p", "blockquote":
            if hasBlock {
                d["tag"] = "div"
                d["text"] = false
            } else {
                type = e.tag == "p" ? "Paragraph" : e.tag == "blockquote" ? "Blockquote" : "Heading"
                tag = e.tag
                if type == "Heading" { d["tag"] = .string(e.tag) }
                wrapRuns = false
                emptyText = type != "Blockquote"
            }
        case "a":
            type = "Link"
            tag = "a"
            let block = hasBlock || !hasRun
            d = linkData(e, url: href(e), button: false, block: block)
            wrapRuns = block
        case "button":
            type = "Link"
            tag = "a"
            let block = hasBlock || !hasRun
            d = linkData(e, url: "#", button: !block, block: block, role: "button")
            wrapRuns = block
            if !block { role = .button }
        case "ul", "ol":
            let items = !groups.isEmpty && groups.allSatisfy { group in
                if case .block(let child) = group { return child.tag == "li" }
                return false
            }
            if items {
                type = "List"
                tag = e.tag
                d["tag"] = .string(e.tag)
                d["list"] = ["type": "list", "unstyled": false]
                childrenInList = true
            } else {
                d["tag"] = "div"
                d["text"] = false
            }
        case "li" where inList:
            type = "ListItem"
            tag = "li"
            d["list"] = ["type": "item"]
        case "label":
            type = "DOM"
            tag = "div"
            d["tag"] = "label"
            d["attributes"] = []
            wrapRuns = hasBlock
        case _ where Self.semanticBlocks.contains(e.tag):
            tag = e.tag
            d["tag"] = .string(e.tag)
            d["text"] = false
        default:
            textBlockRule()
        }

        guard let index = reserve() else { return nil }
        let id = newID()
        var children: [String] = []
        for group in groups {
            switch group {
            case .block(let child):
                if let childID = element(child, inherit: e, parent: e, isRoot: false, inList: childrenInList, depth: depth + 1) {
                    children.append(childID)
                }
            case .run(let run):
                if wrapRuns {
                    if let wrapper = textBlock(run, inherit: e, depth: depth + 1) { children.append(wrapper) }
                } else {
                    children += inline(run, inherit: e, depth: depth + 1, trim: true)
                }
            }
        }
        if children.isEmpty && emptyText { children.append(textNode(Self.zeroWidthSpace)) }
        let outputTag = type == "DOM" ? "label" : tag
        let classes = classList(e, name: name, outputTag: outputTag, role: role, inherit: inherit, parent: parent, isRoot: isRoot)
        put(index, id: id, type: type, tag: tag, classes: classes, children: children, data: d)
        return id
    }

    /// A run of text and inline elements inside a block that also holds blocks: a text block
    /// of its own, so no text ever sits beside a block.
    private func textBlock(_ run: [Kid], inherit: Element, depth: Int) -> String? {
        guard let index = reserve() else { return nil }
        let id = newID()
        var children = inline(run, inherit: inherit, depth: depth, trim: true)
        if children.isEmpty { children = [textNode(Self.zeroWidthSpace)] }
        var d = Self.boilerplate(id: "", xattr: [])
        d["tag"] = "div"
        d["text"] = true
        put(index, id: id, type: "Block", tag: "div", classes: [], children: children, data: d)
        return id
    }

    /// The nodes of a run of inline content, with a single space where the source had one.
    /// `trim` drops the space at the two ends of a run that fills a whole text element.
    private func inline(_ run: [Kid], inherit: Element, depth: Int, trim: Bool = false) -> [String] {
        guard depth < Self.maxDepth else {
            truncated = true
            return []
        }
        var ids: [String] = []
        var previous: Edge?
        let lastText = run.lastIndex { if case .text = $0.node { return true } else { return false } }
        let firstText = run.firstIndex { if case .text = $0.node { return true } else { return false } }
        for (i, kid) in run.enumerated() {
            switch kid.node {
            case .text(let textRun):
                var value = textValue(textRun, style: kid.parent)
                if trim && i == firstText && i == 0 { value = String(value.drop { $0 == " " }) }
                if trim && i == lastText && i == run.count - 1 {
                    while value.hasSuffix(" ") { value.removeLast() }
                }
                guard !value.isEmpty, let edge = edge(textRun, value: value, style: kid.parent) else { continue }
                if needsSpace(previous, edge) { ids.append(textNode(" ")) }
                ids.append(textNode(value))
                previous = edge
            case .element(let child):
                let edge = edge(child)
                if let edge, needsSpace(previous, edge) { ids.append(textNode(" ")) }
                if let id = inlineElement(child, inherit: inherit, depth: depth) { ids.append(id) }
                if let edge { previous = edge }
            }
        }
        return ids
    }

    private func inlineElement(_ c: Element, inherit: Element, depth: Int) -> String? {
        let type: String, tag: String
        switch c.tag {
        case "a": (type, tag) = ("Link", "a")
        case "strong", "b": (type, tag) = ("Strong", "strong")
        case "em", "i": (type, tag) = ("Emphasized", "em")
        case "code", "kbd", "samp", "tt": (type, tag) = ("InlineCode", "code")
        case "br": (type, tag) = ("LineBreak", "br")
        default: (type, tag) = ("Span", "span")
        }
        guard let index = reserve() else { return nil }
        let id = newID()
        if type == "LineBreak" {
            put(index, id: id, type: type, tag: tag, classes: [], children: [], data: data(c))
            return id
        }
        let d = type == "Link" ? linkData(c, url: href(c), button: false, block: false) : data(c)
        let children = inline(kids(c), inherit: c, depth: depth + 1)
        let classes = classList(c, name: LayerNames.base(for: c), outputTag: tag, role: .normal, inherit: inherit, parent: inherit, isRoot: false)
        put(index, id: id, type: type, tag: tag, classes: classes, children: children, data: d)
        return id
    }

    private func image(_ e: Element, name: String, inherit: Element?, parent: Element?, isRoot: Bool) -> String? {
        guard let index = reserve() else { return nil }
        let id = newID()
        let src = SVGSanitizer.squeeze(e.a["src"] ?? "")
        if WebflowXscp.allowedImage(src) {
            var d = data(e)
            let alt = SafeXML.stripInvalid(e.a["alt"] ?? "")
            d["attr"] = ["id": d["attr"]?["id"] ?? "", "src": .string(src), "alt": .string(alt)]
            let classes = classList(e, name: name, outputTag: "img", role: .image, inherit: inherit, parent: parent, isRoot: isRoot)
            put(index, id: id, type: "Image", tag: "img", classes: classes, children: [], data: d)
        } else {
            // No web address: a grey block of the same size, named after the image.
            dropped.append("Image: \(name)")
            var d = data(e)
            d["tag"] = "div"
            d["text"] = false
            let classes = classList(e, name: name, outputTag: "div", role: .placeholder, inherit: inherit, parent: parent, isRoot: isRoot)
            put(index, id: id, type: "Block", tag: "div", classes: classes, children: [], data: d)
        }
        return id
    }

    private func embed(_ e: Element, html: String, name: String, inherit: Element?, parent: Element?, isRoot: Bool, iframe: Bool) -> String? {
        guard html.utf16.count <= WebflowXscp.embedLimit else {
            dropped.append("\(iframe ? "Frame" : e.tag == "video" ? "Video" : "Icon"): \(name)")
            return nil
        }
        guard let index = reserve() else { return nil }
        let id = newID()
        var d = data(e)
        d["insideRTE"] = false
        d["embed"] = Self.embedData(html, iframe: iframe)
        let classes = classList(e, name: name, outputTag: "div", role: .embed, inherit: inherit, parent: parent, isRoot: isRoot)
        put(index, id: id, type: "HtmlEmbed", tag: "div", classes: classes, children: [], data: d, v: html)
        return id
    }

    /// The inline SVG, cleaned, at the size of its box. Nil when the sanitiser refuses it.
    private func svgMarkup(_ e: Element) -> String? {
        guard let markup = e.svg, let clean = SVGSanitizer.clean(markup, mode: .nested),
              let document = try? SafeXML.parse(clean), let root = document.rootElement() else { return nil }
        let rect = e.rect
        Self.removeDataAttributes(root)
        embeds += 1
        Self.prefixIDs(root, prefix: "\(prefix)e\(embeds)-")
        for attr in ["x", "y", "width", "height"] { root.removeAttribute(forName: attr) }
        if root.attribute(forName: "viewBox") == nil, rect.width > 0, rect.height > 0 {
            root.addAttribute(SVGSanitizer.attribute("viewBox", "0 0 \(SVGNumber.format(rect.width)) \(SVGNumber.format(rect.height))"))
        }
        root.addAttribute(SVGSanitizer.attribute("width", SVGNumber.format(rect.width)))
        root.addAttribute(SVGSanitizer.attribute("height", SVGNumber.format(rect.height)))
        return SVGSanitizer.clean(root.xmlString(options: [.nodeCompactEmptyElement]), mode: .nested)
    }

    /// Gives every id in an embed's markup a prefix of its own, and points each `url(#id)`,
    /// `#id` link and `aria-labelledby` at the new name. A live page is one document, so two
    /// embeds with the same ids would paint with each other's gradients and clips.
    static func prefixIDs(_ root: XMLElement, prefix: String) {
        var map: [String: String] = [:]
        func collect(_ element: XMLElement) {
            if let attr = element.attribute(forName: "id"), let id = attr.stringValue, !id.isEmpty {
                map[id] = prefix + id
                attr.stringValue = prefix + id
            }
            for child in element.children ?? [] { if let el = child as? XMLElement { collect(el) } }
        }
        collect(root)
        guard !map.isEmpty else { return }
        let pattern = try? NSRegularExpression(pattern: #"url\(\s*(["']?)#([^"')\s]+)\1\s*\)"#)
        func rewrite(_ element: XMLElement) {
            for attr in element.attributes ?? [] {
                let name = (attr.name ?? "").lowercased()
                guard name != "id", let value = attr.stringValue else { continue }
                if name == "href" || name.hasSuffix(":href") {
                    if value.hasPrefix("#"), let new = map[String(value.dropFirst())] { attr.stringValue = "#" + new }
                } else if name == "aria-labelledby" || name == "aria-describedby" {
                    attr.stringValue = value.split(separator: " ").map { map[String($0)] ?? String($0) }.joined(separator: " ")
                } else if value.contains("url("), let pattern {
                    var out = value
                    for match in pattern.matches(in: value, range: NSRange(value.startIndex..., in: value)).reversed() {
                        guard let whole = Range(match.range, in: value), let idRange = Range(match.range(at: 2), in: value),
                              let new = map[String(value[idRange])] else { continue }
                        out.replaceSubrange(whole, with: "url(#\(new))")
                    }
                    attr.stringValue = out
                }
            }
            for child in element.children ?? [] { if let el = child as? XMLElement { rewrite(el) } }
        }
        rewrite(root)
    }

    /// Removes every `data-*` attribute, which can carry a site's own ids, from markup for an
    /// embed.
    static func removeDataAttributes(_ element: XMLElement) {
        for attr in element.attributes ?? [] where (attr.name ?? "").lowercased().hasPrefix("data-") {
            element.removeAttribute(forName: attr.name ?? "")
        }
        for child in element.children ?? [] {
            if let el = child as? XMLElement { removeDataAttributes(el) }
        }
    }

    // MARK: Children

    /// The children, with `display: contents` elements replaced by their own children.
    func kids(_ e: Element) -> [Kid] {
        var out: [Kid] = []
        for node in e.k {
            if case .element(let child) = node {
                if Self.skipped.contains(child.tag) { continue }
                if child.display == "contents" {
                    out += kids(child)
                    continue
                }
            }
            out.append(Kid(node: node, parent: e))
        }
        return out
    }

    /// Block children, and runs of inline content between them.
    func groups(_ e: Element) -> [Group] {
        var out: [Group] = []
        var run: [Kid] = []
        func flush() {
            if run.contains(where: hasContent) { out.append(.run(run)) }
            run = []
        }
        for kid in kids(e) {
            switch kid.node {
            case .text:
                run.append(kid)
            case .element(let child):
                if isInlineContent(child) {
                    run.append(kid)
                } else {
                    flush()
                    out.append(.block(child))
                }
            }
        }
        flush()
        return out
    }

    private func hasContent(_ kid: Kid) -> Bool {
        switch kid.node {
        case .text(let run): return run.l.contains { !$0.s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        case .element(let child): return child.tag != "br"
        }
    }

    /// True for text level elements laid out inline that hold only inline content. They go
    /// into text as spans, bold, italic, code, line breaks and text links.
    func isInlineContent(_ c: Element) -> Bool {
        guard Self.inlineTags.contains(c.tag) else { return false }
        if c.tag == "br" { return true }
        guard c.display.hasPrefix("inline") else { return false }
        let position = c.style("position")
        if position == "absolute" || position == "fixed" { return false }
        if c.style("float") != "none" { return false }
        return kids(c).allSatisfy { kid in
            if case .element(let child) = kid.node { return isInlineContent(child) }
            return true
        }
    }

    private func textValue(_ run: DesignLayout.TextRun, style: Element) -> String {
        let preserve = ["pre", "pre-wrap", "break-spaces"].contains(style.style("white-space"))
        var value = run.l.map(\.s).joined(separator: preserve ? "\n" : " ")
        if !preserve {
            if run.lead { value = " " + value }
            if run.trail { value += " " }
        }
        return SafeXML.stripInvalid(value)
    }

    // MARK: Spaces between inline items

    private func edge(_ run: DesignLayout.TextRun, value: String, style: Element) -> Edge? {
        guard let first = run.l.first, let last = run.l.last else { return nil }
        return Edge(first: first.rect, last: last.rect, leadSpace: value.first?.isWhitespace == true, trailSpace: value.last?.isWhitespace == true,
                    fontSize: CSSLength.px(style.style("font-size")) ?? 16, marginLeft: 0, marginRight: 0, isBreak: false)
    }

    private func edge(_ e: Element) -> Edge? {
        let fontSize = CSSLength.px(e.style("font-size")) ?? 16
        let margins = (CSSLength.px(e.style("margin-left")) ?? 0, CSSLength.px(e.style("margin-right")) ?? 0)
        if e.tag == "br" {
            return Edge(first: e.rect, last: e.rect, leadSpace: false, trailSpace: false, fontSize: fontSize, marginLeft: 0, marginRight: 0, isBreak: true)
        }
        let runs = textRuns(e)
        var first: CGRect, last: CGRect
        if let fragments = e.fr, let a = fragments.first, let b = fragments.last {
            (first, last) = (DesignLayout.rect(a), DesignLayout.rect(b))
        } else if let a = runs.first?.l.first?.rect, let b = runs.last?.l.last?.rect {
            // Without fragments, the text lines, widened to the box by its padding and border.
            let p = e.paddings, w = e.borderWidths
            first = CGRect(x: a.minX - p[3] - w[3], y: a.minY, width: a.width + p[3] + w[3], height: a.height)
            last = CGRect(x: b.minX, y: b.minY, width: b.width + p[1] + w[1], height: b.height)
        } else {
            (first, last) = (e.rect, e.rect)
        }
        return Edge(first: first, last: last, leadSpace: runs.first?.lead ?? false, trailSpace: runs.last?.trail ?? false,
                    fontSize: fontSize, marginLeft: margins.0, marginRight: margins.1, isBreak: false)
    }

    private func textRuns(_ e: Element) -> [DesignLayout.TextRun] {
        e.k.flatMap { node -> [DesignLayout.TextRun] in
            switch node {
            case .text(let run): return [run]
            case .element(let child): return textRuns(child)
            }
        }
    }

    /// The walk drops whitespace between two inline items, so a space is put back when they
    /// sit apart on one line by more than a sliver, or when the second starts on a later line.
    private func needsSpace(_ previous: Edge?, _ next: Edge) -> Bool {
        guard let previous else { return false }
        if previous.isBreak || next.isBreak || previous.trailSpace || next.leadSpace { return false }
        let sameLine = abs(previous.last.midY - next.first.midY) < max(previous.last.height, next.first.height) / 2
        if !sameLine { return next.first.minY > previous.last.midY }
        let gap = next.first.minX - previous.last.maxX - previous.marginRight - next.marginLeft
        return gap >= max(1.5, 0.15 * min(previous.fontSize, next.fontSize))
    }

    // MARK: Classes

    private func classList(_ e: Element, name: String, outputTag: String, role: Role, inherit: Element?, parent: Element?, isRoot: Bool) -> [String] {
        let declarations = styleLess(e, name: name, outputTag: outputTag, role: role, inherit: inherit, parent: parent, isRoot: isRoot)
        guard !declarations.isEmpty else { return [] }
        let less = declarations.map { "\($0.0): \($0.1);" }.joined(separator: " ")
        if let id = styleIDs[less] { return [id] }
        let id = newID()
        styleIDs[less] = id
        styles.append([
            "_id": .string(id), "fake": false, "type": "class", "name": .string(className(name)), "namespace": "", "comb": "",
            "styleLess": .string(less), "variants": [:], "children": [], "origin": .null, "selector": .null,
        ])
        return [id]
    }

    /// `cv-<last four of the save id>-<slug>`, with `-2`, `-3` for repeats, so a paste never
    /// takes a class the site already has.
    private func className(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
        var slug = ""
        for scalar in folded.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                slug.unicodeScalars.append(scalar)
            } else if !slug.isEmpty, !slug.hasSuffix("-") {
                slug += "-"
            }
        }
        slug = String(slug.prefix(30))
        while slug.hasSuffix("-") { slug.removeLast() }
        if slug.isEmpty { slug = "group" }
        var candidate = prefix + slug
        var n = 2
        while classNames.contains(candidate) {
            candidate = "\(prefix)\(slug)-\(n)"
            n += 1
        }
        classNames.insert(candidate)
        return candidate
    }

    /// Ordered declarations, the last value of a property winning.
    struct Declarations {
        private(set) var order: [String] = []
        private var values: [String: String] = [:]

        mutating func set(_ prop: String, _ value: String) {
            if values[prop] == nil { order.append(prop) }
            values[prop] = value
        }

        subscript(prop: String) -> String? { values[prop] }
        var isEmpty: Bool { order.isEmpty }
        var pairs: [(String, String)] { order.map { ($0, values[$0]!) } }
    }

    /// The class's declarations: longhands, computed values, desktop only.
    func styleLess(_ e: Element, name: String, outputTag: String, role: Role, inherit: Element?, parent: Element?, isRoot: Bool) -> [(String, String)] {
        var out = Declarations()
        func set(_ prop: String, _ value: String) {
            var clean = Self.lengths(in: Self.colours(in: value))
            if prop == "font-family" { clean = Self.fontFamily(clean) }
            if Self.safe(clean) { out.set(prop, clean) }
        }
        let position = e.style("position")
        let absolute = !isRoot && (position == "absolute" || position == "fixed")
        let sides = ["top", "right", "bottom", "left"]
        let drawn = sides.map { side -> Bool in
            let style = e.style("border-\(side)-style")
            return style != "none" && style != "hidden"
        }

        // Every collected property that is not at its initial value.
        for prop in CSSTable.properties {
            if Self.handled.contains(prop) { continue }
            if isRoot && Self.rootDropped.contains(prop) { continue }
            if absolute && Self.offsets.contains(prop) { continue }
            if prop.hasPrefix("border-"), let side = sides.firstIndex(where: { prop.hasPrefix("border-\($0)-") }), !prop.hasSuffix("-radius"), !drawn[side] { continue }
            guard let raw = e.s[prop], raw != CSSTable.initial[prop] else { continue }
            // Flex and grid items compute their minimum size as auto, which is also their default.
            if (prop == "min-width" || prop == "min-height") && raw == "auto" { continue }
            var value = raw
            switch prop {
            case "transform":
                if isRoot && Self.isTranslation(raw) { continue }
            case "background-image":
                let layers = CSSBackground.layers(raw)
                if layers.isEmpty { continue }
                guard layers.allSatisfy(Self.isGradient) else {
                    dropped.append("Background image: \(name)")
                    continue
                }
            case "grid-template-columns":
                value = Self.gridColumns(raw)
            default:
                break
            }
            set(Self.renamed[prop] ?? prop, value)
        }

        // Webflow draws every box as border-box, so a content-box size grows by its padding
        // and border.
        if e.style("box-sizing") != "border-box" {
            let p = e.paddings, b = e.borderWidths
            for (prop, extra) in [("max-width", p[1] + p[3] + b[1] + b[3]), ("min-width", p[1] + p[3] + b[1] + b[3]),
                                  ("max-height", p[0] + p[2] + b[0] + b[2]), ("min-height", p[0] + p[2] + b[0] + b[2])] where extra > 0 {
                if let value = out[prop], value.hasSuffix("px"), let n = CSSLength.px(value) { set(prop, Self.px(n + extra)) }
            }
        }

        // Display, against what the output element shows on its own.
        let display = e.display
        switch role {
        case .embed, .placeholder:
            set("display", display == "inline" ? "inline-block" : display)
        case .image:
            set("display", display)
        default:
            if display != Self.defaultDisplay(outputTag) { set("display", display) }
        }

        let overflowX = e.style("overflow-x"), overflowY = e.style("overflow-y")
        if overflowX == overflowY {
            if overflowX != "visible" { set("overflow", overflowX) }
        } else {
            set("overflow-x", overflowX)
            set("overflow-y", overflowY)
        }

        // Inherited text styles: all of them on the root, since Webflow's body differs; else
        // where they differ from the parent.
        for prop in CSSTable.inherited {
            let value = e.style(prop)
            if isRoot || inherit == nil || value != inherit?.style(prop) { set(prop, value) }
        }
        let fill = e.style("-webkit-text-fill-color")
        if !Self.sameColour(fill, e.style("color")) {
            set("-webkit-text-fill-color", fill)
        } else if let inherit, !Self.sameColour(inherit.style("-webkit-text-fill-color"), inherit.style("color")) {
            set("-webkit-text-fill-color", "currentcolor")
        }

        // Properties Webflow's own element styles would otherwise change.
        for prop in Self.forced(outputTag, role: role) where out[prop] == nil {
            set(prop, e.style(prop))
        }

        // Sizes: only where the boxes need them.
        let rect = e.rect
        let replaced = role == .image || role == .embed || role == .placeholder || role == .dom || Self.replacedTags.contains(e.tag)
        let sized = replaced || absolute || (!isRoot && !display.hasPrefix("inline") && !hasInFlowContent(e))
        if sized && !(role == .image && Self.collapsed(e)) {
            set("width", Self.px(rect.width))
            set("height", Self.px(rect.height))
        }
        if absolute {
            // WebKit resolves every offset of a positioned box to pixels, so the side it is
            // pinned to is taken as the nearer one.
            func pick(_ a: String, _ b: String) -> (String, String)? {
                let x = e.style(a), y = e.style(b)
                switch (CSSLength.px(x), CSSLength.px(y)) {
                case let (p?, q?): return q < p ? (b, y) : (a, x)
                case (_?, nil): return (a, x)
                case (nil, _?): return (b, y)
                default: return x != "auto" ? (a, x) : y != "auto" ? (b, y) : nil
                }
            }
            if let (prop, value) = pick("left", "right") { set(prop, value) }
            if let (prop, value) = pick("top", "bottom") { set(prop, value) }
        }
        if !sized, !isRoot, let parent, isInNormalFlow(e), ["block", "flow-root", "list-item"].contains(parent.display) {
            let p = parent.paddings, b = parent.borderWidths
            let content = parent.rect.width - p[1] - p[3] - b[1] - b[3]
            if rect.width < content - 1 {
                if out["max-width"] == nil { set("max-width", Self.px(rect.width)) }
                let left = CSSLength.px(e.style("margin-left")) ?? 0, right = CSSLength.px(e.style("margin-right")) ?? 0
                if abs(left - right) < 0.5, left > 0.5 {
                    set("margin-left", "auto")
                    set("margin-right", "auto")
                }
            }
        }
        if role == .placeholder { set("background-color", Self.placeholderColour) }

        if isRoot {
            if e.backgroundColour == nil && role != .placeholder { set("background-color", Self.css(page)) }
            let viewport = layout.viewport.first ?? 0
            if e.tag != "body", out["max-width"] == nil, layout.width > 0, viewport > 0, layout.width < viewport - 1 {
                set("max-width", Self.px(layout.width))
            }
        }
        return out.pairs
    }

    /// True for a picture the offscreen render could not load and that had no size of its own:
    /// its box is only its alt text, one line high. Webflow then shows it at its own size.
    static func collapsed(_ e: Element) -> Bool {
        guard e.a["width"] == nil, e.a["height"] == nil, e.style("object-fit") == "fill" else { return false }
        let fontSize = CSSLength.px(e.style("font-size")) ?? 16
        return e.rect.height <= 1.5 * fontSize
    }

    private func hasInFlowContent(_ e: Element) -> Bool {
        kids(e).contains { kid in
            switch kid.node {
            case .text(let run): return run.l.contains { !$0.s.isEmpty }
            case .element(let child):
                let position = child.style("position")
                return position != "absolute" && position != "fixed"
            }
        }
    }

    private func isInNormalFlow(_ e: Element) -> Bool {
        let position = e.style("position")
        return (position == "static" || position == "relative" || position == "sticky")
            && e.style("float") == "none" && !e.display.hasPrefix("inline") && e.display != "none"
    }

    static func forced(_ tag: String, role: Role) -> [String] {
        let text = ["margin-top", "margin-bottom", "font-size", "line-height", "font-weight"]
        if role == .button {
            return text + ["color", "text-decoration-line", "display", "background-color", "padding-top", "padding-right", "padding-bottom", "padding-left"]
        }
        switch tag {
        case "h1", "h2", "h3", "h4", "h5", "h6", "p", "li", "figure": return text
        case "ul", "ol": return text + ["padding-left"]
        case "blockquote":
            return text + ["padding-top", "padding-right", "padding-bottom", "padding-left", "border-left-width", "border-left-style", "border-left-color"]
        case "a": return text + ["color", "text-decoration-line"]
        case "label": return ["display", "margin-bottom", "font-weight"]
        default: return []
        }
    }

    static func defaultDisplay(_ tag: String) -> String {
        switch tag {
        case "li": return "list-item"
        case "button", "input", "select", "textarea": return "inline-block"
        case _ where inlineTags.contains(tag): return "inline"
        case "img", "svg", "video", "iframe", "canvas", "embed", "object", "audio", "label": return "inline"
        default: return "block"
        }
    }

    // MARK: Values

    static func px(_ value: Double) -> String { SVGNumber.format(value) + "px" }

    static func css(_ colour: RGBA) -> String { colour.isOpaque ? colour.hex.lowercased() : colour.cssRGBA }

    static func sameColour(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard let x = CSSColour.parse(a), let y = CSSColour.parse(b) else { return false }
        return css(x) == css(y)
    }

    /// Every colour function in a value as `#rrggbb`, or `rgba(r, g, b, a)` when it is not
    /// opaque.
    static func colours(in value: String) -> String {
        guard value.contains("(") else { return value }
        guard let regex = try? NSRegularExpression(pattern: #"(?:rgba?|hsla?|color|oklch|oklab|lab|lch)\([^()]*\)"#, options: [.caseInsensitive]) else { return value }
        var out = value
        let matches = regex.matches(in: value, range: NSRange(value.startIndex..., in: value))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: out), let colour = CSSColour.parse(String(out[range])) else { continue }
            out.replaceSubrange(range, with: css(colour))
        }
        return out
    }

    /// Pixel lengths with at most two decimals: WebKit computes `1.17em` as `18.719999px`.
    static func lengths(in value: String) -> String {
        guard value.contains("."), let regex = try? NSRegularExpression(pattern: #"-?[0-9]*\.[0-9]+px"#) else { return value }
        var out = value
        for match in regex.matches(in: value, range: NSRange(value.startIndex..., in: value)).reversed() {
            guard let range = Range(match.range, in: out), let number = Double(out[range].dropLast(2)) else { continue }
            out.replaceSubrange(range, with: SVGNumber.format(number) + "px")
        }
        return out
    }

    /// WebKit's own name for the browser's default font, which no other app knows, becomes
    /// `serif`, the default it stands for.
    static func fontFamily(_ value: String) -> String {
        CSSSplit.top(value, separator: ",").map { name in
            ["-webkit-standard", "-webkit-body"].contains(name.lowercased()) ? "serif" : name
        }.joined(separator: ", ")
    }

    /// False for values that hold an outside address, a variable, `!important` or anything that
    /// would end a declaration early.
    static func safe(_ value: String) -> Bool {
        let lower = value.lowercased()
        guard !value.isEmpty else { return false }
        for banned in ["url(", "var(", "!important", "expression(", "javascript:", ";", "{", "}", "\n", "\r"] where lower.contains(banned) {
            return false
        }
        return true
    }

    static func isGradient(_ layer: String) -> Bool {
        let lower = layer.lowercased()
        return ["linear-gradient(", "radial-gradient(", "conic-gradient(", "repeating-linear-gradient(", "repeating-radial-gradient(",
                "repeating-conic-gradient("].contains { lower.hasPrefix($0) }
    }

    static func isTranslation(_ transform: String) -> Bool {
        guard let body = CSSSplit.function(transform, names: ["matrix"])?.body else { return false }
        let parts = body.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        return parts.count == 6 && parts[0] == 1 && parts[1] == 0 && parts[2] == 0 && parts[3] == 1
    }

    /// Equal tracks within 1 px become `1fr` each. Others stay a px list, without line names.
    static func gridColumns(_ value: String) -> String {
        let tracks = CSSSplit.words(value).filter { !$0.hasPrefix("[") }
        let sizes = tracks.compactMap { $0.hasSuffix("px") ? CSSLength.px($0) : nil }
        guard !tracks.isEmpty, sizes.count == tracks.count, let low = sizes.min(), let high = sizes.max() else { return value }
        if high - low <= 1 { return Array(repeating: "1fr", count: sizes.count).joined(separator: " ") }
        return sizes.map(px).joined(separator: " ")
    }
}

// MARK: Validation

extension WebflowXscp {
    static let blockTypes: Set<String> = ["Block", "Heading", "Paragraph", "List", "ListItem", "Blockquote", "HtmlEmbed", "Image", "DOM"]
    static let textTypes: Set<String> = ["Heading", "Paragraph", "Blockquote", "Span", "Strong", "Emphasized", "InlineCode"]
    static let knownTypes: Set<String> = blockTypes.union(["Link", "Span", "Strong", "Emphasized", "InlineCode", "LineBreak"])

    /// The problems that would make the Designer refuse or crash on a paste, or that break a
    /// rule of the app. Empty means valid. The rules follow what Webflow converters learned the
    /// hard way: one root, no orphans, no node with two parents, no empty heading or
    /// paragraph, no block beside text, safe embeds and links, and no outside addresses,
    /// variables or `!important` in a class.
    public static func validate(_ json: Data) -> [String] {
        guard let value = WebflowJSON.decode(json), let top = value.object else { return ["The JSON does not parse as an object."] }
        var problems: [String] = []
        func fail(_ problem: String) { problems.append(problem) }

        if top["type"]?.string != type { fail("The type is not \(type).") }
        if top["meta"]?.object == nil { fail("The meta object is missing.") }
        guard let payload = top["payload"]?.object else {
            fail("The payload is missing.")
            return problems
        }
        for key in ["nodes", "styles", "assets", "ix1"] where payload[key]?.array == nil { fail("payload.\(key) is not a list.") }
        if let ix2 = payload["ix2"]?.object {
            for key in ["interactions", "events", "actionLists"] where ix2[key]?.array == nil { fail("ix2.\(key) is not a list.") }
        } else {
            fail("payload.ix2 is missing.")
        }

        // Classes.
        var styleIDs = Set<String>()
        var styleNames = Set<String>()
        for style in payload["styles"]?.array ?? [] {
            guard let s = style.object, let id = s["_id"]?.string, let name = s["name"]?.string, let less = s["styleLess"]?.string else {
                fail("A class has no _id, name or styleLess.")
                continue
            }
            if !styleIDs.insert(id).inserted { fail("The class id \(id) is there twice.") }
            if !styleNames.insert(name).inserted { fail("The class name \(name) is there twice.") }
            if s["type"]?.string != "class" { fail("The class \(name) is not of type class.") }
            if let problem = styleProblem(less) { fail("The class \(name) \(problem).") }
        }

        // Nodes.
        let list = payload["nodes"]?.array ?? []
        guard !list.isEmpty else {
            fail("There are no nodes.")
            return problems
        }
        var byID: [String: [String: WebflowJSON]] = [:]
        var order: [String] = []
        for node in list {
            guard let n = node.object, let id = n["_id"]?.string else {
                fail("A node has no _id.")
                continue
            }
            if byID[id] != nil { fail("The node id \(id) is there twice.") }
            byID[id] = n
            order.append(id)
        }
        var parents: [String: Int] = [:]
        for id in order {
            guard let node = byID[id] else { continue }
            let children = node["children"]?.array ?? []
            if node["text"]?.bool == true {
                if node["v"]?.string == nil { fail("The text node \(id) has no text.") }
                if !children.isEmpty { fail("The text node \(id) has children.") }
                continue
            }
            guard let type = node["type"]?.string, knownTypes.contains(type) else {
                fail("The node \(id) has an unknown type.")
                continue
            }
            guard node["children"]?.array != nil, let classes = node["classes"]?.array, let data = node["data"]?.object else {
                fail("The node \(id) lacks children, classes or data.")
                continue
            }
            for cls in classes where cls.string.map({ !styleIDs.contains($0) }) ?? true { fail("The node \(id) has a class that is not there.") }
            var kids: [[String: WebflowJSON]] = []
            for child in children {
                guard let childID = child.string, let childNode = byID[childID] else {
                    fail("The node \(id) has a child that is not there.")
                    continue
                }
                parents[childID, default: 0] += 1
                kids.append(childNode)
            }
            problems += nodeProblems(id: id, type: type, data: data, node: node, kids: kids)
        }
        let root = order[0]
        if parents[root] != nil { fail("The first node is not the root.") }
        for id in order.dropFirst() {
            switch parents[id] ?? 0 {
            case 0: fail("The node \(id) is an orphan.")
            case 1: break
            default: fail("The node \(id) has two parents.")
            }
        }
        // Every node is reached from the root, so there is no loop.
        var seen: Set<String> = [root]
        var queue = [root]
        while let id = queue.popLast() {
            for child in byID[id]?["children"]?.array ?? [] {
                if let childID = child.string, byID[childID] != nil, seen.insert(childID).inserted { queue.append(childID) }
            }
        }
        if seen.count != byID.count { fail("Some nodes cannot be reached from the root.") }
        return problems
    }

    private static func nodeProblems(id: String, type: String, data: [String: WebflowJSON], node: [String: WebflowJSON], kids: [[String: WebflowJSON]]) -> [String] {
        var problems: [String] = []
        func isText(_ n: [String: WebflowJSON]) -> Bool { n["text"]?.bool == true }
        func isBlock(_ n: [String: WebflowJSON]) -> Bool {
            guard !isText(n), let t = n["type"]?.string else { return false }
            return blockTypes.contains(t) || (t == "Link" && n["data"]?["block"]?.string == "block")
        }
        let linkBlock = type == "Link" && data["block"]?.string == "block"
        if kids.contains(where: isText) && kids.contains(where: isBlock) { problems.append("The node \(id) holds a block beside text.") }
        if (textTypes.contains(type) || (type == "Link" && !linkBlock)) && kids.contains(where: isBlock) {
            problems.append("The text node \(id) holds a block.")
        }
        if (type == "Heading" || type == "Paragraph") && kids.isEmpty { problems.append("The \(type) \(id) is empty.") }
        if type == "LineBreak" && !kids.isEmpty { problems.append("The line break \(id) has children.") }

        // Attributes: only an id and image fields; custom ones only aria and role.
        if let attr = data["attr"]?.object {
            for key in attr.keys where key.lowercased().hasPrefix("data-") || key.lowercased().hasPrefix("on") { problems.append("The node \(id) has the attribute \(key).") }
            if let link = attr["href"]?.string, !allowedHref(link) { problems.append("The node \(id) links outside the allowlist.") }
        }
        for entry in data["xattr"]?.array ?? [] {
            let name = entry["name"]?.string?.lowercased() ?? ""
            if !(name == "role" || name.hasPrefix("aria-")) { problems.append("The node \(id) has the custom attribute \(name).") }
        }
        switch type {
        case "Link":
            guard let url = data["link"]?["url"]?.string else {
                problems.append("The link \(id) has no address.")
                break
            }
            if !allowedHref(url) { problems.append("The link \(id) points outside the allowlist.") }
        case "Image":
            guard let src = data["attr"]?["src"]?.string, allowedImage(src) else {
                problems.append("The image \(id) has a source outside the allowlist.")
                break
            }
        case "HtmlEmbed":
            let v = node["v"]?.string ?? ""
            let meta = data["embed"]?["meta"]
            if meta?["html"]?.string != v { problems.append("The embed \(id) has two different markups.") }
            if meta?["script"]?.bool != false { problems.append("The embed \(id) is marked as a script.") }
            if v.utf16.count > embedLimit { problems.append("The embed \(id) is over \(embedLimit) characters.") }
            if !embedIsSafe(v) { problems.append("The embed \(id) holds markup that is not clean.") }
        case "DOM":
            for attribute in data["attributes"]?.array ?? [] {
                let name = attribute["name"]?.string?.lowercased() ?? ""
                let value = attribute["value"]?.string ?? ""
                if name == "value" || name == "srcdoc" || name.hasPrefix("on") || name.hasPrefix("data-") || !SVGSanitizer.safeValue(value) {
                    problems.append("The element \(id) has the attribute \(name).")
                }
            }
        default:
            break
        }
        return problems
    }

    static func styleProblem(_ less: String) -> String? {
        let lower = less.lowercased()
        if lower.contains("url(") { return "holds url(" }
        if lower.contains("!important") { return "holds !important" }
        if lower.contains("var(") { return "holds var(" }
        for declaration in less.split(separator: ";") {
            let text = declaration.trimmingCharacters(in: .whitespaces)
            if text.isEmpty { continue }
            guard let colon = text.firstIndex(of: ":"),
                  text[..<colon].range(of: #"^-?[a-z][a-z-]*$"#, options: .regularExpression) != nil,
                  !text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces).isEmpty else { return "has a broken declaration" }
        }
        return nil
    }

    /// An embed is a sanitised SVG, or a video or frame rebuilt with only safe attributes.
    static func embedIsSafe(_ html: String) -> Bool {
        if html.lowercased().hasPrefix("<svg") {
            guard SVGSanitizer.clean(html, mode: .nested) == html, let document = try? SafeXML.parse(html),
                  let attributes = try? document.nodes(forXPath: "//@*") else { return false }
            return !attributes.contains { ($0.name ?? "").lowercased().hasPrefix("data-") }
        }
        if let attributes = rebuilt(html, tag: "video") {
            return attributes.allSatisfy { name, value in
                switch name {
                case "src": return value.flatMap(httpsAddress) != nil
                case "poster": return value.flatMap(httpsAddress) != nil
                case "controls", "muted", "playsinline": return value == nil
                default: return false
                }
            } && attributes.contains { $0.0 == "src" }
        }
        if let attributes = rebuilt(html, tag: "iframe") {
            return attributes.allSatisfy { name, value in
                switch name {
                case "src": return value.flatMap(httpsAddress) != nil
                case "width", "height": return value?.range(of: #"^[0-9]{1,5}$"#, options: .regularExpression) != nil
                case "title", "allow", "loading", "referrerpolicy": return value.map(SVGSanitizer.safeValue) ?? false
                case "allowfullscreen": return true
                default: return false
                }
            } && attributes.contains { $0.0 == "src" }
        }
        return false
    }

    /// The attributes of markup that is exactly `<tag name="value" ...></tag>`, with the values
    /// unescaped, or nil.
    static func rebuilt(_ html: String, tag: String) -> [(String, String?)]? {
        let pattern = "^<\(tag)((?: [a-z]+(?:=\"[^\"<>]*\")?)*)></\(tag)>$"
        guard let whole = try? NSRegularExpression(pattern: pattern),
              let match = whole.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html),
              let each = try? NSRegularExpression(pattern: #" ([a-z]+)(?:="([^"<>]*)")?"#) else { return nil }
        let text = String(html[range])
        return each.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
            guard let nameRange = Range(m.range(at: 1), in: text) else { return nil }
            let value = Range(m.range(at: 2), in: text).map { unescape(String(text[$0])) }
            return (String(text[nameRange]), value)
        }
    }

    private static func unescape(_ value: String) -> String {
        value.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#10;", with: "\n").replacingOccurrences(of: "&#13;", with: "\r").replacingOccurrences(of: "&#9;", with: "\t")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
