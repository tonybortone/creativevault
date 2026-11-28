import Foundation

/// Cleans SVG markup that came from a website before it leaves the app: in layers for Figma, in
/// a Webflow embed, or as an icon or image file. Only drawing elements stay. Scripts, foreign
/// content, animation, event handlers and every outside address go. Paint is kept.
public enum SVGSanitizer {
    public enum Mode: Sendable {
        /// Inside generated layers: paint is already in attributes, so `style` goes.
        case nested
        /// A file of its own: `style` paint becomes attributes, and `<style>` stays, cleaned.
        case standalone
    }

    public static let nestedLimit = 200 * 1024
    public static let iconLimit = 1024 * 1024
    public static let imageLimit = 2 * 1024 * 1024

    static let svgNamespace = "http://www.w3.org/2000/svg"
    static let xlinkNamespace = "http://www.w3.org/1999/xlink"

    static let elements: Set<String> = [
        "svg", "g", "defs", "symbol", "use", "title", "desc", "path", "rect", "circle", "ellipse", "line", "polyline",
        "polygon", "text", "tspan", "lineargradient", "radialgradient", "stop", "clippath", "mask", "pattern", "image",
        "filter", "fegaussianblur", "feoffset", "feflood", "fecomposite", "femerge", "femergenode", "fedropshadow",
        "fecolormatrix", "feblend",
    ]

    static let styleProperties: [String] = [
        "fill", "stroke", "stroke-width", "stroke-opacity", "fill-opacity", "opacity", "fill-rule", "clip-rule",
        "stroke-linecap", "stroke-linejoin", "stroke-dasharray", "stroke-miterlimit", "font-family", "font-size",
        "font-weight", "font-style", "letter-spacing", "text-anchor", "display", "visibility", "stop-color", "stop-opacity",
    ]

    /// The attributes that stay, by lower case name: geometry, paint and the few that tie
    /// elements together. `aria-*` stay too, and `href` follows its own rule. Every other
    /// attribute goes, among them `cursor`, `marker-*`, event handlers and other namespaces.
    static let attributeNames: Set<String> = [
        // Structure
        "id", "class", "version", "baseprofile", "viewbox", "preserveaspectratio", "xml:space", "xml:lang", "lang",
        "role", "focusable", "transform", "type",
        // Geometry
        "x", "y", "width", "height", "x1", "y1", "x2", "y2", "cx", "cy", "r", "rx", "ry", "fx", "fy", "fr",
        "d", "points", "pathlength", "refx", "refy",
        // Gradients, patterns, clips and masks
        "offset", "gradientunits", "gradienttransform", "spreadmethod", "patternunits", "patterncontentunits",
        "patterntransform", "clippathunits", "maskunits", "maskcontentunits", "mask-type",
        // Filters
        "filterunits", "primitiveunits", "in", "in2", "result", "stddeviation", "dx", "dy", "mode", "operator",
        "k1", "k2", "k3", "k4", "values", "edgemode", "color-interpolation-filters",
        // Text
        "rotate", "textlength", "lengthadjust", "text-anchor", "dominant-baseline", "alignment-baseline",
        "baseline-shift", "font-family", "font-size", "font-weight", "font-style", "font-variant", "font-stretch",
        "letter-spacing", "word-spacing", "text-decoration", "writing-mode", "direction", "unicode-bidi",
        // Paint
        "fill", "fill-opacity", "fill-rule", "stroke", "stroke-width", "stroke-opacity", "stroke-linecap",
        "stroke-linejoin", "stroke-dasharray", "stroke-dashoffset", "stroke-miterlimit", "opacity", "color",
        "stop-color", "stop-opacity", "flood-color", "flood-opacity", "lighting-color", "clip-path", "clip-rule",
        "mask", "filter", "display", "visibility", "overflow", "paint-order", "vector-effect", "shape-rendering",
        "text-rendering", "image-rendering", "color-interpolation", "color-rendering",
    ]

    /// Attributes that point at another element. Only `url(#id)` or `none` stays, because
    /// their CSS values can also take pictures from outside.
    static let referenceAttributes: Set<String> = ["clip-path", "mask", "filter"]

