import CoreGraphics
import Foundation

/// A colour in sRGB, each channel from 0 to 1.
public struct RGBA: Equatable, Sendable, Hashable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public static let white = RGBA(r: 1, g: 1, b: 1)
    public static let placeholder = RGBA(r: 0xD9 / 255, g: 0xD9 / 255, b: 0xD9 / 255)

    /// `#RRGGBB`, upper case, alpha left out.
    public var hex: String {
        func byte(_ v: Double) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    /// `rgba(r, g, b, a)` with bytes, for CSS.
    public var cssRGBA: String {
        func byte(_ v: Double) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return "rgba(\(byte(r)), \(byte(g)), \(byte(b)), \(SVGNumber.format(a)))"
    }

    public var isOpaque: Bool { a >= 0.999 }
}

/// Numbers in generated SVG: at most two decimals, trailing zeros trimmed.
public enum SVGNumber {
    public static func format(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let rounded = (value * 100).rounded() / 100
        if rounded == 0 { return "0" }
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}

/// Splitting CSS values on top level separators.
enum CSSSplit {
    /// Splits on a separator outside parentheses and quotes.
    static func top(_ value: String, separator: Character) -> [String] {
        var parts: [String] = []
        var depth = 0
        var quote: Character?
        var current = ""
        for ch in value {
            if let q = quote {
                current.append(ch)
                if ch == q { quote = nil }
                continue
            }
            switch ch {
            case "\"", "'": quote = ch; current.append(ch)
            case "(": depth += 1; current.append(ch)
            case ")": depth = max(0, depth - 1); current.append(ch)
            default:
                if ch == separator && depth == 0 {
                    parts.append(current)
                    current = ""
                } else {
                    current.append(ch)
                }
            }
        }
        parts.append(current)
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Splits on whitespace outside parentheses.
    static func words(_ value: String) -> [String] {
        var parts: [String] = []
        var depth = 0
        var current = ""
        for ch in value {
            if ch == "(" { depth += 1 }
            if ch == ")" { depth = max(0, depth - 1) }
            if ch.isWhitespace && depth == 0 {
                if !current.isEmpty { parts.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    /// The inside of `name(...)`, or nil.
    static func function(_ value: String, names: [String]) -> (name: String, body: String)? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard let open = trimmed.firstIndex(of: "("), trimmed.hasSuffix(")") else { return nil }
        let name = trimmed[..<open].lowercased()
        guard names.contains(name) else { return nil }
        return (name, String(trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)]))
    }
}

/// CSS lengths as computed values give them.
public enum CSSLength {
    /// Pixels from `12px`, `0`, or a percentage of `base`. Nil for `auto`, `normal` and others.
    public static func px(_ value: String, base: Double? = nil) -> Double? {
        let v = value.trimmingCharacters(in: .whitespaces).lowercased()
        if v == "0" { return 0 }
        if v.hasSuffix("px"), let n = Double(v.dropLast(2)) { return n }
        if v.hasSuffix("%"), let n = Double(v.dropLast()) { return base.map { $0 * n / 100 } }
        if let n = Double(v) { return n }
        return nil
    }
}

/// Colour parsing for computed values: `rgb()`, `rgba()`, hex, `color(srgb ...)`,
/// `color(display-p3 ...)`, `oklch()`, `oklab()`, `lab()`, `lch()`. Wide gamut colours are
/// converted to sRGB and clamped.
public enum CSSColour {
    public static func parse(_ value: String) -> RGBA? {
        let v = value.trimmingCharacters(in: .whitespaces).lowercased()
        if v.isEmpty { return nil }
        if v == "transparent" { return RGBA(r: 0, g: 0, b: 0, a: 0) }
        if v == "black" { return RGBA(r: 0, g: 0, b: 0) }
        if v == "white" { return RGBA.white }
        if v.hasPrefix("#") { return hex(String(v.dropFirst())) }
        guard let (name, body) = CSSSplit.function(v, names: ["rgb", "rgba", "color", "oklch", "oklab", "lab", "lch", "hsl", "hsla"]) else { return nil }
        let (channels, alpha) = components(body)
        switch name {
        case "rgb", "rgba":
            guard channels.count >= 3 else { return nil }
            let c = channels.prefix(3).map { number($0, percentOf: 255) }
            guard c.allSatisfy({ $0 != nil }) else { return nil }
            let a = alpha ?? (channels.count >= 4 ? channels[3] : nil)
            return RGBA(r: c[0]! / 255, g: c[1]! / 255, b: c[2]! / 255, a: alphaValue(a))
        case "hsl", "hsla":
            guard channels.count >= 3, let h = number(channels[0].replacingOccurrences(of: "deg", with: ""), percentOf: 1),
                  let s = number(channels[1], percentOf: 100), let l = number(channels[2], percentOf: 100) else { return nil }
            let a = alpha ?? (channels.count >= 4 ? channels[3] : nil)
            return hsl(h: h, s: s / 100, l: l / 100, a: alphaValue(a))
        case "color":
            guard channels.count >= 4 else { return nil }
            let space = channels[0]
            let c = channels[1...3].map { number($0, percentOf: 1) }
            guard c.allSatisfy({ $0 != nil }) else { return nil }
            let a = alphaValue(alpha)
            switch space {
            case "srgb": return clamped(c[0]!, c[1]!, c[2]!, a)
            case "srgb-linear": return clamped(encode(c[0]!), encode(c[1]!), encode(c[2]!), a)
            case "display-p3":
                let lin = [decode(c[0]!), decode(c[1]!), decode(c[2]!)]
                let r = 1.2249401 * lin[0] - 0.2249404 * lin[1]
                let g = -0.0420569 * lin[0] + 1.0420571 * lin[1]
                let b = -0.0196376 * lin[0] - 0.0786361 * lin[1] + 1.0982735 * lin[2]
                return clamped(encode(r), encode(g), encode(b), a)
            default: return nil
            }
        case "oklab", "oklch":
            guard channels.count >= 3, let l = number(channels[0], percentOf: 1),
                  let x = number(channels[1], percentOf: 0.4), let y = number(channels[2], percentOf: name == "oklab" ? 0.4 : 360) else { return nil }
            var A = x, B = y
            if name == "oklch" {
                let hue = y * .pi / 180
                A = x * cos(hue)
                B = x * sin(hue)
            }
            return oklab(l, A, B, alphaValue(alpha))
        case "lab", "lch":
            guard channels.count >= 3, let l = number(channels[0], percentOf: 100),
                  let x = number(channels[1], percentOf: name == "lab" ? 125 : 150), let y = number(channels[2], percentOf: name == "lab" ? 125 : 360) else { return nil }
            var A = x, B = y
            if name == "lch" {
                let hue = y * .pi / 180
                A = x * cos(hue)
                B = x * sin(hue)
            }
            return lab(l, A, B, alphaValue(alpha))
        default:
            return nil
        }
    }

    /// Channels and the alpha after `/`, from either comma or space syntax.
    private static func components(_ body: String) -> ([String], String?) {
        let parts = body.split(separator: "/", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
        let channels = parts[0].replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
        return (channels, parts.count > 1 ? parts[1] : nil)
    }

    private static func number(_ text: String, percentOf full: Double) -> Double? {
        if text == "none" { return 0 }
        if text.hasSuffix("%"), let n = Double(text.dropLast()) { return n / 100 * full }
        if text.hasSuffix("deg"), let n = Double(text.dropLast(3)) { return n }
        return Double(text)
    }

    private static func alphaValue(_ text: String?) -> Double {
        guard let text else { return 1 }
        return min(1, max(0, number(text, percentOf: 1) ?? 1))
    }

    private static func clamped(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> RGBA {
        RGBA(r: min(1, max(0, r)), g: min(1, max(0, g)), b: min(1, max(0, b)), a: a)
    }

    static func decode(_ c: Double) -> Double {
        let sign: Double = c < 0 ? -1 : 1
        let v = abs(c)
        return sign * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4))
    }

    static func encode(_ c: Double) -> Double {
        let sign: Double = c < 0 ? -1 : 1
        let v = abs(c)
        return sign * (v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055)
    }

    private static func oklab(_ L: Double, _ a: Double, _ b: Double, _ alpha: Double) -> RGBA {
        let l_ = L + 0.3963377774 * a + 0.2158037573 * b
        let m_ = L - 0.1055613458 * a - 0.0638541728 * b
        let s_ = L - 0.0894841775 * a - 1.2914855480 * b
        let l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_
        let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let bl = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        return clamped(encode(r), encode(g), encode(bl), alpha)
    }

    /// CIE Lab (D50) to sRGB, as CSS Color 4 does it.
    private static func lab(_ L: Double, _ a: Double, _ b: Double, _ alpha: Double) -> RGBA {
        let kappa = 24389.0 / 27, epsilon = 216.0 / 24389
        let fy = (L + 16) / 116, fx = a / 500 + fy, fz = fy - b / 200
        let xr = pow(fx, 3) > epsilon ? pow(fx, 3) : (116 * fx - 16) / kappa
        let yr = L > kappa * epsilon ? pow((L + 16) / 116, 3) : L / kappa
        let zr = pow(fz, 3) > epsilon ? pow(fz, 3) : (116 * fz - 16) / kappa
        let white = [0.3457 / 0.3585, 1.0, (1.0 - 0.3457 - 0.3585) / 0.3585]
        let X = xr * white[0], Y = yr * white[1], Z = zr * white[2]
        // D50 to D65 (Bradford), then XYZ to linear sRGB.
        let x65 = 0.955473421488075 * X - 0.02309845494876471 * Y + 0.06325924320057072 * Z
        let y65 = -0.0283697093338637 * X + 1.0099953980813041 * Y + 0.021041441191917323 * Z
        let z65 = 0.012314014864481998 * X - 0.020507649298898964 * Y + 1.330365926242124 * Z
        let r = 3.2409699419045226 * x65 - 1.537383177570094 * y65 - 0.4986107602930034 * z65
        let g = -0.9692436362808796 * x65 + 1.8759675015077202 * y65 + 0.04155505740717559 * z65
        let bl = 0.05563007969699366 * x65 - 0.20397695888897652 * y65 + 1.0569715142428786 * z65
        return clamped(encode(r), encode(g), encode(bl), alpha)
    }

    private static func hsl(h: Double, s: Double, l: Double, a: Double) -> RGBA {
        func f(_ n: Double) -> Double {
            let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
            let amount = s * min(l, 1 - l)
            return l - amount * max(-1, min(k - 3, 9 - k, 1))
        }
        return clamped(f(0), f(8), f(4), a)
    }

    private static func hex(_ text: String) -> RGBA? {
        let digits = Array(text)
        func value(_ s: String) -> Double? { UInt8(s, radix: 16).map { Double($0) / 255 } }
        switch digits.count {
        case 3, 4:
            let c = digits.map { value(String([$0, $0])) }
            guard c.allSatisfy({ $0 != nil }) else { return nil }
            return RGBA(r: c[0]!, g: c[1]!, b: c[2]!, a: c.count == 4 ? c[3]! : 1)
        case 6, 8:
            let c = stride(from: 0, to: digits.count, by: 2).map { value(String(digits[$0...$0 + 1])) }
            guard c.allSatisfy({ $0 != nil }) else { return nil }
            return RGBA(r: c[0]!, g: c[1]!, b: c[2]!, a: c.count == 4 ? c[3]! : 1)
        default:
            return nil
        }
    }
}

/// Corner radii of a box, in pixels, scaled down the way CSS does when they overlap.
public struct CSSRadii: Equatable, Sendable {
    public var topLeft: CGSize
    public var topRight: CGSize
    public var bottomRight: CGSize
    public var bottomLeft: CGSize

    public init(topLeft: CGSize = .zero, topRight: CGSize = .zero, bottomRight: CGSize = .zero, bottomLeft: CGSize = .zero) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    public static let zero = CSSRadii()

    /// From the four computed `border-*-radius` values (each `Rpx` or `Xpx Ypx`, maybe `%`).
    public static func resolve(topLeft: String, topRight: String, bottomRight: String, bottomLeft: String, size: CGSize) -> CSSRadii {
        func corner(_ value: String) -> CGSize {
            let parts = value.split(separator: " ").map(String.init)
            guard let first = parts.first else { return .zero }
            let x = CSSLength.px(first, base: size.width) ?? 0
            let y = parts.count > 1 ? (CSSLength.px(parts[1], base: size.height) ?? 0) : (first.hasSuffix("%") ? (CSSLength.px(first, base: size.height) ?? 0) : x)
            return CGSize(width: max(0, x), height: max(0, y))
        }
        var radii = CSSRadii(topLeft: corner(topLeft), topRight: corner(topRight), bottomRight: corner(bottomRight), bottomLeft: corner(bottomLeft))
        // Corner overlap: one factor for all corners, the smallest side over radii ratio.
        var f = 1.0
        func limit(_ side: Double, _ sum: Double) { if sum > 0 { f = min(f, side / sum) } }
        limit(size.width, radii.topLeft.width + radii.topRight.width)
        limit(size.width, radii.bottomLeft.width + radii.bottomRight.width)
        limit(size.height, radii.topLeft.height + radii.bottomLeft.height)
        limit(size.height, radii.topRight.height + radii.bottomRight.height)
        if f < 1 { radii = radii.scaled(f) }
        return radii
    }

    public static func of(_ element: DesignLayout.Element, size: CGSize) -> CSSRadii {
        resolve(topLeft: element.style("border-top-left-radius"), topRight: element.style("border-top-right-radius"),
                bottomRight: element.style("border-bottom-right-radius"), bottomLeft: element.style("border-bottom-left-radius"), size: size)
    }

    func scaled(_ f: Double) -> CSSRadii {
        CSSRadii(topLeft: CGSize(width: topLeft.width * f, height: topLeft.height * f),
                 topRight: CGSize(width: topRight.width * f, height: topRight.height * f),
                 bottomRight: CGSize(width: bottomRight.width * f, height: bottomRight.height * f),
                 bottomLeft: CGSize(width: bottomLeft.width * f, height: bottomLeft.height * f))
    }

    public var isZero: Bool { [topLeft, topRight, bottomRight, bottomLeft].allSatisfy { $0.width < 0.01 || $0.height < 0.01 } }

    /// True when all four corners are the same circle or ellipse: an `<rect rx ry>` draws it.
    public var isUniform: Bool {
        let all = [topLeft, topRight, bottomRight, bottomLeft]
        return all.allSatisfy { abs($0.width - topLeft.width) < 0.01 && abs($0.height - topLeft.height) < 0.01 }
    }

    /// The radii inside insets (top, right, bottom, left), as for the padding box.
    public func inset(top: Double, right: Double, bottom: Double, left: Double) -> CSSRadii {
        CSSRadii(topLeft: CGSize(width: max(0, topLeft.width - left), height: max(0, topLeft.height - top)),
                 topRight: CGSize(width: max(0, topRight.width - right), height: max(0, topRight.height - top)),
                 bottomRight: CGSize(width: max(0, bottomRight.width - right), height: max(0, bottomRight.height - bottom)),
                 bottomLeft: CGSize(width: max(0, bottomLeft.width - left), height: max(0, bottomLeft.height - bottom)))
    }

    /// The largest corner, to know how far in a corner reaches.
    public var largest: Double {
        [topLeft, topRight, bottomRight, bottomLeft].map { max($0.width, $0.height) }.max() ?? 0
    }
}

/// One box shadow.
public struct CSSShadow: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var blur: Double
    public var spread: Double
    public var colour: RGBA
    public var inset: Bool

    /// The shadows of a computed `box-shadow` list.
    public static func parse(_ value: String) -> [CSSShadow] {
        let v = value.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty, v != "none" else { return [] }
        return CSSSplit.top(v, separator: ",").compactMap { part in
            var lengths: [Double] = []
            var colour: RGBA?
            var inset = false
            for word in CSSSplit.words(part) {
                if word.lowercased() == "inset" { inset = true }
                else if let n = CSSLength.px(word) { lengths.append(n) }
                else if let c = CSSColour.parse(word) { colour = c }
            }
            guard lengths.count >= 2 else { return nil }
            return CSSShadow(x: lengths[0], y: lengths[1], blur: lengths.count > 2 ? max(0, lengths[2]) : 0,
                             spread: lengths.count > 3 ? lengths[3] : 0, colour: colour ?? RGBA(r: 0, g: 0, b: 0), inset: inset)
        }
    }
}

/// The reach of a preview's shadow pad, a port of the extension's `shadowExtents` and
/// `symmetric` (`apps/extension/src/shared/crop.ts`).
public enum PreviewGeometry {
    public struct Insets: Equatable, Sendable {
        public var top, right, bottom, left: Double
        public init(top: Double, right: Double, bottom: Double, left: Double) {
            self.top = top
            self.right = right
            self.bottom = bottom
            self.left = left
        }
    }

