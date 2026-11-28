import Foundation

/// The SVG of an icon save, or of an image save whose original is an SVG file, cleaned to stand
/// on its own: for Copy for Figma, the drag file and a Webflow embed.
public enum IconSVG {
    /// The cleaned icon from its `code/index.html`, or nil when that is not an SVG of at most
    /// 1 MB. The root gets the title as its id when it has none.
    public static func standalone(html: String, title: String) -> String? {
        make(html, title: title, limit: SVGSanitizer.iconLimit)
    }

    /// The cleaned picture from an image save's `.svg` file, at most 2 MB.
    public static func image(svg: String, title: String) -> String? {
        make(svg, title: title, limit: SVGSanitizer.imageLimit)
    }

    /// True when the text starts with `<svg`, after an optional XML declaration.
    public static func looksLikeSVG(_ text: String) -> Bool {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("\u{FEFF}") { t.removeFirst() }
        if t.hasPrefix("<?xml"), let end = t.range(of: "?>") { t = String(t[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines) }
        while t.hasPrefix("<!--"), let end = t.range(of: "-->") { t = String(t[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines) }
        return t.lowercased().hasPrefix("<svg")
    }

    private static func make(_ original: String, title: String, limit: Int) -> String? {
        // SVG files saved by design apps often name the SVG 1.1 DTD. It is never read, so it
        // goes; anything with an internal subset or an entity is still refused.
        let text = SafeXML.removingExternalDoctype(original)
        guard text.utf8.count <= limit, looksLikeSVG(text),
              let clean = SVGSanitizer.clean(text, mode: .standalone, limit: limit),
              let document = try? SafeXML.parse(clean), let root = document.rootElement() else { return nil }
        if root.attribute(forName: "id") == nil, !title.isEmpty {
            root.addAttribute(SVGSanitizer.attribute("id", SafeXML.stripInvalid(title)))
        }
        let output = root.xmlString(options: [.nodeCompactEmptyElement])
        guard (try? SafeXML.parse(output)) != nil else { return nil }
        return output
    }
}
