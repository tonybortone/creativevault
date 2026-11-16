import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

/// packages/tokens/assets/icon/geometry.json. Each key is the name of an AppIconGeometry constant.
private struct GeometryFile: Decodable {
    struct Rect: Decodable { let x, y, width, height: Double }
    struct Size: Decodable { let width, height: Double }
    let tileCornerRadius: Double
    let card: Rect
    let cardCornerRadius: Double
    let stroke: Double
    let backOffset: Size
    let ribbonCentreX: Double
    let ribbonWidth: Double
    let ribbonLength: Double
    let ribbonNotch: Double
    let ribbonCornerRadius: Double
    let ribbonNotchRadius: Double
    let edgeOpacityLight: Double
    let edgeOpacityDark: Double
}

@Suite("App icon geometry")
struct AppIconGeometryTests {
    @Test("the code draws the icon from the same numbers as the artwork")
    func matchesArtwork() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("packages/tokens/assets/icon/geometry.json")
        let file = try JSONDecoder().decode(GeometryFile.self, from: Data(contentsOf: url))
        let g = AppIconGeometry.self
        let pairs: [(String, Double, Double)] = [
            ("tileCornerRadius", Double(g.tileCornerRadius), file.tileCornerRadius),
            ("card.x", Double(g.card.minX), file.card.x),
            ("card.y", Double(g.card.minY), file.card.y),
            ("card.width", Double(g.card.width), file.card.width),
            ("card.height", Double(g.card.height), file.card.height),
            ("cardCornerRadius", Double(g.cardCornerRadius), file.cardCornerRadius),
            ("stroke", Double(g.stroke), file.stroke),
            ("backOffset.width", Double(g.backOffset.width), file.backOffset.width),
            ("backOffset.height", Double(g.backOffset.height), file.backOffset.height),
            ("ribbonCentreX", Double(g.ribbonCentreX), file.ribbonCentreX),
            ("ribbonWidth", Double(g.ribbonWidth), file.ribbonWidth),
            ("ribbonLength", Double(g.ribbonLength), file.ribbonLength),
            ("ribbonNotch", Double(g.ribbonNotch), file.ribbonNotch),
            ("ribbonCornerRadius", Double(g.ribbonCornerRadius), file.ribbonCornerRadius),
            ("ribbonNotchRadius", Double(g.ribbonNotchRadius), file.ribbonNotchRadius),
            ("edgeOpacityLight", g.edgeOpacityLight, file.edgeOpacityLight),
            ("edgeOpacityDark", g.edgeOpacityDark, file.edgeOpacityDark),
        ]
        #expect(pairs.count == 17)
        for (name, value, fileValue) in pairs {
            #expect(abs(value - fileValue) < 0.0005, "\(name)")
        }
    }

    @Test("the glyph stays inside the tile with a margin")
    func margins() {
        let g = AppIconGeometry.self
        #expect(g.card.maxX + g.backOffset.width <= 0.85)
        #expect(g.card.maxY + g.backOffset.height <= 0.85)
        #expect(g.card.minX >= 0.15)
        #expect(g.card.minY >= 0.15)
        // The ribbon lies within the card's inner width.
        #expect(g.ribbonCentreX - g.ribbonWidth / 2 >= g.card.minX + g.stroke)
        #expect(g.ribbonCentreX + g.ribbonWidth / 2 <= g.card.maxX - g.stroke)
        #expect(g.ribbonNotchRadius < g.ribbonCornerRadius)
        #expect(g.ribbonCornerRadius < g.ribbonWidth / 2)
    }
}
