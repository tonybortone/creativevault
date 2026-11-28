import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("CSS values for layers")
struct CSSValuesTests {
    @Test("colours in every computed syntax become hex and alpha")
    func colours() {
        #expect(CSSColour.parse("rgb(10, 20, 30)")?.hex == "#0A141E")
        #expect(CSSColour.parse("rgba(0, 0, 0, 0.5)")?.a == 0.5)
        #expect(CSSColour.parse("rgba(0, 0, 0, 0)")?.a == 0)
        #expect(CSSColour.parse("rgb(255 128 0 / 25%)")?.a == 0.25)
        #expect(CSSColour.parse("#4f46e5")?.hex == "#4F46E5")
        #expect(CSSColour.parse("#fff")?.hex == "#FFFFFF")
        #expect(CSSColour.parse("transparent")?.a == 0)
        let srgb = CSSColour.parse("color(srgb 1 0.5 0 / 0.5)")
        #expect(srgb?.hex == "#FF8000" && srgb?.a == 0.5)
        // Wide gamut colours are clamped into sRGB.
        #expect(CSSColour.parse("color(display-p3 1 0 0)")?.hex == "#FF0000")
        let red = RGBA(r: 1, g: 0, b: 0)
        #expect(DesignFixtures.close(CSSColour.parse("oklch(62.8% 0.2577 29.23)"), red))
        #expect(DesignFixtures.close(CSSColour.parse("oklab(0.628 0.2249 0.1258)"), red))
        #expect(DesignFixtures.close(CSSColour.parse("lab(54.29 80.82 69.91)"), red))
        #expect(DesignFixtures.close(CSSColour.parse("lch(54.29% 106.84 40.85)"), red))
        let grey = CSSColour.parse("oklch(0.5 0 0 / 0.25)")
        #expect(grey?.hex == "#636363" && grey?.a == 0.25)
        #expect(DesignFixtures.close(CSSColour.parse("lch(50 0 0)"), RGBA(r: 119 / 255, g: 119 / 255, b: 119 / 255), tolerance: 1.5 / 255))
        #expect(CSSColour.parse("lab(100 0 0)")?.hex == "#FFFFFF")
        #expect(CSSColour.parse("currentcolor") == nil)
    }

    @Test("percent radii resolve against width and height, and overlapping radii scale down together")
    func radii() {
        let half = CSSRadii.resolve(topLeft: "50%", topRight: "50%", bottomRight: "50%", bottomLeft: "50%", size: CGSize(width: 200, height: 100))
        #expect(half.topLeft == CGSize(width: 100, height: 50))
        #expect(half.isUniform && !half.isZero)
        let pill = CSSRadii.resolve(topLeft: "999px", topRight: "999px", bottomRight: "999px", bottomLeft: "999px", size: CGSize(width: 146, height: 40))
        #expect(abs(pill.topLeft.width - 20) < 0.001 && abs(pill.topLeft.height - 20) < 0.001)
        let mixed = CSSRadii.resolve(topLeft: "10px 20px", topRight: "0px", bottomRight: "4px", bottomLeft: "0px", size: CGSize(width: 100, height: 100))
        #expect(mixed.topLeft == CGSize(width: 10, height: 20))
        #expect(!mixed.isUniform)
        #expect(CSSRadii.resolve(topLeft: "0px", topRight: "0px", bottomRight: "0px", bottomLeft: "0px", size: CGSize(width: 10, height: 10)).isZero)
    }

    @Test("box shadow lists with inset shadows and colours that hold commas")
    func shadows() {
        let list = CSSShadow.parse("rgba(0, 0, 0, 0.08) 0px 4px 12px 0px, rgb(255, 255, 255) 0px 0px 0px 1px inset")
        #expect(list.count == 2)
        #expect(list[0] == CSSShadow(x: 0, y: 4, blur: 12, spread: 0, colour: RGBA(r: 0, g: 0, b: 0, a: 0.08), inset: false))
        #expect(list[1].inset && list[1].spread == 1 && list[1].colour.hex == "#FFFFFF")
        #expect(CSSShadow.parse("none").isEmpty)
        let modern = CSSShadow.parse("color(srgb 0 0 0 / 0.2) 2px 2px 4px 0px")
        #expect(modern.first?.colour.a == 0.2 && modern.first?.blur == 4)
    }