    /// Words that load or run something in a CSS value, when written outside a `url(#`.
    static let bannedInValues = ["javascript:", "vbscript:", "expression(", "image-set(", "image(", "cross-fade(", "src(", "element(", "paint("]

    /// The cleaned markup, or nil when it is too large, holds a DOCTYPE or ENTITY declaration,
    /// does not parse, or is not an `svg`.
    public static func clean(_ markup: String, mode: Mode, limit: Int? = nil) -> String? {
        let max = limit ?? (mode == .nested ? nestedLimit : imageLimit)
        guard markup.utf8.count <= max, !SafeXML.hasDeclaration(markup) else { return nil }
        let prepared = prepare(markup)
        guard let document = try? SafeXML.parse(prepared), let root = document.rootElement(), local(root) == "svg" else { return nil }
        clean(element: root, mode: mode)
        guard root.parent != nil || document.rootElement() === root else { return nil }
        // The root's own size: keep viewBox, or make it from width and height.
        if root.attribute(forName: "viewBox") == nil,
           let w = root.attribute(forName: "width")?.stringValue.flatMap({ CSSLength.px($0) }),
           let h = root.attribute(forName: "height")?.stringValue.flatMap({ CSSLength.px($0) }), w > 0, h > 0 {
            root.addAttribute(attribute("viewBox", "0 0 \(SVGNumber.format(w)) \(SVGNumber.format(h))"))
        }
        let output = root.xmlString(options: [.nodeCompactEmptyElement])
        guard (try? SafeXML.parse(output)) != nil else { return nil }
        return output
    }

