import Foundation

/// A font family as search sees it: the name to show, a key to compare and the weights used.
public struct DerivedFont: Codable, Hashable, Sendable {
    /// For example `Inter` or `Instrument Serif`.
    public var family: String
    /// Lowercase words of the family, for example `instrument serif`.
    public var key: String
    /// Sorted, for example `[400, 600]`. The first weight a save names comes first in `save.json`.
    public var weights: [Int]

    public init(family: String, weights: [Int] = []) {
        self.family = family
        self.key = FontName.key(family)
        self.weights = weights
    }
}

/// Font family names as pages write them, made comparable.
public enum FontName {
    /// Family names that say nothing about the design.
    static let generic: Set<String> = [
        "serif", "sans-serif", "sans serif", "monospace", "cursive", "fantasy", "system-ui", "ui-sans-serif", "ui-serif",
        "ui-monospace", "ui-rounded", "-apple-system", "blinkmacsystemfont", "emoji", "math", "fangsong", "inherit",
        "initial", "unset", "revert", "revert-layer", "apple color emoji", "segoe ui emoji", "segoe ui symbol",
        "noto color emoji", "android emoji", "emojisymbols", "twemoji mozilla", "none", "auto",
    ]

    /// `Inter` from `"Inter"`, `'Inter Variable'`, `__Inter_d65c78`, `__Inter_Fallback_d65c78`
    /// or `InterVariable`. Nil for generic families and empty names.
    public static func clean(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        name = name.replacingOccurrences(of: "!important", with: "").trimmingCharacters(in: .whitespaces)
        // next/font writes families as `__Inter_d65c78` and `__Inter_Fallback_d65c78`.
        if name.hasPrefix("__") {
            name = String(name.dropFirst(2))
            if let range = name.range(of: #"_[0-9a-fA-F]{5,8}$"#, options: .regularExpression) { name.removeSubrange(range) }
            name = name.replacingOccurrences(of: "_Fallback", with: "").replacingOccurrences(of: "_", with: " ")
        }
        for suffix in [" Variable", "Variable", " VF", " Var", " Fallback", " Webfont", " Web"] where name.count > suffix.count + 1 && name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty, !generic.contains(name.lowercased()), !name.lowercased().hasPrefix("var("), name.count <= 60 else { return nil }
        return name
    }

    /// Lowercase, single spaced, no accents: what search compares.
    public static func key(_ family: String) -> String {
        SearchText.normalise(clean(family) ?? family).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    /// The first family in a CSS stack that is not generic: `Inter` from
    /// `"Inter", -apple-system, sans-serif`.
    public static func primary(inStack stack: String) -> String? {
        for part in stack.split(separator: ",") {
            if let name = clean(String(part)) { return name }
        }
        return nil
    }

    /// Names for weights, as people search for them.
    public static let weightWords: [String: Int] = [
        "thin": 100, "hairline": 100, "extralight": 200, "ultralight": 200, "light": 300, "regular": 400, "normal": 400,
        "book": 400, "medium": 500, "semibold": 600, "demibold": 600, "bold": 700, "extrabold": 800, "ultrabold": 800,
        "black": 900, "heavy": 900,
    ]

    /// `600` from "600", "semibold" or "bold" (700). Nil for anything else.
    public static func weight(_ word: String) -> Int? {
        if let number = Int(word), (1...1000).contains(number), number % 50 == 0 { return number }
        return weightWords[word.lowercased()]
    }
}

/// Reads the fonts and colours a page's CSS uses, from `styles.css` and the inline styles and
/// `<style>` blocks of `index.html`. Text only; nothing is fetched or run.
public enum StyleSheetReader {
    /// The declarations of a style sheet: `(property, value)`, lowercased property.
    static func declarations(in css: String) -> [(String, String)] {
        var result: [(String, String)] = []
        let withoutComments = css.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: " ", options: .regularExpression)
        // Innermost blocks hold the declarations; selectors sit outside braces.
        var blocks: [Substring] = []
        var start: String.Index?
        var index = withoutComments.startIndex
        while index < withoutComments.endIndex {
            let character = withoutComments[index]
            if character == "{" {
                start = withoutComments.index(after: index)
            } else if character == "}", let open = start {
                blocks.append(withoutComments[open..<index])
                start = nil
            }
            index = withoutComments.index(after: index)
        }
        if blocks.isEmpty, !withoutComments.contains("{") { blocks = [Substring(withoutComments)] }
        for block in blocks {
            for declaration in block.split(separator: ";") {
                guard let colon = declaration.firstIndex(of: ":") else { continue }
                let property = declaration[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let value = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !property.isEmpty, !value.isEmpty, property.count < 80 else { continue }
                result.append((property, value))
            }
        }
        return result
    }

    /// Declaration blocks, each as its declarations, so a family and its weight stay together.
    static func blocks(in css: String) -> [[(String, String)]] {
        let withoutComments = css.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: " ", options: .regularExpression)
        var result: [[(String, String)]] = []
        var start: String.Index?
        var index = withoutComments.startIndex
        while index < withoutComments.endIndex {
            let character = withoutComments[index]
            if character == "{" {
                start = withoutComments.index(after: index)
            } else if character == "}", let open = start {
                result.append(declarations(in: String(withoutComments[open..<index])))
                start = nil
            }
            index = withoutComments.index(after: index)
        }
        if result.isEmpty, !withoutComments.contains("{") { result = [declarations(in: withoutComments)] }
        return result
    }

    /// The CSS of a saved section: the style sheet plus `<style>` blocks and `style=""`
    /// attributes of the HTML, each attribute as its own block.
    public static func css(html: String?, css: String?) -> String {
        var parts: [String] = []
        if let css { parts.append(css) }
        if let html {
            for match in matches(#"<style[^>]*>([\s\S]*?)</style>"#, in: html) { parts.append(match) }
            for match in matches(#"style\s*=\s*"([^"]*)""#, in: html) { parts.append("{\(match)}") }
            for match in matches(#"style\s*=\s*'([^']*)'"#, in: html) { parts.append("{\(match)}") }
        }
        return parts.joined(separator: "\n")
    }

    /// Fonts used, most used first, with the weights each is set in.
    public static func fonts(in css: String) -> [DerivedFont] {
        let blocks = blocks(in: css)
        // Custom properties that hold a font stack, for `font-family: var(--font-sans)`.
        var variables: [String: String] = [:]
        for block in blocks {
            for (property, value) in block where property.hasPrefix("--") && property.contains("font") {
                variables[property] = value
            }
        }
        func resolve(_ value: String) -> String {
            guard let range = value.range(of: #"var\(\s*(--[A-Za-z0-9_-]+)"#, options: .regularExpression) else { return value }
            let name = value[range].replacingOccurrences(of: "var(", with: "").trimmingCharacters(in: .whitespaces)
            return variables[name] ?? value
        }

        var order: [String] = []
        var families: [String: (name: String, weights: Set<Int>, uses: Int)] = [:]
        func record(_ family: String, weight: Int?) {
            let key = FontName.key(family)
            guard !key.isEmpty else { return }
            if families[key] == nil {
                families[key] = (family, [], 0)
                order.append(key)
            }
            families[key]?.uses += 1
            if let weight { families[key]?.weights.insert(weight) }
        }

        for block in blocks {
            var family: String?
            var weights: [Int] = []
            for (property, value) in block {
                switch property {
                case "font-family":
                    family = FontName.primary(inStack: resolve(value)) ?? family
                case "font-weight":
                    weights = value.split(whereSeparator: \.isWhitespace).compactMap { FontName.weight(String($0)) }
                case "font":
                    if let parsed = shorthand(resolve(value)) {
                        family = parsed.family ?? family
                        if let weight = parsed.weight { weights = [weight] }
                    }
                default:
                    continue
                }
            }
            guard let family else { continue }
            if weights.isEmpty { record(family, weight: nil) }
            for weight in weights { record(family, weight: weight) }
        }
        return order
            .compactMap { key in families[key].map { (key, $0) } }
            .sorted { $0.1.uses > $1.1.uses }
            .map { DerivedFont(family: $0.1.name, weights: $0.1.weights.sorted()) }
    }

    /// `font: italic 600 16px/1.5 "Inter", sans-serif`: the weight and the first family.
    static func shorthand(_ value: String) -> (weight: Int?, family: String?)? {
        guard let size = value.range(of: #"(^|\s)[0-9.]+(px|rem|em|pt|%|vw|vh)(/\S+)?\s"#, options: .regularExpression) else { return nil }
        let before = value[..<size.lowerBound]
        let weight = before.split(whereSeparator: \.isWhitespace).compactMap { FontName.weight(String($0)) }.last
        let family = FontName.primary(inStack: String(value[size.upperBound...]))
        return (weight, family)
    }

    /// Colours the CSS sets, most used first, with how often each appears.
    public static func colours(in css: String) -> [(hex: String, count: Int)] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for (property, value) in declarations(in: css) {
            guard property.contains("color") || property.contains("background") || property.contains("border")
                || property.contains("fill") || property.contains("stroke") || property.contains("shadow")
                || property.contains("outline") || property.hasPrefix("--") else { continue }
            for hex in colourValues(in: value) {
                if counts[hex] == nil { order.append(hex) }
                counts[hex, default: 0] += 1
            }
        }
        return order.map { ($0, counts[$0] ?? 0) }.sorted { $0.count > $1.count }
    }

    /// Hex, `rgb()` and `hsl()` colours in one CSS value, as `#RRGGBB`. Mostly transparent
    /// colours are left out.
    static func colourValues(in value: String) -> [String] {
        var result: [String] = []
        for match in matches(#"#([0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})(?![0-9a-zA-Z_-])"#, in: value) {
            if match.count == 8, let alpha = UInt8(match.suffix(2), radix: 16), alpha < 26 { continue }
            if match.count == 4, let alpha = UInt8(String(repeating: String(match.suffix(1)), count: 2), radix: 16), alpha < 26 { continue }
            if let hex = OKLab.canonicalHex(match) { result.append(hex) }
        }
        for match in matches(#"rgba?\(([^)]*)\)"#, in: value) {
            let numbers = numbers(in: match)
            guard numbers.count >= 3 else { continue }
            if numbers.count >= 4, numbers[3] < 0.1 { continue }
            let channels = numbers.prefix(3).map { min(max($0, 0), 255) / 255 }
            result.append(OKLab(red: channels[0], green: channels[1], blue: channels[2]).hex)
        }
        for match in matches(#"hsla?\(([^)]*)\)"#, in: value) {
            let numbers = numbers(in: match)
            guard numbers.count >= 3 else { continue }
            if numbers.count >= 4, numbers[3] < 0.1 { continue }
            let (r, g, b) = hslToRGB(h: numbers[0], s: numbers[1] / 100, l: numbers[2] / 100)
            result.append(OKLab(red: r, green: g, blue: b).hex)
        }
        return result
    }

    private static func numbers(in text: String) -> [Double] {
        text.split(whereSeparator: { ", /".contains($0) }).compactMap { part in
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.hasSuffix("%") { return Double(trimmed.dropLast()).map { $0 } }
            return Double(trimmed.replacingOccurrences(of: "deg", with: ""))
        }
    }

    private static func hslToRGB(h: Double, s: Double, l: Double) -> (Double, Double, Double) {
        let c = (1 - abs(2 * l - 1)) * s
        let hp = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (Double, Double, Double)
        switch hp {
        case ..<1: (r, g, b) = (c, x, 0)
        case ..<2: (r, g, b) = (x, c, 0)
        case ..<3: (r, g, b) = (0, c, x)
        case ..<4: (r, g, b) = (0, x, c)
        case ..<5: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        let m = l - c / 2
        return (min(max(r + m, 0), 1), min(max(g + m, 0), 1), min(max(b + m, 0), 1))
    }

    /// First capture group of every match.
    static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard match.numberOfRanges > 1, let group = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[group])
        }
    }
}