    @Test("the preview pad matches the extension's own crop tests")
    func previewPad() {
        typealias I = PreviewGeometry.Insets
        #expect(PreviewGeometry.shadowExtents("none") == I(top: 0, right: 0, bottom: 0, left: 0))
        #expect(PreviewGeometry.shadowExtents(nil) == I(top: 0, right: 0, bottom: 0, left: 0))
        #expect(PreviewGeometry.shadowExtents("rgba(0, 0, 0, 0.1) 0px 4px 12px 0px") == I(top: 8, right: 12, bottom: 16, left: 12))
        #expect(PreviewGeometry.shadowExtents("rgb(0, 0, 0) 0px 0px 10px 4px") == I(top: 14, right: 14, bottom: 14, left: 14))
        #expect(PreviewGeometry.shadowExtents("rgb(0, 0, 0) 0px 20px 24px -8px") == I(top: 0, right: 16, bottom: 36, left: 16))
        let several = "rgba(0, 0, 0, 0.05) 0px 1px 2px 0px, rgba(0, 0, 0, 0.12) -6px 8px 30px 0px, rgb(255, 255, 255) 0px 0px 40px 0px inset"
        #expect(PreviewGeometry.shadowExtents(several) == I(top: 22, right: 24, bottom: 38, left: 36))
        #expect(PreviewGeometry.shadowExtents("color(srgb 0 0 0 / 0.2) 2px 2px 4px 0px, oklch(0.5 0.1 200) 0px 0px 0px 1px") == I(top: 2, right: 6, bottom: 6, left: 2))
        let pad = PreviewGeometry.shadowExtents("rgba(0, 0, 0, 0.35) 0px 40px 60px 0px")
        #expect(pad == I(top: 20, right: 60, bottom: 100, left: 60))
        #expect(PreviewGeometry.symmetric(pad) == I(top: 100, right: 60, bottom: 100, left: 60))
        #expect(PreviewGeometry.pad(boxShadow: "rgba(0, 0, 0, 0.35) 0px 40px 60px 0px") == (h: 60, v: 100))
    }

    @Test("linear gradients land on exact points in user space")
    func linearGradients() throws {
        let box = CGRect(x: 0, y: 0, width: 200, height: 100)
        func points(_ value: String) throws -> [Double] {
            let gradient = try #require(CSSGradient.parse(value, box: box))
            guard case .linear(let x1, let y1, let x2, let y2) = gradient.kind else { return [] }
            return [x1, y1, x2, y2].map { ($0 * 1000).rounded() / 1000 }
        }
        #expect(try points("linear-gradient(90deg, rgb(255, 0, 0), rgb(0, 0, 255))") == [0, 50, 200, 50])
        #expect(try points("linear-gradient(to right, rgb(255, 0, 0), rgb(0, 0, 255))") == [0, 50, 200, 50])
        #expect(try points("linear-gradient(0.25turn, rgb(255, 0, 0), rgb(0, 0, 255))") == [0, 50, 200, 50])
        #expect(try points("linear-gradient(rgb(255, 0, 0), rgb(0, 0, 255))") == [100, 0, 100, 100])
        #expect(try points("linear-gradient(to top right, rgb(255, 0, 0), rgb(0, 0, 255))") == [60, 130, 140, -30])
        #expect(try points("linear-gradient(to bottom left, rgb(255, 0, 0), rgb(0, 0, 255))") == [140, -30, 60, 130])
        // Offset by the box's own place.
        let moved = try #require(CSSGradient.parse("linear-gradient(90deg, rgb(255, 0, 0), rgb(0, 0, 255))", box: CGRect(x: 10, y: 20, width: 200, height: 100)))
        #expect(moved.kind == .linear(x1: 10, y1: 70, x2: 210, y2: 70))
    }

