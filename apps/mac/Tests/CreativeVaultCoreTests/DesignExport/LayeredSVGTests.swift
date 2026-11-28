import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Layered SVG")
struct LayeredSVGTests {
    private func make(_ name: String, crops: CropSources? = nil, options: LayeredSVG.Options = .init()) throws -> (LayeredSVG.Result, ParsedSVG, DesignLayout) {
        let layout = try DesignFixtures.layout(name)
        let result = try LayeredSVG.make(layout, title: "Test \(name)", crops: crops, background: nil, options: options)
        return (result, try ParsedSVG(result.svg), layout)
    }

    private func lines(_ element: DesignLayout.Element) -> [DesignLayout.Line] {
        element.k.flatMap { node -> [DesignLayout.Line] in
            switch node {
            case .text(let run): run.l
            case .element(let child): lines(child)
            }
        }
    }

    @Test("every fixture parses, keeps its size and unique ids, and holds nothing a design app drops", arguments: DesignFixtures.layoutNames)
    func wellFormed(_ name: String) throws {
        let (_, svg, layout) = try make(name)
        #expect(svg.root[attribute: "width"] == SVGNumber.format(layout.width))
        #expect(svg.root[attribute: "height"] == SVGNumber.format(layout.height))
        #expect(svg.root[attribute: "viewBox"] == "0 0 \(SVGNumber.format(layout.width)) \(SVGNumber.format(layout.height))")
        let ids = svg.ids
        #expect(Set(ids).count == ids.count, "duplicate ids in \(name)")
        for banned in ["pattern", "marker", "mask", "use", "style", "script", "foreignObject"] {
            #expect(svg.all(banned).isEmpty, "\(banned) in \(name)")
        }
        #expect(svg.all("*").allSatisfy { $0.attribute(forName: "transform") == nil })
        #expect(svg.all("text").allSatisfy { $0.attribute(forName: "opacity") == nil })
        #expect(svg.all("tspan").allSatisfy { $0.attribute(forName: "opacity") == nil && $0.attribute(forName: "letter-spacing") == nil })
        #expect(svg.all("tspan").allSatisfy { $0.children?.allSatisfy { $0.kind == .text } ?? true }) // flat
        Self.onlyLocalAddresses(svg)
    }

