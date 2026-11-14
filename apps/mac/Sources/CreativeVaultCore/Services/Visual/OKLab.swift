import Foundation

/// A colour in OKLab (Björn Ottosson, 2020): perceptual lightness `l` from 0 (black) to
/// 1 (white), and the green to red (`a`) and blue to yellow (`b`) axes. Equal distances look
/// about equally different, so "close colours" is a plain distance here, unlike in sRGB.
public struct OKLab: Hashable, Sendable, Codable {
    public var l: Double
    public var a: Double
    public var b: Double

    public init(l: Double, a: Double, b: Double) {
        self.l = l
        self.a = a
        self.b = b
    }

    /// From gamma encoded sRGB, each channel from 0 to 1.
    public init(red: Double, green: Double, blue: Double) {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = linear(red), g = linear(green), b = linear(blue)
        let lc = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let mc = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let sc = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        l = 0.2104542553 * lc + 0.7936177850 * mc - 0.0040720468 * sc
        a = 1.9779984951 * lc - 2.4285922050 * mc + 0.4505937099 * sc
        self.b = 0.0259040371 * lc + 0.7827717662 * mc - 0.8086757660 * sc
    }

    /// `#RGB`, `#RRGGBB` or `#RRGGBBAA` (alpha is ignored), with or without the `#`.
    public init?(hex: String) {
        guard let (r, g, b) = OKLab.rgb(hex: hex) else { return nil }
        self.init(red: r, green: g, blue: b)
    }

    /// How colourful: 0 for greys.
    public var chroma: Double { (a * a + b * b).squareRoot() }

