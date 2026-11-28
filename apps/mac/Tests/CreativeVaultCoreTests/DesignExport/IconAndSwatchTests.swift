import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Icon, SVG image and swatches")
struct IconAndSwatchTests {
    @Test("an icon's code becomes a clean SVG named after the save")
    func icon() throws {
        let item = try DesignFixtures.item("design/2026-11-20-plus-icon-01M73E28JT97KB6CQ643DZVMXX")
        let html = try String(contentsOf: try #require(item.htmlURL), encoding: .utf8)
        let svg = try #require(IconSVG.standalone(html: html, title: item.title))
        let parsed = try ParsedSVG(svg)
        #expect(parsed.root[attribute: "id"] == "Plus icon")
        #expect(!svg.contains("script") && !svg.contains("onload") && !svg.contains("example.com"))
        let path = try #require(parsed.all("path").first)
        #expect(path[attribute: "stroke"] == "rgb(79, 70, 229)")
        #expect(path[attribute: "stroke-linecap"] == "round")
        #expect(parsed.all("image").isEmpty)
    }

    @Test("an icon stored as HTML without xmlns still works, and HTML that is not an SVG does not")
    func iconWithoutNamespace() throws {
        let svg = try #require(IconSVG.standalone(html: "  <svg viewBox=\"0 0 10 10\" id=\"own\"><circle cx=\"5\" cy=\"5\" r=\"4\"/></svg>\n", title: "Dot"))
        #expect(svg.contains("xmlns=\"http://www.w3.org/2000/svg\""))
        #expect(try ParsedSVG(svg).root[attribute: "id"] == "own")
        #expect(IconSVG.standalone(html: "<div><svg/></div>", title: "No") == nil)
        #expect(IconSVG.standalone(html: "<svg xmlns=\"http://www.w3.org/2000/svg\">" + String(repeating: " ", count: 1_100_000) + "</svg>", title: "Big") == nil)
        #expect(IconSVG.looksLikeSVG("<?xml version=\"1.0\"?>\n<!-- made by hand -->\n<SVG/>"))
    }

    @Test("an SVG image keeps its class rules, without outside addresses")
    func svgImage() throws {
        let item = try DesignFixtures.item("design/2026-11-20-northwind-badge-01M7QKFBF5KZNWJ47TAN9ZT24M")
        let text = try String(contentsOf: try #require(item.imageURL), encoding: .utf8)
        let svg = try #require(IconSVG.image(svg: text, title: item.title))
        let parsed = try ParsedSVG(svg)
        let sheet = try #require(parsed.all("style").first?.stringValue)
        #expect(sheet.contains(".a { fill: rgb(236, 72, 153); }"))
        #expect(!sheet.contains("example.com"))
        #expect(parsed.all("text").first?.stringValue == "Northwind")
        #expect(parsed.root[attribute: "id"] == "Northwind badge")
    }

    @Test("colours become one group per colour: a swatch, its name and its hex code")
    func swatches() throws {
        let colours = [Save.Colour(name: "Paper", hex: "#ffffff"), Save.Colour(name: "Ink", hex: "#0A0A0A"),
                       Save.Colour(hex: "#5856D6", role: "accent"), Save.Colour(hex: "#FF2D55"), Save.Colour(hex: "#34C759"),
                       Save.Colour(hex: "#FFD60A"), Save.Colour(name: "Ink", hex: "#111111")]
        let svg = try #require(SwatchSVG.make(colours: colours, title: "Arc & co"))
        let parsed = try ParsedSVG(svg)
        let names = ColourExporter.tokenNames(colours)
        #expect(parsed.element(id: "Arc & co") != nil)
        for (i, name) in names.enumerated() {
            let group = try #require(parsed.element(id: name))
            let kids = (group.children ?? []).compactMap { $0 as? XMLElement }
            #expect(kids.map(\.name) == ["rect", "text", "text"])
            #expect(kids[0][attribute: "width"] == "96" && kids[0][attribute: "rx"] == "12")
            #expect(kids[1].stringValue == name && kids[1][attribute: "font-weight"] == "600" && kids[1][attribute: "font-size"] == "14")
            #expect(kids[2][attribute: "font-size"] == "12")
            let tspan = try #require(kids[1].children?.first as? XMLElement)
            #expect(tspan[attribute: "x"] == SVGNumber.format(Double(i % 6) * 120))
            #expect(tspan[attribute: "y"] == SVGNumber.format(Double(i / 6) * 160 + 116))
        }
        #expect(parsed.element(id: "paper")?.children?.first.flatMap { ($0 as? XMLElement)?[attribute: "fill"] } == "#FFFFFF")
        // White gets a hairline so it shows on a white canvas; a dark colour does not.
        #expect(parsed.element(id: "paper")?.children?.first.flatMap { ($0 as? XMLElement)?[attribute: "stroke"] } == "#0A0A0A")
        #expect(parsed.element(id: names[1])?.children?.first.flatMap { ($0 as? XMLElement)?[attribute: "stroke"] } == nil)
        #expect(parsed.all("text").contains { $0.stringValue == "#5856D6" })
        #expect(SwatchSVG.make(colours: [], title: "None") == nil)
    }
}

@Suite("Render input for a save")
struct DesignRenderInputTests {
    @Test("each kind renders at the viewport, width and cut of section 3.1")
    func table() throws {
        let page = try DesignFixtures.item("design/2026-11-20-northwind-home-01M7M9S346Q3D25VT4F5V37E3S")
        let pageInput = DesignRenderInput.make(item: page, html: "x", css: nil, screenshotPixelSize: CGSize(width: 2048, height: 30000))
        #expect(pageInput.page && pageInput.forceWidth == nil)
        #expect(pageInput.viewport == CGSize(width: 1024, height: 900))
        #expect(pageInput.cutHeight == 15000)
        let tall = DesignRenderInput.make(item: page, html: "x", css: nil, screenshotPixelSize: CGSize(width: 1024, height: 40000))
        #expect(tall.cutHeight == DesignWalker.maxCutHeight)

        let motion = try DesignFixtures.item("design/2026-11-20-button-press-01M7NPZX45HY43KWJRP1XPA7Z3")
        let motionInput = DesignRenderInput.make(item: motion, html: "x", css: nil, screenshotPixelSize: nil)
        #expect(motionInput.viewport == CGSize(width: 1280, height: 900))
        #expect(motionInput.forceWidth == 480 && !motionInput.page)

        let area = try DesignFixtures.item("design/2026-11-20-story-area-01M7DJ8FSSZ5AWSH8VHTPRE95B")
        let areaInput = DesignRenderInput.make(item: area, html: "x", css: nil, screenshotPixelSize: nil)
        #expect(areaInput.viewport == CGSize(width: 1280, height: 800))
        #expect(areaInput.forceWidth == 448)
        #expect(areaInput.cutHeight == DesignWalker.maxCutHeight)

        let folder = try DesignFixtures.tempFolder()
        let unplaced = DesignFixtures.save(folder: folder, files: .init(html: "code/index.html"), box: Save.Box(width: 960, height: 64))
        let unplacedInput = DesignRenderInput.make(item: unplaced, html: "x", css: nil, screenshotPixelSize: nil)
        #expect(unplacedInput.viewport == CGSize(width: 1280, height: 900))
        #expect(unplacedInput.forceWidth == 960)
        let wide = DesignFixtures.save(folder: folder, files: .init(html: "code/index.html"), box: Save.Box(width: 1600, height: 64))
        #expect(DesignRenderInput.make(item: wide, html: "x", css: nil, screenshotPixelSize: nil).viewport.width == 1600)
        let noBox = DesignFixtures.save(folder: folder, files: .init(html: "code/index.html"), box: nil)
        let noBoxInput = DesignRenderInput.make(item: noBox, html: "x", css: nil, screenshotPixelSize: nil)
        #expect(noBoxInput.forceWidth == nil && noBoxInput.viewport.width == 1280)
    }
}
