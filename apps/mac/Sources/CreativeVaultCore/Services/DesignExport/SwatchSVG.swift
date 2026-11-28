import Foundation

/// A colours save as swatches: a rounded square, its name and its hex code for each colour, six
/// to a row. Each colour is a group named after its token.
public enum SwatchSVG {
    public static let perRow = 6
    static let swatch = 96.0
    static let column = 120.0
    static let row = 160.0

    public static func make(colours: [Save.Colour], title: String) -> String? {
        guard !colours.isEmpty else { return nil }
        let names = ColourExporter.tokenNames(colours)
        let columns = min(perRow, colours.count)
        let rows = (colours.count + perRow - 1) / perRow
        let width = Double(columns - 1) * column + swatch
        let height = Double(rows - 1) * row + 140
        var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(SVGNumber.format(width))\" height=\"\(SVGNumber.format(height))\" viewBox=\"0 0 \(SVGNumber.format(width)) \(SVGNumber.format(height))\">"
        out += "<g id=\"\(SafeXML.escapeAttribute(title.isEmpty ? "Colours" : title))\">"
        for (index, (name, colour)) in zip(names, colours).enumerated() {
            let x = Double(index % perRow) * column
            let y = Double(index / perRow) * row
            let parsed = CSSColour.parse(colour.hex) ?? RGBA(r: 0, g: 0, b: 0)
            let hex = parsed.hex
            let id = SafeXML.escapeAttribute(name)
            out += "<g id=\"\(id)\">"
            out += "<rect id=\"\(id) swatch\" x=\"\(SVGNumber.format(x))\" y=\"\(SVGNumber.format(y))\" width=\"96\" height=\"96\" rx=\"12\" fill=\"\(hex)\""
            if parsed.a < 1 { out += " fill-opacity=\"\(SVGNumber.format(parsed.a))\"" }
            // A very light colour gets a hairline, so it still shows on a white canvas.
            if isVeryLight(parsed) { out += " stroke=\"#0A0A0A\" stroke-opacity=\"0.12\" stroke-width=\"1\"" }
            out += "/>"
            out += "<text id=\"\(id) name\" xml:space=\"preserve\" font-family=\"Inter\" font-size=\"14\" font-weight=\"600\" fill=\"#0A0A0A\"><tspan x=\"\(SVGNumber.format(x))\" y=\"\(SVGNumber.format(y + 116))\">\(SafeXML.escapeText(name))</tspan></text>"
            out += "<text id=\"\(id) hex\" xml:space=\"preserve\" font-family=\"Inter\" font-size=\"12\" fill=\"#5C5C5C\"><tspan x=\"\(SVGNumber.format(x))\" y=\"\(SVGNumber.format(y + 134))\">\(SafeXML.escapeText(hex))</tspan></text>"
            out += "</g>"
        }
        out += "</g></svg>"
        guard (try? SafeXML.parse(out)) != nil else { return nil }
        return out
    }

    /// Light enough to disappear on white: relative luminance above 0.9, or mostly transparent.
    static func isVeryLight(_ colour: RGBA) -> Bool {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(colour.r) + 0.7152 * linear(colour.g) + 0.0722 * linear(colour.b)
        return luminance > 0.9 || colour.a < 0.2
    }
}
