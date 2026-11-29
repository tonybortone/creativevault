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

    @Test("an area save whose render does not fit, with no picture of the whole part, keeps grey boxes and says so")
    func areaMismatch() throws {
        // The picture holds less than half of the part, so it cannot stand in for it.
        let source = CropSource(image: DesignFixtures.quadrants(width: 200, height: 200), scale: 1, origin: .zero, kind: .screenshot)
        let (result, svg, _) = try make("area-mismatch", crops: CropSources(sources: [source], k: 1, cropsUntrusted: true))
        #expect(result.cropsUntrusted)
        #expect(result.picture == nil)
        #expect(svg.all("image").isEmpty)
        #expect(result.placeholders >= 1)
        #expect(svg.all("text").count == 2)
    }

    @Test("a render that does not fit gives the save's own picture at the part's size, and no grey box")
    func pictureWhenUntrusted() throws {
        let layout = try DesignFixtures.layout("area-mismatch")
        let source = CropSource(image: DesignFixtures.quadrants(width: 896, height: 600), scale: 2, origin: .zero, kind: .preview)
        let crops = CropSources(sources: [source], k: 1, cropsUntrusted: true, part: CGSize(width: 448, height: 300))
        let result = try LayeredSVG.make(layout, title: "Story", crops: crops, background: nil)
        #expect(result.picture == .layout)
        #expect(result.placeholders == 0 && !result.truncated)
        let svg = try ParsedSVG(result.svg)
        #expect(svg.root[attribute: "width"] == "448" && svg.root[attribute: "height"] == "300")
        #expect(svg.all("text").isEmpty && svg.all("rect").isEmpty)
        #expect(svg.all("image").count == 1)
        let image = try #require(svg.all("image").first)
        #expect(image[attribute: "id"] == "Picture")
        #expect([image[attribute: "x"], image[attribute: "y"], image[attribute: "width"], image[attribute: "height"]] == ["0", "0", "448", "300"])
        #expect(image[attribute: "xlink:href"]?.hasPrefix("data:image/jpeg;base64,") == true)
        #expect(svg.all("g").first?[attribute: "id"] == "Story")
        Self.onlyLocalAddresses(svg)
    }

    @Test("an empty render, media that never loaded, gives the picture as media")
    func pictureWhenEmpty() throws {
        let layout = DesignLayout(size: [450, 0], viewport: [1308, 996], root: DesignLayout.Element(tag: "img", r: [0, 0, 450, 0]))
        let source = CropSource(image: DesignFixtures.quadrants(width: 450, height: 817), scale: 1, origin: .zero, kind: .preview)
        let crops = CropSources(sources: [source], k: 1, cropsUntrusted: true, part: CGSize(width: 450, height: 817))
        let result = try LayeredSVG.make(layout, title: "Pin", crops: crops, background: nil)
        #expect(result.picture == .media)
        let svg = try ParsedSVG(result.svg)
        #expect(svg.root[attribute: "height"] == "817")
        #expect(svg.all("image").count == 1)
    }

    @Test("a part that runs past its picture gives the part that is there, over the page colour")
    func partialPicture() throws {
        // An embed fills the part, and the window it was saved from shows only its top 300 of 400.
        var root = DesignLayout.Element(tag: "section", r: [0, 0, 400, 400])
        root.k = [.element(DesignLayout.Element(tag: "iframe", r: [0, 0, 400, 400]))]
        let layout = DesignLayout(size: [400, 400], viewport: [1000, 500], root: root)
        let shot = CropSource(image: DesignFixtures.quadrants(width: 1000, height: 500), scale: 1, origin: CGPoint(x: 100, y: 200), kind: .screenshot)
        let crops = CropSources(sources: [shot], part: CGSize(width: 400, height: 400))
        let result = try LayeredSVG.make(layout, title: "Embed", crops: crops, background: RGBA(r: 1, g: 1, b: 1))
        #expect(result.picture == .media)
        let svg = try ParsedSVG(result.svg)
        let image = try #require(svg.all("image").first)
        #expect([image[attribute: "x"], image[attribute: "y"], image[attribute: "width"], image[attribute: "height"]] == ["0", "0", "400", "300"])
        #expect(svg.element(id: "Page background")?[attribute: "fill"] == "#FFFFFF")
    }

    // MARK: When the picture goes across, and when the layers stay

    /// A visible element with a plain block style, black text in Helvetica 16.
    private func element(_ tag: String, _ r: [Double], _ style: [String: String] = [:], _ k: [DesignLayout.Node] = []) -> DesignLayout.Element {
        var s = ["visibility": "visible", "display": "block", "color": "rgb(0, 0, 0)", "font-family": "Helvetica", "font-size": "16px",
                 "font-weight": "400", "font-style": "normal"]
        s.merge(style) { $1 }
        return DesignLayout.Element(tag: tag, r: r, s: s, k: k)
    }

    private func text(_ string: String, _ r: [Double]) -> DesignLayout.Node {
        .text(DesignLayout.TextRun(l: [DesignLayout.Line(s: string, r: r, b: r[1] + r[3] - 4)]))
    }

    /// A 400 by 400 section: a caption on top and one image at `image`.
    private func captioned(image: [Double]) -> DesignLayout {
        let root = element("section", [0, 0, 400, 400], [:], [
            .element(element("p", [0, 0, 400, 20], [:], [text("Caption", [0, 0, 60, 20])])),
            .element(element("img", image)),
        ])
        return DesignLayout(size: [400, 400], viewport: [1280, 900], root: root)
    }

    @Test("shapes alone, such as CSS art, stay editable layers")
    func shapesStayLayers() throws {
        let root = element("section", [0, 0, 400, 200], [:], [
            .element(element("div", [20, 20, 120, 120], ["background-color": "rgb(255, 0, 0)"])),
            .element(element("div", [200, 40, 160, 80], ["background-image": "linear-gradient(90deg, rgb(255, 0, 0), rgb(0, 0, 255))"])),
        ])
        let layout = DesignLayout(size: [400, 200], viewport: [1280, 900], root: root)
        let preview = CropSource(image: DesignFixtures.quadrants(width: 400, height: 200), scale: 1, origin: .zero, kind: .preview)
        let result = try LayeredSVG.make(layout, title: "Art", crops: CropSources(sources: [preview], part: CGSize(width: 400, height: 200)), background: nil)
        #expect(result.picture == nil)
        let svg = try ParsedSVG(result.svg)
        #expect(svg.all("image").isEmpty)
        #expect(svg.all("rect").count == 3) // the page colour and both boxes
    }

    @Test("a lone backdrop with media that collapsed is not art: the picture goes")
    func backdropWithCollapsedMedia() throws {
        let root = element("section", [0, 0, 400, 200], ["background-color": "rgb(0, 0, 0)"], [.element(element("video", [0, 0, 400, 0]))])
        let layout = DesignLayout(size: [400, 200], viewport: [1280, 900], root: root)
        let preview = CropSource(image: DesignFixtures.quadrants(width: 400, height: 200), scale: 1, origin: .zero, kind: .preview)
        let result = try LayeredSVG.make(layout, title: "Clip", crops: CropSources(sources: [preview], part: CGSize(width: 400, height: 200)), background: nil)
        #expect(result.picture == .media)
    }

    @Test("an inline SVG alone stays a layer, and one the cleaner emptied draws nothing")
    func vectorsStay() throws {
        let logo = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><path d="M0 0h10v10z" fill="red"/></svg>"#
        var svgElement = element("svg", [20, 20, 40, 40])
        svgElement.svg = logo
        let layout = DesignLayout(size: [400, 200], viewport: [1280, 900], root: element("section", [0, 0, 400, 200], [:], [.element(svgElement)]))
        let preview = CropSource(image: DesignFixtures.quadrants(width: 400, height: 200), scale: 1, origin: .zero, kind: .preview)
        let result = try LayeredSVG.make(layout, title: "Logo", crops: CropSources(sources: [preview], part: CGSize(width: 400, height: 200)), background: nil)
        #expect(result.picture == nil)
        #expect(try ParsedSVG(result.svg).all("path").count == 1)

        func root(_ markup: String) throws -> XMLElement { try #require(try SafeXML.parse(markup).rootElement()) }
        #expect(SVGBuilder.paints(try root(logo)))
        #expect(SVGBuilder.paints(try root(#"<svg xmlns="http://www.w3.org/2000/svg"><g><g><circle r="2"/></g></g></svg>"#)))
        #expect(!SVGBuilder.paints(try root(#"<svg xmlns="http://www.w3.org/2000/svg"><defs><path d="M0 0h1v1z"/></defs><title>Empty</title></svg>"#)))
        #expect(!SVGBuilder.paints(try root(#"<svg xmlns="http://www.w3.org/2000/svg"><g/></svg>"#)))
    }

    @Test("a render that fits keeps its text when its grey boxes are small, or lie past the picture")
    func trustedKeepsText() throws {
        // The window showed the top 300 of the 400: an image reaching past it cannot be cut out.
        let shot = CropSource(image: DesignFixtures.quadrants(width: 400, height: 300), scale: 1, origin: .zero, kind: .screenshot)
        let crops = CropSources(sources: [shot], part: CGSize(width: 400, height: 400))
        // Grey over 220 of the canvas, but the picture would fill only its top 120 (30%).
        let kept = try LayeredSVG.make(captioned(image: [0, 180, 400, 220]), title: "Card", crops: crops, background: nil)
        #expect(kept.picture == nil)
        #expect(kept.placeholders == 1)
        #expect(try ParsedSVG(kept.svg).all("text").count == 1)
        // Grey the picture would fill over half of the part: the picture is the save.
        let swapped = try LayeredSVG.make(captioned(image: [0, 100, 400, 300]), title: "Card", crops: crops, background: nil)
        #expect(swapped.picture == .media)
    }

    @Test("a render that does not fit gives way at a tenth of grey, or as soon as its media collapsed")
    func untrustedThresholds() throws {
        let preview = CropSource(image: DesignFixtures.quadrants(width: 400, height: 400), scale: 1, origin: .zero, kind: .preview)
        let crops = CropSources(sources: [preview], k: 1, cropsUntrusted: true, part: CGSize(width: 400, height: 400))
        #expect(try LayeredSVG.make(captioned(image: [0, 100, 400, 44]), title: "Card", crops: crops, background: nil).picture == .layout) // 11%
        let small = try LayeredSVG.make(captioned(image: [0, 100, 400, 36]), title: "Card", crops: crops, background: nil) // 9%
        #expect(small.picture == nil)
        #expect(small.placeholders == 1)
        // An image that never loaded collapses to nothing: no grey box, but the render lost it.
        #expect(try LayeredSVG.make(captioned(image: [0, 100, 400, 0]), title: "Card", crops: crops, background: nil).picture == .layout)
        // The same in a render that fits keeps the text.
        let fits = CropSources(sources: [preview], part: CGSize(width: 400, height: 400))
        #expect(try LayeredSVG.make(captioned(image: [0, 100, 400, 0]), title: "Card", crops: fits, background: nil).picture == nil)
    }

    @Test("a page whose render came out empty gives its whole screenshot, from its top left corner")
    func pageEmptyRender() throws {
        let folder = try DesignFixtures.tempFolder()
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 800, height: 3000), to: folder.appendingPathComponent("screenshot.png"))
        let item = DesignFixtures.save(kind: .page, folder: folder, files: .init(screenshot: "screenshot.png"), box: Save.Box(width: 400, height: 1500))
        // The body's default margin puts the layers at 8, 8; with scripts off it holds nothing.
        let layout = DesignLayout(size: [400, 0], origin: [8, 8], viewport: [400, 900], root: element("body", [8, 8, 384, 0]))
        let result = try LayeredSVG.make(item: item, layout: layout)
        #expect(result.picture == .media)
        let svg = try ParsedSVG(result.svg)
        #expect(svg.root[attribute: "width"] == "400" && svg.root[attribute: "height"] == "1500")
        let image = try #require(svg.all("image").first)
        #expect([image[attribute: "x"], image[attribute: "y"], image[attribute: "width"], image[attribute: "height"]] == ["0", "0", "400", "1500"])
        #expect(svg.element(id: "Page background") == nil)
    }

    @Test("a picture over the byte budget leaves the layers as they were")
    func pictureOverBudget() throws {
        let source = CropSource(image: DesignFixtures.quadrants(width: 896, height: 800), scale: 2, origin: .zero, kind: .preview)
        let crops = CropSources(sources: [source], k: 1, cropsUntrusted: true, part: CGSize(width: 448, height: 400))
        let result = try LayeredSVG.make(try DesignFixtures.layout("area-mismatch"), title: "Story", crops: crops, background: nil, options: .init(maxBytes: 3000))
        #expect(result.picture == nil)
        #expect(result.placeholders >= 1)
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
        #expect(result.picture == nil)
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