    /// Adds the namespaces a browser's HTML serialisation may leave out, and turns HTML named
    /// entities other than XML's own into characters or plain text, so the markup parses.
    static func prepare(_ markup: String) -> String {
        var text = markup.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("<?xml"), let end = text.range(of: "?>") { text = String(text[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines) }
        text = text.replacingOccurrences(of: "&nbsp;", with: "&#160;")
        text = text.replacingOccurrences(of: #"&(?!(?:amp|lt|gt|quot|apos|#[0-9]+|#x[0-9a-fA-F]+);)"#, with: "&amp;", options: .regularExpression)
        guard let open = text.range(of: #"<(?:svg:)?svg\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) else { return text }
        var tag = String(text[open])
        if tag.range(of: #"\sxmlns\s*="#, options: .regularExpression) == nil {
            tag = tag.replacingOccurrences(of: #"^<svg\b"#, with: "<svg xmlns=\"\(svgNamespace)\"", options: [.regularExpression, .caseInsensitive])
        }
        if text.contains("xlink:"), tag.range(of: #"\sxmlns:xlink\s*="#, options: .regularExpression) == nil {
            tag = tag.replacingOccurrences(of: #"^<svg\b"#, with: "<svg xmlns:xlink=\"\(xlinkNamespace)\"", options: [.regularExpression, .caseInsensitive])
        }
        text.replaceSubrange(open, with: tag)
        return text
    }

    static func local(_ node: XMLNode) -> String {
        (node.localName ?? node.name ?? "").lowercased()
    }

    static func attribute(_ name: String, _ value: String) -> XMLNode {
        let node = XMLNode(kind: .attribute)
        node.name = name
        node.stringValue = value
        return node
    }

    private static func clean(element: XMLElement, mode: Mode) {
        // Attributes first.
        for attr in element.attributes ?? [] {
            let name = (attr.name ?? "")
            let lower = name.lowercased()
            let value = attr.stringValue ?? ""
            if lower.hasPrefix("on") || lower == "xmlns" || lower.hasPrefix("xmlns:") {
                if lower.hasPrefix("on") { element.removeAttribute(forName: name) }
                continue
            }
            if lower == "href" || lower == "xlink:href" || lower.hasSuffix(":href") {
                if !allowedHref(value, on: local(element)) { element.removeAttribute(forName: name) }
                continue
            }
            if lower == "style" {
                element.removeAttribute(forName: name)
                if mode == .standalone { applyStyle(value, to: element) }
                continue
            }
            if !allowedAttribute(lower, value: value) { element.removeAttribute(forName: name) }
        }
        let tag = local(element)
        if (tag == "use" || tag == "image") && href(of: element) == nil {
            element.detach()
            return
        }
        if tag == "style" {
            rebuildSheet(element)
            return
        }
        // Then children: drop what is not allowed, unwrap links, clean the rest.
        for child in element.children ?? [] {
            switch child.kind {
            case .element:
                guard let el = child as? XMLElement else { child.detach(); continue }
                let name = local(el)
                if name == "a" {
                    let index = child.index
                    let kids = el.children ?? []
                    for kid in kids { kid.detach() }
                    el.detach()
                    element.insertChildren(kids, at: index)
                    for kid in kids { if let k = kid as? XMLElement { cleanChild(k, mode: mode, parent: element) } }
                } else {
                    cleanChild(el, mode: mode, parent: element)
                }
            case .comment, .processingInstruction, .DTDKind, .entityDeclaration, .notationDeclaration, .elementDeclaration, .attributeDeclaration:
                child.detach()
            default:
                break
            }
        }
    }

    private static func cleanChild(_ el: XMLElement, mode: Mode, parent: XMLElement) {
        let name = local(el)
        let namespace = el.uri
        let foreign = namespace != nil && namespace != svgNamespace
        if foreign || !(elements.contains(name) || (name == "style" && mode == .standalone)) || name == "a" {
            if name == "a" {
                // An `a` nested in an unwrapped `a`: unwrap it the same way.
                let index = el.index
                let kids = el.children ?? []
                for kid in kids { kid.detach() }
                el.detach()
                parent.insertChildren(kids, at: index)
                for kid in kids { if let k = kid as? XMLElement { cleanChild(k, mode: mode, parent: parent) } }
                return
            }
            el.detach()
            return
        }
        clean(element: el, mode: mode)
    }

    static func href(of element: XMLElement) -> String? {
        for attr in element.attributes ?? [] {
            let lower = (attr.name ?? "").lowercased()
            if lower == "href" || lower.hasSuffix(":href") { return attr.stringValue }
        }
        return nil
    }

    /// `#id` anywhere; on `image`, a base64 PNG, JPEG, GIF or WebP data address too.
    static func allowedHref(_ value: String, on tag: String) -> Bool {
        let v = squeeze(value)
        if v.hasPrefix("#") { return safeValue(v) }
        if tag == "image", v.range(of: #"^data:image/(png|jpeg|gif|webp);base64,[A-Za-z0-9+/=]+$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        return false
    }

    /// True when an attribute may stay: its name is on the list (or `aria-*`), and its value
    /// can load and run nothing. An attribute that points at another element must be exactly
    /// `url(#id)` or `none`.
    static func allowedAttribute(_ lowerName: String, value: String) -> Bool {
        guard attributeNames.contains(lowerName) || lowerName.hasPrefix("aria-") else { return false }
        if referenceAttributes.contains(lowerName) { return isLocalReference(value) }
        return safeValue(value)
    }

    /// `url(#id)` with or without quotes, or `none`.
    static func isLocalReference(_ value: String) -> Bool {
        let v = squeeze(value).lowercased()
        return v == "none" || v.range(of: #"^url\(["']?#[^"'()\\]+["']?\)$"#, options: .regularExpression) != nil
    }

    /// False for a value that could load from outside or run: `javascript:`, a `url(` that is
    /// not `url(#...)`, a CSS escape (any backslash, since an escape can spell any word), and
    /// the image functions that take a plain address, such as `image-set(`.
    static func safeValue(_ value: String) -> Bool {
        let v = squeeze(value).lowercased()
        if v.contains("\\") { return false }
        if bannedInValues.contains(where: { v.contains($0) }) { return false }
        var rest = v[...]
        while let r = rest.range(of: "url(") {
            let after = rest[r.upperBound...].drop { $0 == "\"" || $0 == "'" }
            if !after.hasPrefix("#") { return false }
            rest = rest[r.upperBound...]
        }
        return true
    }

    /// Removes whitespace and control characters, which browsers ignore inside schemes.
    static func squeeze(_ value: String) -> String {
        String(String.UnicodeScalarView(value.unicodeScalars.filter { $0.value > 0x20 }))
    }

    /// Paint from a `style` attribute, as presentation attributes. Style wins over attributes,
    /// as in CSS.
    private static func applyStyle(_ style: String, to element: XMLElement) {
        for declaration in CSSSplit.top(style, separator: ";") {
            guard let colon = declaration.firstIndex(of: ":") else { continue }
            let prop = declaration[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            var value = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            value = value.replacingOccurrences(of: #"\s*!important\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            guard styleProperties.contains(prop), !value.isEmpty, safeValue(value) else { continue }
            element.removeAttribute(forName: prop)
            element.addAttribute(attribute(prop, value))
        }
    }

    /// Puts one cleaned sheet in place of a `<style>` element's children. The text of all its
    /// children is joined first, so a comment between two halves of a word cannot hide it.
    private static func rebuildSheet(_ element: XMLElement) {
        var css = ""
        for child in element.children ?? [] where child.kind == .text {
            css += child.stringValue ?? ""
        }
        let clean = cleanCSS(css)
        element.setChildren(nil)
        if clean.isEmpty {
            element.detach()
        } else if let text = XMLNode.text(withStringValue: clean) as? XMLNode {
            element.addChild(text)
        }
    }

    /// A `<style>` sheet rebuilt from plain rules only: `selector { property: value; }` for
    /// the paint properties in `styleProperties`. At rules (`@import`, `@font-face`, `@media`
    /// and the rest) go, and so does any declaration whose value could load something. A sheet
    /// that holds a backslash goes whole, because a CSS escape can spell any word.
    static func cleanCSS(_ css: String) -> String {
        var text = css.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: " ", options: .regularExpression)
        if let open = text.range(of: "/*") { text = String(text[..<open.lowerBound]) }
        if text.contains("\\") { return "" }
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        var rules: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            guard let stop = text[index...].firstIndex(where: { $0 == "{" || $0 == ";" || $0 == "}" }) else { break }
            let prelude = text[index..<stop].trimmingCharacters(in: .whitespaces)
            guard text[stop] == "{" else {
                // A statement such as `@import ...;`, or a stray brace: dropped.
                index = text.index(after: stop)
                continue
            }
            // The block, to its matching brace. Nested blocks belong to at rules or nesting.
            var depth = 0
            var cursor = stop
            var end: String.Index?
            while cursor < text.endIndex {
                if text[cursor] == "{" { depth += 1 }
                if text[cursor] == "}" {
                    depth -= 1
                    if depth == 0 { end = cursor; break }
                }
                cursor = text.index(after: cursor)
            }
            guard let end else { break }
            let block = text[text.index(after: stop)..<end]
            index = text.index(after: end)
            guard isPlainSelector(prelude), !block.contains("{") else { continue }
            var declarations: [String] = []
            for declaration in block.split(separator: ";") {
                guard let colon = declaration.firstIndex(of: ":") else { continue }
                let prop = declaration[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                var value = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                value = value.replacingOccurrences(of: #"\s*!important$"#, with: "", options: [.regularExpression, .caseInsensitive])
                guard styleProperties.contains(prop), !value.isEmpty, safeValue(value), !value.contains("@"), stringsClosed(value) else { continue }
                declarations.append("\(prop): \(value);")
            }
            guard !declarations.isEmpty else { continue }
            rules.append("\(prelude) { \(declarations.joined(separator: " ")) }")
        }
        return rules.joined(separator: " ")
    }

    /// A selector of names, classes, ids, combinators, attribute tests without quotes and
    /// pseudo classes. No quotes, no at sign and no `url(`.
    static func isPlainSelector(_ selector: String) -> Bool {
        guard !selector.isEmpty, !selector.lowercased().contains("url(") else { return false }
        return selector.range(of: #"^[A-Za-z0-9_\-\.#,\*>\+~:\[\]=\(\) ]+$"#, options: .regularExpression) != nil
    }

    /// True when every quoted string in a value ends inside it.
    static func stringsClosed(_ value: String) -> Bool {
        var open: Character?
        for ch in value where ch == "\"" || ch == "'" {
            if let quote = open {
                if ch == quote { open = nil }
            } else {
                open = ch
            }
        }
        return open == nil
    }
}
