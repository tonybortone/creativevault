import Foundation

/// The saved HTML and CSS of a section or page, made ready to render in the app's Live tab.
///
/// The code comes from any website, so the render is locked down three ways: the web view
/// runs no JavaScript and keeps nothing (set up by the app), this document carries a
/// Content Security Policy that allows no network at all, and `contentRules` blocks every
/// load that is not `about:` or `data:` before it starts. Only what is in the save renders.
public enum LiveDocument {
    /// Nothing from the network: inline styles, and images, fonts and media only as data URLs.
    public static let contentSecurityPolicy = "default-src 'none'; style-src 'unsafe-inline' data:; img-src data:; font-src data:; media-src data:; form-action 'none'; base-uri 'none'"

    /// WebKit content rules: block every load, then let `about:` and `data:` through.
    public static let contentRules = """
    [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},\
    {"trigger":{"url-filter":"^about:"},"action":{"type":"ignore-previous-rules"}},\
    {"trigger":{"url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}}]
    """

    /// Widths to try the code at, in CSS pixels.
    public static let presetWidths: [Int] = [375, 768, 1280, 1440]
    public static let minWidth = 320
    public static let maxWidth = 2560

    /// The width the part had on the page (`box.width`), else 1280, kept in range.
    public static func capturedWidth(_ save: Save) -> Int {
        clamp(Int((save.box?.width ?? 1280).rounded()))
    }

    public static func clamp(_ width: Int) -> Int { min(maxWidth, max(minWidth, width)) }

    /// How much to scale a render of `cssWidth` to fit `available` points: never above 1.
    public static func zoom(cssWidth: Int, available: Double) -> Double {
        guard cssWidth > 0, available > 0 else { return 1 }
        return min(1, available / Double(cssWidth))
    }

    /// The document to load: the policy first in `<head>`, then the saved CSS inline at the
    /// end of `<head>` (the save's own `<link>` to styles.css cannot load). Works for a full
    /// document, one without `<head>`, and a bare fragment.
    public static func build(html: String, css: String?) -> String {
        // No scrollbars inside the render: the app sizes the frame to the page and the stage
        // scrolls as a whole.
        let guardTags = """
        <meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">\
        <meta name="viewport" content="width=device-width, initial-scale=1">\
        <style>html::-webkit-scrollbar,body::-webkit-scrollbar{display:none}</style>
        """
        let style = css.map { "<style>\n" + $0.replacingOccurrences(of: "</style", with: "<\\/style", options: .caseInsensitive) + "\n</style>" } ?? ""
        var document = html

        if let head = openingTag("head", in: document) {
            document.insert(contentsOf: guardTags, at: head.upperBound)
        } else if let root = openingTag("html", in: document) {
            document.insert(contentsOf: "<head>" + guardTags + "</head>", at: root.upperBound)
        } else {
            let body = document
            document = "<!doctype html><html><head>" + guardTags + "</head><body>" + body + "</body></html>"
        }
        if !style.isEmpty {
            if let close = document.range(of: "</head>", options: .caseInsensitive) {
                document.insert(contentsOf: style, at: close.lowerBound)
            } else {
                document = style + document
            }
        }
        return document
    }

    /// What the render cannot show because only the save itself loads: images and fonts the
    /// code points to on the website (any address that is not a `data:` URL).
    public struct Missing: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let images = Missing(rawValue: 1)
        public static let fonts = Missing(rawValue: 2)
    }

    public static func missing(html: String, css: String?) -> Missing {
        var found: Missing = []
        let attributes = #"(?i)\b(?:src|srcset|poster|xlink:href)\s*=\s*["']?\s*(?!data:)[^\s"'>]"#
        if html.range(of: attributes, options: .regularExpression) != nil { found.insert(.images) }
        let styles = (css ?? "") + "\n" + inlineStyles(html)
        for block in fontFaces(styles) where block.range(of: #"(?i)url\(\s*["']?\s*(?!data:)"#, options: .regularExpression) != nil {
            found.insert(.fonts)
        }
        let withoutFonts = fontFaces(styles).reduce(styles) { $0.replacingOccurrences(of: $1, with: "") }
        if withoutFonts.range(of: #"(?i)url\(\s*["']?\s*(?!data:|#)[^)\s"']"#, options: .regularExpression) != nil { found.insert(.images) }
        return found
    }

    /// The quiet line under the stage, or nil when everything renders.
    public static func missingNote(_ missing: Missing) -> String? {
        switch (missing.contains(.images), missing.contains(.fonts)) {
        case (true, true): "Some images and fonts load only on the website"
        case (true, false): "Some images load only on the website"
        case (false, true): "Some fonts load only on the website"
        case (false, false): nil
        }
    }

    private static func inlineStyles(_ html: String) -> String {
        var out = ""
        var rest = html[...]
        while let open = rest.range(of: "<style", options: .caseInsensitive),
              let start = rest.range(of: ">", range: open.upperBound..<rest.endIndex),
              let close = rest.range(of: "</style", options: .caseInsensitive, range: start.upperBound..<rest.endIndex) {
            out += rest[start.upperBound..<close.lowerBound] + "\n"
            rest = rest[close.upperBound...]
        }
        if html.range(of: "style=", options: .caseInsensitive) != nil { out += html }
        return out
    }

    private static func fontFaces(_ css: String) -> [String] {
        var blocks: [String] = []
        var rest = css[...]
        while let at = rest.range(of: "@font-face", options: .caseInsensitive),
              let close = rest.range(of: "}", range: at.upperBound..<rest.endIndex) {
            blocks.append(String(rest[at.lowerBound..<close.upperBound]))
            rest = rest[close.upperBound...]
        }
        return blocks
    }

    /// The range of `<name ...>` (not `<name-x>`), case insensitive.
    static func openingTag(_ name: String, in text: String) -> Range<String.Index>? {
        var searchStart = text.startIndex
        while let open = text.range(of: "<" + name, options: .caseInsensitive, range: searchStart..<text.endIndex) {
            let after = open.upperBound
            if after < text.endIndex, [">", " ", "\n", "\t", "\r", "/"].contains(text[after]),
               let close = text.range(of: ">", range: after..<text.endIndex) {
                return open.lowerBound..<close.upperBound
            }
            searchStart = after
        }
        return nil
    }
}
