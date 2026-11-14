import Foundation

/// Exports for colour saves: CSS variables, Tailwind theme, JSON tokens,
/// Figma variables and Adobe swatches (docs/spec.md, section 4).
public enum ColourExport: String, CaseIterable, Sendable, Identifiable {
    case css, tailwind, json, figma, ase

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .css: "CSS variables"
        case .tailwind: "Tailwind theme"
        case .json: "JSON tokens"
        case .figma: "Figma variables"
        case .ase: "Adobe swatches"
        }
    }

    /// File extension, or nil when the export goes to the clipboard.
    public var fileExtension: String? {
        switch self {
        case .css: "css"
        case .tailwind: "js"
        case .json: "json"
        case .figma: nil
        case .ase: "ase"
        }
    }
}

public enum ColourExporter {
    /// Unique, CSS safe names: the colour name, else its role, else `colour-N`.
    public static func tokenNames(_ colours: [Save.Colour]) -> [String] {
        var used: [String: Int] = [:]
        return colours.enumerated().map { index, colour in
            let base = [colour.name, colour.role].compactMap { $0 }.map { FolderNames.slug($0, maxLength: 40) }.first { !$0.isEmpty } ?? "colour-\(index + 1)"
            let seen = used[base, default: 0]
            used[base] = seen + 1
            return seen == 0 ? base : "\(base)-\(seen + 1)"
        }
    }

    public static func css(_ colours: [Save.Colour], title: String? = nil) -> String {
        let names = tokenNames(colours)
        var lines: [String] = []
        if let title { lines.append("/* \(title). Exported by CreativeVault. */") }
        lines.append(":root {")
        for (name, colour) in zip(names, colours) {
            lines.append("  --\(name): \(colour.hex.uppercased());")
        }
        lines.append("}")
        return lines.joined(separator: "\n") + "\n"
    }

