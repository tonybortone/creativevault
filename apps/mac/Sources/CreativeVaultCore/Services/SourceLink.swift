import Foundation

/// The page a save came from, as a link the browser can open.
///
/// For a part of a page (a section or an animation) the link carries a text fragment,
/// `#:~:text=`, made of the first visible words of the saved HTML, so Chrome (and Safari,
/// Edge) scroll straight to the part and mark it. A browser that does not find the words, or
/// does not know text fragments, simply opens the page.
public enum SourceLink {
    /// Words in a text fragment, at most.
    static let maxWords = 8
    /// Characters in a text fragment, at most, before encoding.
    static let maxCharacters = 80

    /// The page's address, only for `http` and `https`. Nil for files from this Mac and for
    /// anything else (`javascript:`, `data:`, a broken address).
    public static func webURL(_ save: Save) -> URL? {
        guard let url = URL(string: save.source.url.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// The save came from a file on this Mac (an import), not from a website.
    public static func isLocal(_ save: Save) -> Bool {
        URL(string: save.source.url)?.isFileURL == true || save.source.domain == LibraryStore.localDomain
    }

    /// The address to open: the page plus a text fragment for a section or an animation when
    /// its saved HTML has visible words, else the plain page. Nil when there is no web page.
    public static func openURL(for save: Save, html: String?) -> URL? {
        guard let url = webURL(save) else { return nil }
        guard save.kind == .section || save.kind == .motion,
              let html, let words = visibleWords(inHTML: html) else { return url }
        return withTextFragment(url, text: words) ?? url
    }

    /// `url` with `:~:text=<words>` in its fragment. An existing fragment is kept in front, and
    /// an existing directive is replaced.
    static func withTextFragment(_ url: URL, text: String) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var fragment = components.percentEncodedFragment ?? ""
        if let directive = fragment.range(of: ":~:") { fragment = String(fragment[..<directive.lowerBound]) }
        components.percentEncodedFragment = fragment + ":~:text=" + encodeTerm(text)
        return components.url
    }

    /// Percent-encodes one text fragment term: everything but ASCII letters, digits and
    /// `.` `_` `~` is encoded, so `-`, `,` and `&` (which mean something in the directive)
    /// never reach it raw.
    static func encodeTerm(_ text: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    /// The first visible words of an HTML document, from one run of text that a browser keeps
    /// together (text matches never cross a block, like a heading into the paragraph below).
    /// The first run with three words or more wins, else the first run with any words. Head,
    /// scripts, styles, templates, SVG and comments are skipped and entities decoded.
    public static func visibleWords(inHTML html: String) -> String? {
        let runs = textRuns(html)
        guard let run = runs.first(where: { $0.split(separator: " ").count >= 3 }) ?? runs.first else { return nil }
        var words: [Substring] = []
        var length = 0
        for word in run.split(separator: " ") {
            let added = length + (words.isEmpty ? 0 : 1) + word.count
            if words.count == maxWords || (added > maxCharacters && !words.isEmpty) { break }
            words.append(word)
            length = added
        }
        let text = words.joined(separator: " ")
        return text.count >= 2 ? text : nil
    }

    /// Inline tags that do not break a run of text.
    private static let inline: Set<String> = [
        "a", "abbr", "b", "bdi", "bdo", "cite", "code", "data", "dfn", "em", "font", "i", "kbd", "mark",
        "q", "s", "samp", "small", "span", "strong", "sub", "sup", "time", "u", "var", "wbr",
    ]
    /// Tags whose content is never shown as text.
    private static let hidden: Set<String> = ["head", "script", "style", "template", "noscript", "svg", "title", "textarea", "select", "iframe", "object"]

    /// Runs of visible text, whitespace collapsed, in document order.
    static func textRuns(_ html: String) -> [String] {
        var runs: [String] = []
        var current = ""
        var skipping: String?
        var index = html.startIndex

        func flush() {
            let collapsed = current.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if !collapsed.isEmpty { runs.append(collapsed) }
            current = ""
        }

        while index < html.endIndex {
            if html[index] == "<" {
                if html[index...].hasPrefix("<!--") {
                    index = html.range(of: "-->", range: index..<html.endIndex)?.upperBound ?? html.endIndex
                    continue
                }
                guard let close = html.range(of: ">", range: index..<html.endIndex) else { break }
                let tag = html[html.index(after: index)..<close.lowerBound]
                index = close.upperBound
                let closing = tag.hasPrefix("/")
                let name = tag.drop(while: { $0 == "/" }).prefix(while: { $0.isLetter || $0.isNumber || $0 == "-" }).lowercased()
                if let open = skipping {
                    if closing && name == open { skipping = nil }
                    continue
                }
                if !closing, hidden.contains(name), !tag.hasSuffix("/") {
                    flush()
                    skipping = name
                    continue
                }
                if name == "br" { current += " "; continue }
                if !inline.contains(name) { flush() }
                continue
            }
            let next = html[index...].firstIndex(of: "<") ?? html.endIndex
            if skipping == nil { current += decodeEntities(String(html[index..<next])) }
            index = next
        }
        flush()
        return runs
    }

    /// Decodes the entities text on a saved page uses most: named basics and numbers.
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "#39": "'"]
        var result = ""
        var rest = text[...]
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semi = after.prefix(10).firstIndex(of: ";") {
                let name = String(after[..<semi])
                if let value = named[name] {
                    result += value
                    rest = after[after.index(after: semi)...]
                    continue
                }
                if name.hasPrefix("#") {
                    let digits = name.dropFirst()
                    let code = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
                    if let code, let scalar = Unicode.Scalar(code) {
                        result += String(Character(scalar))
                        rest = after[after.index(after: semi)...]
                        continue
                    }
                }
            }
            result += "&"
            rest = after
        }
        return result + rest
    }
}