    @Test("stops spread evenly, px stops divide by the length, and each is at least the one before")
    func stops() throws {
        let box = CGRect(x: 0, y: 0, width: 200, height: 100)
        let even = try #require(CSSGradient.parse("linear-gradient(90deg, rgb(255, 0, 0), rgb(0, 255, 0), rgb(0, 0, 255))", box: box))
        #expect(even.stops.map(\.offset) == [0, 0.5, 1])
        let some = try #require(CSSGradient.parse("linear-gradient(90deg, rgb(255, 0, 0) 0%, rgb(0, 255, 0), rgb(0, 0, 255) 100%)", box: box))
        #expect(some.stops.map(\.offset) == [0, 0.5, 1])
        let px = try #require(CSSGradient.parse("linear-gradient(90deg, rgb(255, 0, 0) 0px, rgb(0, 0, 255) 50px)", box: box))
        #expect(px.stops.map(\.offset) == [0, 0.25])
        let backwards = try #require(CSSGradient.parse("linear-gradient(90deg, rgb(255, 0, 0) 60%, rgb(0, 0, 255) 20%)", box: box))
        #expect(backwards.stops.map(\.offset) == [0.6, 0.6])
        let alpha = try #require(CSSGradient.parse("linear-gradient(rgba(0, 0, 0, 0.5), rgb(255, 255, 255))", box: box))
        #expect(alpha.stops[0].colour.a == 0.5)
        #expect(CSSGradient.parse("repeating-linear-gradient(90deg, rgb(255, 0, 0), rgb(0, 0, 255) 10px)", box: box) == nil)
        #expect(CSSGradient.parse("conic-gradient(rgb(255, 0, 0), rgb(0, 0, 255))", box: box) == nil)
        #expect(CSSGradient.parse("url(\"https://example.com/a.png\")", box: box) == nil)
    }

    @Test("radial farthest corner radii for an ellipse and a circle")
    func radialGradients() throws {
        let box = CGRect(x: 0, y: 0, width: 200, height: 100)
        let ellipse = try #require(CSSGradient.parse("radial-gradient(rgb(255, 0, 0), rgb(0, 0, 255))", box: box))
        guard case .radial(let cx, let cy, let r, let ry) = ellipse.kind else { Issue.record("not radial"); return }
        #expect(cx == 100 && cy == 50)
        #expect(abs(r - 100 * 2.0.squareRoot()) < 0.001 && abs(ry - 50 * 2.0.squareRoot()) < 0.001)
        let circle = try #require(CSSGradient.parse("radial-gradient(circle, rgb(255, 0, 0), rgb(0, 0, 255))", box: box))
        guard case .radial(_, _, let cr, let cry) = circle.kind else { Issue.record("not radial"); return }
        #expect(abs(cr - hypot(100, 50)) < 0.001 && cr == cry)
        let placed = try #require(CSSGradient.parse("radial-gradient(circle at 30% 40%, rgb(255, 0, 0), rgba(255, 0, 0, 0) 70%)", box: box))
        guard case .radial(let px, let py, let pr, _) = placed.kind else { Issue.record("not radial"); return }
        #expect(px == 60 && py == 40)
        #expect(abs(pr - hypot(140, 60)) < 0.001)
        let side = try #require(CSSGradient.parse("radial-gradient(closest-side, rgb(255, 0, 0), rgb(0, 0, 255))", box: box))
        #expect(side.kind == .radial(cx: 100, cy: 50, r: 100, ry: 50))
    }

    @Test("the first family, with Inter for generic and system stacks")
    func fonts() {
        #expect(CSSFont.firstFamily("Inter, sans-serif") == "Inter")
        #expect(CSSFont.firstFamily("\"Northwind Sans\", Helvetica") == "Northwind Sans")
        #expect(CSSFont.firstFamily("system-ui, -apple-system, BlinkMacSystemFont, sans-serif") == "Inter")
        #expect(CSSFont.firstFamily("-apple-system, \"Segoe UI\", Roboto") == "Segoe UI")
        #expect(CSSFont.firstFamily("serif") == "Inter")
    }

    @Test("background layers split on top level commas, and numbers keep two decimals")
    func layersAndNumbers() {
        let layers = CSSBackground.layers("linear-gradient(rgb(0, 0, 0), rgb(255, 255, 255)), url(\"https://example.com/a,b.png\")")
        #expect(layers.count == 2)
        #expect(layers[1].hasPrefix("url("))
        #expect(CSSBackground.layers("none").isEmpty)
        #expect(SVGNumber.format(236.4) == "236.4")
        #expect(SVGNumber.format(48) == "48")
        #expect(SVGNumber.format(-0.001) == "0")
        #expect(SVGNumber.format(3.14159) == "3.14")
        #expect(SVGNumber.format(-2.5) == "-2.5")
        #expect(SVGNumber.format(.nan) == "0")
        #expect(CSSLength.px("12px") == 12)
        #expect(CSSLength.px("50%", base: 300) == 150)
        #expect(CSSLength.px("auto") == nil)
    }
}
