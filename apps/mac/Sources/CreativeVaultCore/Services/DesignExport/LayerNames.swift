import Foundation

/// Names for layers, which design apps show in their layer lists. In order: a readable `id`,
/// `aria-label`, the first meaningful class, then a word for the tag. Every name is unique in
/// one export: a repeat gets " 2", " 3".
public struct LayerNames: Sendable {
    private var used: [String: Int] = [:]

    public init() {}

    /// The name, made unique in this export.
    public mutating func unique(_ base: String) -> String {
        let name = base.isEmpty ? "Group" : base
        let seen = used[name, default: 0]
        used[name] = seen + 1
        if seen == 0 { return name }
        var n = seen + 1
        var candidate = "\(name) \(n)"
        while used[candidate] != nil {
            n += 1
            candidate = "\(name) \(n)"
        }
        used[candidate] = 1
        return candidate
    }

    /// The readable name of an element, not yet unique.
    public static func base(for element: DesignLayout.Element) -> String {
        if !element.id.isEmpty, !looksGenerated(element.id) {
            let name = humanise(element.id)
            if !name.isEmpty { return name }
        }
        if let label = element.a["aria-label"]?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
            return cut(label)
        }
        for cls in element.cls where isMeaningful(cls) {
            let name = humanise(cls)
            if !name.isEmpty { return name }
        }
        return tagWord(element)
    }

    /// The name of a text layer: its first 40 characters, with "…" when it is longer.
    public static func text(_ string: String) -> String {
        let collapsed = string.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed.isEmpty ? "Text" : cut(collapsed)
    }

    static func cut(_ string: String) -> String {
        string.count > 40 ? String(string.prefix(40)).trimmingCharacters(in: .whitespaces) + "…" : string
    }

    /// True for ids a framework made: long runs of letters, digits, `_` and `-`, or four or more
    /// digits in a row.
    public static func looksGenerated(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z0-9_-]{16,}$"#, options: .regularExpression) != nil
            || id.range(of: #"[0-9]{4,}"#, options: .regularExpression) != nil
    }

    /// False for `cv-N`, utility classes and CSS module hashes.
    public static func isMeaningful(_ cls: String) -> Bool {
        if cls.range(of: #"^cv-\d+$"#, options: .regularExpression) != nil { return false }
        if cls.contains(":") || cls.contains("[") { return false }
        let utility = ["flex", "grid", "p-", "px-", "py-", "m-", "mt-", "mb-", "text-", "bg-", "w-", "h-", "gap-", "items-",
                       "justify-", "rounded", "shadow", "border", "font-", "leading-", "tracking-"]
        if utility.contains(where: { cls.hasPrefix($0) }) { return false }
        // A module hash: `_` and five or more letters and digits, digits among them.
        if let range = cls.range(of: #"_[A-Za-z0-9]{5,}$"#, options: .regularExpression),
           cls[range].contains(where: \.isNumber) {
            return false
        }
        return true
    }

    /// `hero-title`, `heroTitle` and `card__title--big` become "Hero title" and "Card title big".
    public static func humanise(_ raw: String) -> String {
        var words: [String] = []
        var current = ""
        var previous: Character?
        for ch in raw {
            if ch == "-" || ch == "_" || ch == " " || ch == "." || ch == ":" {
                if !current.isEmpty { words.append(current); current = "" }
            } else if ch.isUppercase, let p = previous, p.isLowercase || p.isNumber {
                if !current.isEmpty { words.append(current) }
                current = String(ch)
            } else {
                current.append(ch)
            }
            previous = ch
        }
        if !current.isEmpty { words.append(current) }
        let sentence = words.map { $0.lowercased() }.joined(separator: " ")
        guard let first = sentence.first else { return "" }
        return cut(first.uppercased() + sentence.dropFirst())
    }

    static func tagWord(_ element: DesignLayout.Element) -> String {
        switch element.tag {
        case "section": return "Section"
        case "header": return "Header"
        case "footer": return "Footer"
        case "nav": return "Navigation"
        case "main": return "Main"
        case "article": return "Article"
        case "aside": return "Aside"
        case "h1", "h2", "h3", "h4", "h5", "h6": return "Heading \(element.tag.dropFirst())"
        case "p": return "Paragraph"
        case "a": return "Link"
        case "button": return "Button"
        case "ul", "ol": return "List"
        case "li": return "Item"
        case "img":
            let alt = (element.a["alt"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return alt.isEmpty ? "Image" : cut(alt)
        case "figure": return "Figure"
        case "form": return "Form"
        case "input": return "Input"
        case "svg": return "Icon"
        default: return "Group"
        }
    }
}