    public static func tailwind(_ colours: [Save.Colour], title: String? = nil) -> String {
        let names = tokenNames(colours)
        var lines: [String] = []
        if let title { lines.append("/** \(title). Exported by CreativeVault. */") }
        lines.append("module.exports = {")
        lines.append("  theme: {")
        lines.append("    extend: {")
        lines.append("      colors: {")
        for (name, colour) in zip(names, colours) {
            lines.append("        '\(name)': '\(colour.hex.uppercased())',")
        }
        lines.append("      },")
        lines.append("    },")
        lines.append("  },")
        lines.append("};")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Design Tokens Community Group format, read by Figma, Tokens Studio and Style Dictionary.
    public static func jsonTokens(_ colours: [Save.Colour]) -> String {
        let names = tokenNames(colours)
        var group: [String: Any] = [:]
        for (name, colour) in zip(names, colours) {
            var token: [String: Any] = ["$type": "color", "$value": colour.hex.uppercased()]
            if let role = colour.role { token["$description"] = role }
            group[name] = token
        }
        let data = (try? JSONSerialization.data(withJSONObject: ["colour": group], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    /// Copied to the clipboard and pasted into Figma's variables import.
    public static func figmaVariables(_ colours: [Save.Colour]) -> String {
        jsonTokens(colours)
    }

    /// Adobe Swatch Exchange (.ase), version 1.0, RGB global colours.
    public static func ase(_ colours: [Save.Colour]) -> Data {
        let names = tokenNames(colours)
        var data = Data("ASEF".utf8)
        data.appendBigEndian(UInt16(1))
        data.appendBigEndian(UInt16(0))
        data.appendBigEndian(UInt32(colours.count))
        for (name, colour) in zip(names, colours) {
            guard let (r, g, b) = HexColour.components(colour.hex) else { continue }
            var block = Data()
            let utf16 = Array(name.utf16) + [0]
            block.appendBigEndian(UInt16(utf16.count))
            for unit in utf16 { block.appendBigEndian(unit) }
            block.append(contentsOf: Array("RGB ".utf8))
            for value in [r, g, b] { block.appendBigEndian(Float32(value).bitPattern) }
            block.appendBigEndian(UInt16(0)) // global colour
            data.appendBigEndian(UInt16(0x0001)) // colour entry
            data.appendBigEndian(UInt32(block.count))
            data.append(block)
        }
        return data
    }

    public static func export(_ format: ColourExport, colours: [Save.Colour], title: String) -> Data {
        switch format {
        case .css: Data(css(colours, title: title).utf8)
        case .tailwind: Data(tailwind(colours, title: title).utf8)
        case .json: Data(jsonTokens(colours).utf8)
        case .figma: Data(figmaVariables(colours).utf8)
        case .ase: ase(colours)
        }
    }
}

/// Fonts as CSS: `@font-face` rules for saved font files plus a class per family.
public enum FontExporter {
    /// CSS for one family, for "Copy CSS" on a font row.
    public static func cssSnippet(_ font: Save.FontInfo) -> String {
        var lines = ["font-family: \"\(font.family)\", \(fallbackStack(for: font.family));"]
        if let weight = font.weights?.first { lines.append("font-weight: \(weight);") }
        return lines.joined(separator: "\n")
    }

    /// A stylesheet for all fonts of a save. `fontFiles` are paths relative to the stylesheet.
    public static func css(fonts: [Save.FontInfo], fontFiles: [String], title: String? = nil) -> String {
        var blocks: [String] = []
        if let title { blocks.append("/* \(title). Exported by CreativeVault. Check each font licence before you use it. */") }
        for file in fontFiles {
            let name = (file as NSString).lastPathComponent
            let family = family(forFile: name, among: fonts)
            var rule = ["@font-face {", "  font-family: \"\(family)\";", "  src: url(\"\(file)\") format(\"\(format(ofFile: name))\");"]
            if let weight = weight(fromFileName: name) { rule.append("  font-weight: \(weight);") }
            if name.lowercased().contains("italic") { rule.append("  font-style: italic;") }
            rule.append("  font-display: swap;")
            rule.append("}")
            blocks.append(rule.joined(separator: "\n"))
        }
        for font in fonts {
            let className = FolderNames.slug(font.family)
            var rule = [".font-\(className.isEmpty ? "family" : className) {", "  font-family: \"\(font.family)\", \(fallbackStack(for: font.family));"]
            if let usage = font.usage { rule.insert("/* \(usage) */", at: 0) }
            rule.append("}")
            blocks.append(rule.joined(separator: "\n"))
        }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    static func fallbackStack(for family: String) -> String {
        family.lowercased().contains("mono") ? "ui-monospace, monospace" : "system-ui, sans-serif"
    }

    /// Matches a file like `GeistMono-Regular.woff2` to the family `Geist Mono`. Longest match wins.
    public static func family(forFile name: String, among fonts: [Save.FontInfo]) -> String {
        let compact = name.lowercased().filter { $0.isLetter || $0.isNumber }
        let match = fonts
            .filter { compact.hasPrefix($0.family.lowercased().filter { $0.isLetter || $0.isNumber }) }
            .max { $0.family.count < $1.family.count }
        if let match { return match.family }
        let stem = (name as NSString).deletingPathExtension
        return String(stem.split(separator: "-").first ?? Substring(stem))
    }

    static func format(ofFile name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "woff2": "woff2"
        case "woff": "woff"
        case "otf": "opentype"
        default: "truetype"
        }
    }

    static func weight(fromFileName name: String) -> Int? {
        let stem = (name as NSString).deletingPathExtension.lowercased()
        for token in stem.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            if let number = Int(token), (100...900).contains(number), number % 100 == 0 { return number }
        }
        let names: [(String, Int)] = [
            ("extralight", 200), ("ultralight", 200), ("semibold", 600), ("demibold", 600), ("extrabold", 800),
            ("ultrabold", 800), ("thin", 100), ("light", 300), ("regular", 400), ("medium", 500), ("bold", 700), ("black", 900), ("heavy", 900),
        ]
        for (word, weight) in names where stem.contains(word) { return weight }
        return nil
    }
}

extension Data {
    mutating func appendBigEndian<T: FixedWidthInteger>(_ value: T) {
        var big = value.bigEndian
        Swift.withUnsafeBytes(of: &big) { append(contentsOf: $0) }
    }
}