    /// After removing the two namespace names, no outside address is left: every link points
    /// inside the file or holds the picture itself.
    static func onlyLocalAddresses(_ svg: ParsedSVG, sourceLocation: SourceLocation = #_sourceLocation) {
        var text = svg.text.replacingOccurrences(of: "xmlns=\"http://www.w3.org/2000/svg\"", with: "")
            .replacingOccurrences(of: "xmlns:xlink=\"http://www.w3.org/1999/xlink\"", with: "")
        text = text.replacingOccurrences(of: #"data:image/(jpeg|png);base64,[A-Za-z0-9+/=]+"#, with: "", options: .regularExpression)
        for scheme in ["http:", "https:", "file:", "//"] {
            #expect(!text.contains(scheme), "\(scheme)", sourceLocation: sourceLocation)
        }
        let hrefs = ((try? svg.document.nodes(forXPath: "//@*[local-name()='href']")) ?? []).compactMap(\.stringValue)
        for href in hrefs {
            #expect(href.hasPrefix("#") || href.range(of: #"^data:image/(jpeg|png);base64,"#, options: .regularExpression) != nil, "\(href.prefix(40))", sourceLocation: sourceLocation)
        }
        var rest = text[...]
        while let range = rest.range(of: "url(") {
            #expect(rest[range.upperBound...].hasPrefix("#"), sourceLocation: sourceLocation)
            rest = rest[range.upperBound...]
        }
    }

    @Test("an inline SVG with outside addresses in its attributes keeps none of them, in the layers and in Webflow")
    func hostileInlineSVG() throws {
        let markup = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\"><rect width=\"100\" height=\"100\" mask=\"image-set('http://127.0.0.1:9/a.png' 1x)\"/>"
            + "<rect width=\"10\" height=\"10\" filter=\"\\75rl(http://127.0.0.1:9/b.svg#f)\"/><rect width=\"10\" height=\"10\" cursor=\"\\75rl(http://127.0.0.1:9/c.png), auto\"/></svg>"
        let layout = DesignLayout(size: [200, 100], viewport: [1280, 900], backdrop: "rgb(255, 255, 255)",
                                  root: .init(tag: "section", r: [0, 0, 200, 100], s: ["display": "block"],
                                              k: [.element(.init(tag: "svg", r: [10, 10, 100, 100], s: ["display": "inline"], svg: markup))]))
        let result = try LayeredSVG.make(layout, title: "Layers", crops: nil, background: nil)
        #expect(!result.svg.contains("127.0.0.1") && !result.svg.contains("\\") && !result.svg.contains("cursor"))
        let parsed = try ParsedSVG(result.svg)
        #expect(parsed.all("rect").count >= 3)
        Self.onlyLocalAddresses(parsed)
        let webflow = try WebflowXscp.make(layout, saveID: "01ABCDEFGH", title: "Probe", background: nil)
        #expect(!webflow.json.contains("127.0.0.1"))
        #expect(webflow.json.contains("HtmlEmbed"))
    }

    @Test("the card: one text per block, each line a tspan at the fixture's own x and baseline")
    func cardText() throws {
        let (result, svg, layout) = try make("card")
        #expect(svg.all("text").count == 3)
        let expected = lines(layout.root).map { [SVGNumber.format($0.rect.minX), SVGNumber.format($0.b)] }
        let actual = svg.all("tspan").map { [$0[attribute: "x"] ?? "", $0[attribute: "y"] ?? ""] }
        #expect(actual == expected)
        #expect(svg.all("tspan").map(\.stringValue) == lines(layout.root).map { Optional($0.s) })
        // The image has no picture to cut from: a grey box.
        #expect(svg.all("image").isEmpty)
        #expect(result.placeholders == 1)
        #expect(svg.element(id: "Image placeholder")?[attribute: "fill"] == "#D9D9D9")
        // Letter spacing on the text only, text colour alpha as fill-opacity.
        let title = try #require(svg.all("text").first { $0.stringValue == "Northwind field notes" })
        #expect(title[attribute: "letter-spacing"] == "-0.2")
        #expect(title[attribute: "font-weight"] == "700")
        #expect(title[attribute: "font-family"] == "Helvetica")
        #expect(title[attribute: "font-size"] == "20")
        let body = try #require(svg.all("text").first { ($0.stringValue ?? "").hasPrefix("Short notes") })
        #expect(body[attribute: "fill"] == "#0A0A0A" && body[attribute: "fill-opacity"] == "0.7")
        #expect(body[attribute: "xml:space"] == "preserve")
        // The card itself: a group named after its id, with its shadow on the background.
        let card = try #require(svg.element(id: "Field notes"))
        #expect(card.name == "g")
        let background = try #require(svg.element(id: "Field notes background"))
        #expect(background[attribute: "rx"] == "16" && background[attribute: "fill"] == "#FFFFFF")
        #expect(background[attribute: "filter"]?.hasPrefix("url(#cv-s") == true)
        #expect(svg.all("feDropShadow").first?[attribute: "stdDeviation"] == "6")
        #expect(svg.element(id: "Field notes border")?[attribute: "stroke-width"] == "1")
        #expect(!result.truncated && !result.cropsUntrusted)
    }

    @Test("mixed inline runs give flat tspans, each with its own weight or style")
    func mixedInline() throws {
        let (_, svg, _) = try make("mixed-inline")
        #expect(svg.all("text").count == 1)
        let spans = svg.all("tspan")
        let bold = try #require(spans.first { $0.stringValue?.hasPrefix("bold words") == true })
        #expect(bold[attribute: "font-weight"] == "700")
        let italic = try #require(spans.first { $0.stringValue?.hasPrefix("italic words") == true })
        #expect(italic[attribute: "font-style"] == "italic")
        let link = try #require(spans.first { $0.stringValue?.hasPrefix("a") == true && $0.stringValue != "and " })
        #expect(link[attribute: "fill"] == "#2563EB")
        // Whitespace between nodes on one line becomes a space at the end of the segment.
        #expect(spans.first?.stringValue == "Plain words, ")
        #expect(svg.all("text").first?.stringValue?.contains("Plain words, bold words, italic words and a") == true)
        // Rows go top to bottom, each left to right.
        let ys = spans.compactMap { Double($0[attribute: "y"] ?? "") }
        #expect(ys == ys.sorted())
    }

    @Test("an inline link with a background becomes its own group: a rounded rect and its own text")
    func inlineButton() throws {
        let (_, svg, _) = try make("inline-button")
        let group = try #require(svg.element(id: "Button"))
        #expect(group.name == "g")
        let children = (group.children ?? []).compactMap { $0 as? XMLElement }
        #expect(children.map(\.name) == ["rect", "text"])
        let rect = children[0]
        #expect(rect[attribute: "fill"] == "#4F46E5")
        #expect(Double(rect[attribute: "rx"] ?? "0") ?? 0 > 10)
        #expect(children[1].stringValue == "Start building")
        #expect(children[1][attribute: "fill"] == "#FFFFFF")
        // The second link has no paint of its own: plain text.
        #expect(svg.all("text").contains { $0.stringValue == "Read the method" })
    }

    @Test("gradients are defined in user space, and gradient text is filled with its gradient")
    func gradients() throws {
        let (_, svg, _) = try make("gradient-text")
        let linear = svg.all("linearGradient")
        #expect(linear.count == 2)
        #expect(linear.allSatisfy { $0[attribute: "gradientUnits"] == "userSpaceOnUse" })
        #expect(svg.all("radialGradient").count == 1)
        #expect(svg.all("radialGradient").first?[attribute: "gradientUnits"] == "userSpaceOnUse")
        let title = try #require(svg.all("text").first { $0.stringValue == "Gradient headline" })
        #expect(title[attribute: "fill"]?.hasPrefix("url(#cv-g") == true)
        // The heading paints no background box of its own.
        #expect(svg.all("rect").allSatisfy { !($0[attribute: "id"] ?? "").hasPrefix("Banner title") })
        let stops = try #require(linear.first?.children).compactMap { $0 as? XMLElement }
        #expect(stops.map { $0[attribute: "offset"] } == ["0", "0.6", "1"])
    }

    @Test("a rounded clip makes one clip path; a square clip makes none and cuts its children")
    func clips() throws {
        let (_, svg, layout) = try make("rounded-clip")
        #expect(svg.all("clipPath").count == 1)
        let clipped = svg.all("g").filter { $0[attribute: "clip-path"] != nil }
        #expect(clipped.count == 1)
        let square = try #require(DesignFixtures.layoutElements(layout.root).first { $0.cls == ["square"] })
        let wide = try #require(svg.element(id: "Square wide background"))
        let x = Double(wide[attribute: "x"] ?? "0") ?? 0
        let width = Double(wide[attribute: "width"] ?? "0") ?? 0
        #expect(abs((x + width) - square.rect.maxX) < 0.01)
    }

    @Test("an area save whose render does not fit gives only grey boxes and says so")
    func areaMismatch() throws {
        let source = CropSource(image: DesignFixtures.quadrants(width: 200, height: 200), scale: 1, origin: .zero, kind: .screenshot)
        let (result, svg, _) = try make("area-mismatch", crops: CropSources(sources: [source], k: 1, cropsUntrusted: true))
        #expect(result.cropsUntrusted)
        #expect(svg.all("image").isEmpty)
        #expect(result.placeholders >= 1)
        #expect(svg.all("text").count == 2)
    }

    @Test("with a trusted picture, images are JPEG crops in place")
    func croppedImages() throws {
        let layout = try DesignFixtures.layout("card")
        let source = CropSource(image: DesignFixtures.quadrants(width: 644, height: 606), scale: 2, origin: .zero, kind: .screenshot)
        let result = try LayeredSVG.make(layout, title: "Card", crops: CropSources(sources: [source]), background: nil)
        let svg = try ParsedSVG(result.svg)
        let image = try #require(svg.all("image").first)
        #expect(image[attribute: "xlink:href"]?.hasPrefix("data:image/jpeg;base64,") == true)
        #expect(image[attribute: "href"] == nil)
        #expect(image[attribute: "preserveAspectRatio"] == "none")
        #expect(image[attribute: "id"] == "Card image")
        #expect(result.placeholders == 0)
        Self.onlyLocalAddresses(svg)
    }

    @Test("text with a control character still parses")
    func controlCharacters() throws {
        let run = DesignLayout.TextRun(l: [DesignLayout.Line(s: "Bell\u{8} & <tag>", r: [0, 0, 80, 20], b: 16)])
        let root = DesignLayout.Element(tag: "p", r: [0, 0, 100, 20], s: ["color": "rgb(0, 0, 0)", "font-family": "Helvetica", "font-size": "16px"], k: [.text(run)])
        let layout = DesignLayout(size: [100, 20], viewport: [100, 100], root: root)
        let result = try LayeredSVG.make(layout, title: "A <title> & more", crops: nil, background: nil)
        let svg = try ParsedSVG(result.svg)
        #expect(svg.all("tspan").first?.stringValue == "Bell & <tag>")
        #expect(svg.element(id: "A <title> & more") != nil)
    }

    @Test("the size ladder: quality 0.7 first, then 1x, then grey boxes, each only when the one before is over the limit")
    func sizeLadder() throws {
        let img = DesignLayout.Element(tag: "img", a: ["alt": "Noise"], r: [0, 0, 750, 750], s: ["display": "block"])
        let root = DesignLayout.Element(tag: "div", r: [0, 0, 750, 750], k: [.element(img)])
        let layout = DesignLayout(size: [750, 750], viewport: [750, 900], root: root)
        let crops = CropSources(sources: [CropSource(image: DesignFixtures.noise(width: 1500, height: 1500), scale: 2, origin: .zero, kind: .screenshot)])
        // The size of each rung, from the generator itself.
        let builder = SVGBuilder(layout: layout, crops: crops, page: .white, options: .init())
        let body = builder.document(title: "Noise")
        let sizes = (0...2).map { builder.serialise(body, level: $0, placeholders: []).utf8.count }
        #expect(sizes[0] > sizes[1] && sizes[1] > sizes[2], "\(sizes)")

        func make(_ maxBytes: Int) throws -> LayeredSVG.Result {
            try LayeredSVG.make(layout, title: "Noise", crops: crops, background: nil, options: LayeredSVG.Options(maxBytes: maxBytes))
        }
        let full = try make(sizes[0])
        #expect(full.svg.utf8.count == sizes[0] && full.placeholders == 0)
        // Rung 1: quality 0.7, the picture kept.
        let lower = try make(sizes[0] - 1)
        #expect(lower.svg.utf8.count == sizes[1] && lower.placeholders == 0)
        #expect(try ParsedSVG(lower.svg).all("image").count == 1)
        // Rung 2: 1x, the picture kept.
        let smaller = try make(sizes[1] - 1)
        #expect(smaller.svg.utf8.count == sizes[2] && smaller.placeholders == 0)
        #expect(try ParsedSVG(smaller.svg).all("image").count == 1)
        // Last: a grey box.
        let grey = try make(sizes[2] - 1)
        #expect(grey.svg.utf8.count <= sizes[2] - 1)
        #expect(grey.placeholders == 1)
        #expect(try ParsedSVG(grey.svg).all("image").isEmpty)
    }

    @Test("one text per line when chosen")
    func textPerLine() throws {
        let (_, svg, layout) = try make("card", options: LayeredSVG.Options(textMode: .textPerLine))
        #expect(svg.all("text").count == lines(layout.root).count)
    }

    @Test("the card matches its golden file (CV_UPDATE_GOLDENS=1 refreshes it)")
    func golden() throws {
        let (result, _, _) = try make("card")
        let url = DesignFixtures.folder.appendingPathComponent("card.svg")
        if ProcessInfo.processInfo.environment["CV_UPDATE_GOLDENS"] == "1" {
            try result.svg.write(to: url, atomically: true, encoding: .utf8)
        }
        let golden = try String(contentsOf: url, encoding: .utf8)
        #expect(result.svg == golden)
    }
}

extension DesignFixtures {
    static func layoutElements(_ element: DesignLayout.Element) -> [DesignLayout.Element] {
        [element] + element.k.flatMap { node -> [DesignLayout.Element] in
            if case .element(let child) = node { return layoutElements(child) }
            return []
        }
    }
}