    /// Hue angle in degrees, 0 to 360 (OKLCh). Meaningless for greys.
    public var hue: Double {
        let degrees = atan2(b, a) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    /// Euclidean distance, the "delta E OK". About 0.02 is just noticeable; under 0.1 reads
    /// as the same colour family.
    public func distance(to other: OKLab) -> Double {
        let dl = l - other.l, da = a - other.a, db = b - other.b
        return (dl * dl + da * da + db * db).squareRoot()
    }

    /// Back to sRGB, each channel clamped to 0...1.
    public var rgb: (Double, Double, Double) {
        let lc = l + 0.3963377774 * a + 0.2158037573 * b
        let mc = l - 0.1055613458 * a - 0.0638541728 * b
        let sc = l - 0.0894841775 * a - 1.2914855480 * b
        let lin = (lc * lc * lc, mc * mc * mc, sc * sc * sc)
        let r = 4.0767416621 * lin.0 - 3.3077115913 * lin.1 + 0.2309699292 * lin.2
        let g = -1.2684380046 * lin.0 + 2.6097574011 * lin.1 - 0.3413193965 * lin.2
        let bl = -0.0041960863 * lin.0 - 0.7034186147 * lin.1 + 1.7076147010 * lin.2
        func gamma(_ c: Double) -> Double {
            let v = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(max(c, 0), 1 / 2.4) - 0.055
            return min(max(v, 0), 1)
        }
        return (gamma(r), gamma(g), gamma(bl))
    }

    /// `#RRGGBB`, upper case.
    public var hex: String {
        let (r, g, b) = rgb
        return String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    /// Channels of a hex colour from 0 to 1. Accepts 3, 4, 6 or 8 digits, with or without `#`.
    public static func rgb(hex: String) -> (Double, Double, Double)? {
        var digits = Substring(hex.trimmingCharacters(in: .whitespaces))
        if digits.first == "#" { digits = digits.dropFirst() }
        guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        var expanded = String(digits)
        if digits.count <= 4 { expanded = digits.map { "\($0)\($0)" }.joined() }
        guard let value = UInt64(expanded.prefix(6), radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    /// `#5E6AD2` from any accepted hex spelling, or nil.
    public static func canonicalHex(_ text: String) -> String? {
        guard let (r, g, b) = rgb(hex: text) else { return nil }
        return String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}

/// How alike two colours look, for search and the reason chip.
public enum ColourCloseness {
    /// Colours further apart than this do not match a hex search.
    public static let matchDistance = 0.1

    /// 100 for the same colour, about 96 for a barely visible difference, 50 at the edge of
    /// a match. Shown as "colour 96%".
    public static func percent(distance: Double) -> Int {
        Int((100 * max(0, 1 - distance / (2 * matchDistance))).rounded())
    }
}

/// Words people use for colours: hue names, "dark", "warm", "pastel" and so on, each a test
/// on OKLCh values. English only for now.
public struct ColourWord: Sendable, Hashable {
    public enum Test: Sendable, Hashable {
        /// A colourful hue around `centre`, `width` degrees either side.
        case hue(centre: Double, width: Double, minChroma: Double, lightness: ClosedRange<Double>)
        /// Low chroma, in a lightness range.
        case neutral(lightness: ClosedRange<Double>, maxChroma: Double)
        /// Any colour in these hue, chroma and lightness ranges (brown, beige, pastel).
        case region(hues: [ClosedRange<Double>], chroma: ClosedRange<Double>, lightness: ClosedRange<Double>)
        /// The look of the whole save: most of it is in this lightness range.
        case theme(lightness: ClosedRange<Double>)
        /// The whole save is greys.
        case monochrome
    }

    public let name: String
    public let test: Test

    /// Every word, with its synonyms.
    public static let all: [String: ColourWord] = {
        var words: [String: ColourWord] = [:]
        func add(_ names: [String], _ test: Test) {
            for name in names { words[name] = ColourWord(name: names[0], test: test) }
        }
        add(["red", "crimson", "scarlet"], .hue(centre: 26, width: 16, minChroma: 0.1, lightness: 0.3...0.85))
        add(["orange"], .hue(centre: 58, width: 18, minChroma: 0.1, lightness: 0.55...1))
        add(["yellow", "gold", "golden"], .hue(centre: 100, width: 18, minChroma: 0.09, lightness: 0.72...1))
        add(["green", "lime", "emerald"], .hue(centre: 146, width: 28, minChroma: 0.06, lightness: 0.25...1))
        add(["teal", "turquoise"], .hue(centre: 186, width: 16, minChroma: 0.05, lightness: 0.3...0.9))
        add(["cyan", "aqua"], .hue(centre: 205, width: 20, minChroma: 0.05, lightness: 0.55...1))
        add(["blue", "azure", "sky"], .hue(centre: 252, width: 24, minChroma: 0.06, lightness: 0.2...0.95))
        add(["navy"], .hue(centre: 262, width: 18, minChroma: 0.05, lightness: 0.1...0.4))
        add(["indigo"], .hue(centre: 280, width: 16, minChroma: 0.08, lightness: 0.25...0.8))
        add(["purple", "violet", "lavender"], .hue(centre: 308, width: 22, minChroma: 0.07, lightness: 0.25...0.95))
        add(["magenta", "fuchsia"], .hue(centre: 333, width: 14, minChroma: 0.12, lightness: 0.4...0.9))
        add(["pink", "rose"], .hue(centre: 358, width: 22, minChroma: 0.05, lightness: 0.6...1))
        add(["brown", "tan", "chocolate"], .region(hues: [30...90], chroma: 0.04...0.15, lightness: 0.25...0.62))
        add(["beige", "cream", "sand"], .region(hues: [55...115], chroma: 0.012...0.07, lightness: 0.85...0.99))
        add(["black"], .neutral(lightness: 0...0.24, maxChroma: 0.04))
        add(["white"], .neutral(lightness: 0.95...1, maxChroma: 0.025))
        add(["grey", "gray", "silver"], .neutral(lightness: 0.24...0.95, maxChroma: 0.03))
        add(["warm"], .region(hues: [0...100, 330...360], chroma: 0.05...1, lightness: 0.3...1))
        add(["cool", "cold"], .region(hues: [150...300], chroma: 0.05...1, lightness: 0.2...1))
        add(["pastel", "soft"], .region(hues: [0...360], chroma: 0.03...0.13, lightness: 0.8...0.98))
        add(["vivid", "neon", "bright", "saturated"], .region(hues: [0...360], chroma: 0.18...1, lightness: 0.4...1))
        add(["muted", "dusty"], .region(hues: [0...360], chroma: 0.02...0.08, lightness: 0.3...0.85))
        add(["dark", "night"], .theme(lightness: 0...0.36))
        add(["light"], .theme(lightness: 0.86...1))
        add(["mono", "monochrome", "neutral", "greyscale", "grayscale"], .monochrome)
        return words
    }()

    public static func named(_ word: String) -> ColourWord? { all[word.lowercased()] }

    /// How well one colour fits, 0 (no) to 1 (right in the middle). Theme and monochrome are
    /// about the whole save, so they answer nil here.
    public func fit(_ colour: OKLab) -> Double? {
        switch test {
        case .hue(let centre, let width, let minChroma, let lightness):
            guard colour.chroma >= minChroma, lightness.contains(colour.l) else { return 0 }
            var delta = abs(colour.hue - centre).truncatingRemainder(dividingBy: 360)
            if delta > 180 { delta = 360 - delta }
            guard delta <= width else { return 0 }
            let chroma = min(1, colour.chroma / 0.15)
            return (1 - 0.4 * delta / width) * (0.7 + 0.3 * chroma)
        case .neutral(let lightness, let maxChroma):
            return colour.chroma <= maxChroma && lightness.contains(colour.l) ? 1 : 0
        case .region(let hues, let chroma, let lightness):
            guard chroma.contains(colour.chroma), lightness.contains(colour.l) else { return 0 }
            return hues.contains { $0.contains(colour.hue) } ? 1 : 0
        case .theme, .monochrome:
            return nil
        }
    }
}