    /// How far the outer shadows reach past the border box, rounded up.
    public static func shadowExtents(_ boxShadow: String?) -> Insets {
        var out = Insets(top: 0, right: 0, bottom: 0, left: 0)
        guard let boxShadow, !boxShadow.isEmpty, boxShadow != "none" else { return out }
        for part in CSSSplit.top(boxShadow, separator: ",") {
            if part.range(of: #"\binset\b"#, options: .regularExpression) != nil { continue }
            let withoutFunctions = part.replacingOccurrences(of: #"[a-zA-Z-]+\([^)]*\)"#, with: " ", options: .regularExpression)
            let numbers = matches(#"-?\d*\.?\d+(?:px)?"#, in: withoutFunctions).compactMap { Double($0.replacingOccurrences(of: "px", with: "")) }
            guard numbers.count >= 2 else { continue }
            let x = numbers[0], y = numbers[1]
            let blur = numbers.count > 2 ? numbers[2] : 0, spread = numbers.count > 3 ? numbers[3] : 0
            let reach = max(0, blur) + spread
            out.left = max(out.left, reach - x)
            out.right = max(out.right, reach + x)
            out.top = max(out.top, reach - y)
            out.bottom = max(out.bottom, reach + y)
        }
        return Insets(top: ceil(max(0, out.top)), right: ceil(max(0, out.right)), bottom: ceil(max(0, out.bottom)), left: ceil(max(0, out.left)))
    }

    public static func symmetric(_ i: Insets) -> Insets {
        let h = max(i.left, i.right), v = max(i.top, i.bottom)
        return Insets(top: v, right: h, bottom: v, left: h)
    }

    /// The pad around the part in its preview: (horizontal, vertical).
    public static func pad(boxShadow: String?) -> (h: Double, v: Double) {
        let s = symmetric(shadowExtents(boxShadow))
        return (s.left, s.top)
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }
}

/// Gradients from computed `background-image` layers, placed in user space on a box.
public struct CSSGradient: Equatable, Sendable {
    public struct Stop: Equatable, Sendable {
        public var offset: Double
        public var colour: RGBA
    }

    public enum Kind: Equatable, Sendable {
        case linear(x1: Double, y1: Double, x2: Double, y2: Double)
        /// A circle of radius `r` at (cx, cy), stretched vertically by `ry / r`.
        case radial(cx: Double, cy: Double, r: Double, ry: Double)
    }

    public var kind: Kind
    public var stops: [Stop]

    /// A linear or radial gradient on `box`, or nil for repeating, conic and anything that does
    /// not parse.
    public static func parse(_ value: String, box: CGRect) -> CSSGradient? {
        if let f = CSSSplit.function(value, names: ["linear-gradient"]) { return linear(f.body, box: box) }
        if let f = CSSSplit.function(value, names: ["radial-gradient"]) { return radial(f.body, box: box) }
        return nil
    }

    /// The angle in degrees of a linear gradient's first argument, or nil when it is a stop.
    static func angle(_ text: String, size: CGSize) -> Double? {
        let t = text.lowercased().trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("to ") {
            let words = Set(t.dropFirst(3).split(separator: " ").map(String.init))
            let corner = atan2(size.height, size.width) * 180 / .pi
            switch words {
            case ["top"]: return 0
            case ["right"]: return 90
            case ["bottom"]: return 180
            case ["left"]: return 270
            case ["top", "right"]: return corner
            case ["bottom", "right"]: return 180 - corner
            case ["bottom", "left"]: return 180 + corner
            case ["top", "left"]: return 360 - corner
            default: return nil
            }
        }
        for (unit, factor) in [("deg", 1.0), ("grad", 0.9), ("rad", 180 / Double.pi), ("turn", 360.0)] where t.hasSuffix(unit) {
            if let n = Double(t.dropLast(unit.count)) { return n * factor }
        }
        if t == "0" { return 0 }
        return nil
    }

    private static func linear(_ body: String, box: CGRect) -> CSSGradient? {
        var args = CSSSplit.top(body, separator: ",")
        guard !args.isEmpty else { return nil }
        var degrees = 180.0
        if let a = angle(args[0], size: box.size) {
            degrees = a
            args.removeFirst()
        }
        let theta = degrees * .pi / 180
        let w = box.width, h = box.height
        let length = abs(w * sin(theta)) + abs(h * cos(theta))
        guard length > 0 else { return nil }
        guard var stops = parseStops(args, length: length) else { return nil }
        let cx = box.midX, cy = box.midY
        let dx = sin(theta), dy = -cos(theta)
        var p1 = CGPoint(x: cx - dx * length / 2, y: cy - dy * length / 2)
        var p2 = CGPoint(x: cx + dx * length / 2, y: cy + dy * length / 2)
        // Stops outside 0...1 stretch the line, since SVG clamps offsets.
        let low = min(0, stops.first?.offset ?? 0), high = max(1, stops.last?.offset ?? 1)
        if low < 0 || high > 1 {
            let a = p1, span = CGPoint(x: p2.x - p1.x, y: p2.y - p1.y)
            p1 = CGPoint(x: a.x + span.x * low, y: a.y + span.y * low)
            p2 = CGPoint(x: a.x + span.x * high, y: a.y + span.y * high)
            stops = stops.map { Stop(offset: ($0.offset - low) / (high - low), colour: $0.colour) }
        }
        return CSSGradient(kind: .linear(x1: p1.x, y1: p1.y, x2: p2.x, y2: p2.y), stops: stops)
    }

    private static func radial(_ body: String, box: CGRect) -> CSSGradient? {
        var args = CSSSplit.top(body, separator: ",")
        guard !args.isEmpty else { return nil }
        var circle = false
        var sizeKeyword = "farthest-corner"
        var explicit: [Double] = []
        var centre = CGPoint(x: box.midX, y: box.midY)
        let first = args[0].lowercased()
        let firstWords = CSSSplit.words(first)
        let isStop = firstWords.first.map { CSSColour.parse($0) != nil } ?? false
        if !isStop {
            args.removeFirst()
            var words = firstWords[...]
            var position: [String] = []
            if let at = words.firstIndex(of: "at") {
                position = Array(words[(at + 1)...])
                words = words[..<at]
            }
            var lengthWords: [String] = []
            for word in words {
                switch word {
                case "circle": circle = true
                case "ellipse": circle = false
                case "closest-side", "farthest-side", "closest-corner", "farthest-corner": sizeKeyword = word
                default: lengthWords.append(word)
                }
            }
            for (i, word) in lengthWords.enumerated() {
                guard let n = CSSLength.px(word, base: i == 0 ? box.width : box.height) else { return nil }
                explicit.append(n)
            }
            if explicit.count == 1 { circle = true }
            if !position.isEmpty { centre = Self.position(position, box: box) }
        }
        let dl = centre.x - box.minX, dr = box.maxX - centre.x, dt = centre.y - box.minY, db = box.maxY - centre.y
        var rx: Double, ry: Double
        if explicit.count == 1 {
            rx = explicit[0]; ry = rx
        } else if explicit.count >= 2 {
            rx = explicit[0]; ry = explicit[1]
        } else {
            let closeX = min(abs(dl), abs(dr)), farX = max(abs(dl), abs(dr))
            let closeY = min(abs(dt), abs(db)), farY = max(abs(dt), abs(db))
            switch (sizeKeyword, circle) {
            case ("closest-side", true): rx = min(closeX, closeY); ry = rx
            case ("closest-side", false): rx = closeX; ry = closeY
            case ("farthest-side", true): rx = max(farX, farY); ry = rx
            case ("farthest-side", false): rx = farX; ry = farY
            case ("closest-corner", true): rx = hypot(closeX, closeY); ry = rx
            case ("closest-corner", false): rx = closeX * 2.0.squareRoot(); ry = closeY * 2.0.squareRoot()
            case (_, true): rx = hypot(farX, farY); ry = rx
            default: rx = farX * 2.0.squareRoot(); ry = farY * 2.0.squareRoot()
            }
        }
        guard rx > 0, ry > 0, let stops = parseStops(args, length: rx) else { return nil }
        return CSSGradient(kind: .radial(cx: centre.x, cy: centre.y, r: rx, ry: ry), stops: stops)
    }

    static func position(_ words: [String], box: CGRect) -> CGPoint {
        func horizontal(_ w: String) -> Double? {
            switch w {
            case "left": return box.minX
            case "center": return box.midX
            case "right": return box.maxX
            default: return CSSLength.px(w, base: box.width).map { box.minX + $0 }
            }
        }
        func vertical(_ w: String) -> Double? {
            switch w {
            case "top": return box.minY
            case "center": return box.midY
            case "bottom": return box.maxY
            default: return CSSLength.px(w, base: box.height).map { box.minY + $0 }
            }
        }
        if words.count == 1 {
            let w = words[0]
            if w == "top" || w == "bottom" { return CGPoint(x: box.midX, y: vertical(w) ?? box.midY) }
            return CGPoint(x: horizontal(w) ?? box.midX, y: box.midY)
        }
        let a = words[0], b = words[1]
        if a == "top" || a == "bottom" || b == "left" || b == "right" {
            return CGPoint(x: horizontal(b) ?? box.midX, y: vertical(a) ?? box.midY)
        }
        return CGPoint(x: horizontal(a) ?? box.midX, y: vertical(b) ?? box.midY)
    }

    /// Colour stops with offsets from 0 to 1 along `length`: missing positions spread evenly,
    /// px divided by the length, each at least the one before. Colour hints are skipped.
    static func parseStops(_ args: [String], length: Double) -> [Stop]? {
        var raw: [(RGBA, Double?)] = []
        for arg in args {
            let words = CSSSplit.words(arg)
            guard let first = words.first else { continue }
            guard let colour = CSSColour.parse(first) else {
                if words.count == 1, CSSLength.px(first, base: 1) != nil || first.hasSuffix("%") { continue } // a hint
                return nil
            }
            let positions = words.dropFirst().map { position($0, length: length) }
            if positions.contains(where: { $0 == nil }) { return nil }
            if positions.isEmpty { raw.append((colour, nil)) }
            for p in positions { raw.append((colour, p)) }
        }
        guard raw.count >= 2 else { return nil }
        var offsets = raw.map(\.1)
        if offsets[0] == nil { offsets[0] = 0 }
        if offsets[offsets.count - 1] == nil { offsets[offsets.count - 1] = 1 }
        var i = 0
        while i < offsets.count {
            if offsets[i] == nil {
                let start = i - 1
                var end = i
                while offsets[end] == nil { end += 1 }
                let a = offsets[start]!, b = offsets[end]!
                for j in i..<end { offsets[j] = a + (b - a) * Double(j - start) / Double(end - start) }
                i = end
            }
            i += 1
        }
        var last = -Double.infinity
        return zip(raw, offsets).map { item, offset in
            let o = max(offset!, last)
            last = o
            return Stop(offset: o, colour: item.0)
        }
    }

    private static func position(_ text: String, length: Double) -> Double? {
        if text.hasSuffix("%"), let n = Double(text.dropLast()) { return n / 100 }
        if let px = CSSLength.px(text) { return px / length }
        return nil
    }
}

/// Fonts from computed `font-family`.
public enum CSSFont {
    static let generic: Set<String> = [
        "serif", "sans-serif", "monospace", "cursive", "fantasy", "system-ui", "ui-sans-serif", "ui-serif",
        "ui-monospace", "ui-rounded", "-apple-system", "blinkmacsystemfont", "math", "emoji", "fangsong",
        "-webkit-system-font", "-webkit-body", "-webkit-standard", "inherit", "initial",
    ]

    /// The first family that is not a generic or system name, unquoted, else "Inter".
    public static func firstFamily(_ value: String) -> String {
        for part in CSSSplit.top(value, separator: ",") {
            let name = part.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if name.isEmpty || generic.contains(name.lowercased()) { continue }
            return name
        }
        return "Inter"
    }
}

/// Background layers from computed `background-image`.
public enum CSSBackground {
    /// The layers, top first. The last one paints first.
    public static func layers(_ value: String) -> [String] {
        let v = value.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty, v != "none" else { return [] }
        return CSSSplit.top(v, separator: ",").filter { $0 != "none" }
    }
}
