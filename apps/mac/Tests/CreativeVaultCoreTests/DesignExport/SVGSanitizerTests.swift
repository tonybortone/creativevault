import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("SVG sanitizer")
struct SVGSanitizerTests {
    static let hostile = """
        <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="24" height="24" onload="alert(1)">
        <script>alert(1)</script>
        <SCRIPT type="text/javascript">alert(2)</SCRIPT>
        <foreignObject><div xmlns="http://www.w3.org/1999/xhtml">hi</div></foreignObject>
        <defs><linearGradient id="g"><stop offset="0" stop-color="#FF0000"/></linearGradient><clipPath id="c"><rect width="10" height="10"/></clipPath></defs>
        <a href="https://example.com/away"><rect id="linked" width="4" height="4" fill="url(#g)" clip-path="url(#c)" onclick="steal()"/></a>
        <animate attributeName="x" to="10"/><set attributeName="fill" to="red"/><animateTransform attributeName="transform"/>
        <use href="https://example.com/sprite.svg#icon"/>
        <use xlink:href="#g"/>
        <image href="https://example.com/a.png" width="10" height="10"/>
        <image xlink:href="data:image/png;base64,iVBORw0KGgo=" width="10" height="10"/>
        <path d="M0 0L10 10" xlink:href="javascript:alert(1)" fill="url(https://example.com/p.svg#x)" style="fill: #00FF00; stroke: url(http://example.com/x); stroke-width: 2 !important"/>
        <circle r="2" fill=" java\tscript:alert(1)"/>
        <style>@import url(https://example.com/x.css); @font-face { font-family: X; src: url(https://example.com/x.woff); } .a { fill: url(https://example.com/f#x); } .b { fill: blue; }</style>
        </svg>
        """

    @Test("scripts, foreign content, handlers, animation and outside addresses go; links unwrap")
    func removesActiveContent() throws {
        let clean = try #require(SVGSanitizer.clean(Self.hostile, mode: .nested))
        let lower = clean.lowercased()
        for banned in ["<script", "foreignobject", "onload", "onclick", "<animate", "<set", "example.com", "javascript", "<a ", "<a>", "<style"] {
            #expect(!lower.contains(banned), "\(banned) is still there")
        }
        let parsed = try ParsedSVG(clean)
        #expect(parsed.element(id: "linked") != nil)
        #expect(parsed.all("use").count == 1)
        #expect(parsed.all("use").first?[attribute: "xlink:href"] == "#g")
        #expect(parsed.all("image").count == 1)
        #expect(parsed.all("path").first?[attribute: "fill"] == nil)
        #expect(parsed.all("path").first?[attribute: "style"] == nil)
    }

    @Test("paint, viewBox, gradients and clip paths stay")
    func keepsPaint() throws {
        let clean = try #require(SVGSanitizer.clean(Self.hostile, mode: .nested))
        let parsed = try ParsedSVG(clean)
        #expect(parsed.root[attribute: "viewBox"] == "0 0 24 24")
        #expect(parsed.all("linearGradient").count == 1)
        #expect(parsed.all("clipPath").count == 1)
        let rect = try #require(parsed.element(id: "linked"))
        #expect(rect[attribute: "fill"] == "url(#g)")
        #expect(rect[attribute: "clip-path"] == "url(#c)")
    }

    @Test("standalone mode turns style paint into attributes and keeps a cleaned style sheet")
    func standalone() throws {
        let clean = try #require(SVGSanitizer.clean(Self.hostile, mode: .standalone))
        let parsed = try ParsedSVG(clean)
        let path = try #require(parsed.all("path").first)
        #expect(path[attribute: "fill"] == "#00FF00")
        #expect(path[attribute: "stroke-width"] == "2")
        #expect(path[attribute: "stroke"] == nil)
        let sheet = try #require(parsed.all("style").first?.stringValue)
        #expect(sheet.contains(".b { fill: blue; }"))
        #expect(!sheet.contains("@import") && !sheet.contains("font-face") && !sheet.contains("example.com"))
    }

    @Test("xmlns is added when missing, and an HTML serialisation with entities still parses")
    func addsNamespace() throws {
        let clean = try #require(SVGSanitizer.clean("<svg width=\"10\" height=\"10\"><use xlink:href=\"#a\"/><text>a&nbsp;b &copy;</text></svg>", mode: .standalone))
        #expect(clean.contains("xmlns=\"http://www.w3.org/2000/svg\""))
        let parsed = try ParsedSVG(clean)
        #expect(parsed.all("text").first?.stringValue == "a\u{A0}b &copy;")
        #expect(parsed.root[attribute: "viewBox"] == "0 0 10 10")
    }

    @Test("cleaning twice gives the same markup")
    func idempotent() throws {
        for mode in [SVGSanitizer.Mode.nested, .standalone] {
            let once = try #require(SVGSanitizer.clean(Self.hostile, mode: mode))
            #expect(SVGSanitizer.clean(once, mode: mode) == once)
        }
    }

    /// Ways past a word list that a browser still reads as an outside address. Each one sent a
    /// request when a reviewer opened the old output in WebKit.
    static let sneaky: [String] = [
        // A comment splits @import into two text nodes.
        "<style>@imp<!-- x -->ort \"http://127.0.0.1:9/a.css\";</style>",
        // CSS escapes spell @import and url(.
        "<style>@\\69mport \"http://127.0.0.1:9/b.css\";</style>",
        "<style>svg { fill: \\75rl(http://127.0.0.1:9/c.png) } .a { fill: red; }</style>",
        "<style>svg { fill: u\\72l(http://127.0.0.1:9/c2.png) }</style>",
        // image-set takes a plain string address.
        "<style>svg { background-image: image-set(\"http://127.0.0.1:9/d.png\" 1x) } g { background-image: -webkit-image-set(\"http://127.0.0.1:9/e.png\" 1x) }</style>",
        "<style>svg { cursor: \\75rl(http://127.0.0.1:9/cursor.png), auto }</style>",
        "<style>@media all { svg { fill: url(http://127.0.0.1:9/m.png) } }</style>",
        "<style>a[href=\"x\"] { fill: red } .b { fill: \"x }</style>",
        // Presentation attributes.
        "<rect width=\"1\" height=\"1\" mask=\"image-set('http://127.0.0.1:9/f.png' 1x)\"/>",
        "<rect width=\"1\" height=\"1\" filter=\"\\75rl(http://127.0.0.1:9/g.svg#f)\"/>",
        "<rect width=\"1\" height=\"1\" cursor=\"\\75rl(http://127.0.0.1:9/h.png), auto\"/>",
        "<rect width=\"1\" height=\"1\" fill=\"u\\72l(http://127.0.0.1:9/i.png)\"/>",
        "<rect width=\"1\" height=\"1\" clip-path=\"url(#c) image-set('http://127.0.0.1:9/j.png' 1x)\"/>",
        "<rect width=\"1\" height=\"1\" style=\"fill: u\\72l(http://127.0.0.1:9/k.png); stroke: image-set('http://127.0.0.1:9/l.png' 1x)\"/>",
        "<rect width=\"1\" height=\"1\" marker-start=\"url(http://127.0.0.1:9/n.svg#m)\" data-x=\"http://127.0.0.1:9/o\"/>",
    ]

    @Test("comments, CSS escapes, image-set and presentation attributes never keep an outside address", arguments: Self.sneaky)
    func sneakyAddresses(_ piece: String) throws {
        let markup = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 10\">\(piece)<rect width=\"2\" height=\"2\"/></svg>"
        for mode in [SVGSanitizer.Mode.nested, .standalone] {
            let clean = try #require(SVGSanitizer.clean(markup, mode: mode))
            for banned in ["127.0.0.1", "image-set", "\\", "@", "cursor", "marker"] {
                #expect(!clean.contains(banned), "\(banned) in \(mode): \(clean)")
            }
            #expect(SVGSanitizer.clean(clean, mode: mode) == clean)
        }
        let icon = try #require(IconSVG.standalone(html: markup, title: "Icon"))
        #expect(!icon.contains("127.0.0.1"))
    }

    @Test("a style sheet keeps its plain paint rules only")
    func styleSheet() {
        let css = """
            .a { fill: red; stroke-width: 2px !important } .b > .c:hover, #d { stroke: url(#g); }
            @media (prefers-color-scheme: dark) { .a { fill: white } }
            .e { background-image: url(#x); fill: url("#g") } .f { font-family: "Inter", sans-serif }
            """
        #expect(SVGSanitizer.cleanCSS(css) == ".a { fill: red; stroke-width: 2px; } .b > .c:hover, #d { stroke: url(#g); } .e { fill: url(\"#g\"); } .f { font-family: \"Inter\", sans-serif; }")
        #expect(SVGSanitizer.cleanCSS("@import url(\"a;b\") .c { fill: red }") == "")
        #expect(SVGSanitizer.cleanCSS(".a { fill: red } .b { fill: \\72 ed }") == "")
    }

    @Test("references stay only when they point inside the file")
    func references() throws {
        let markup = """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><defs><mask id="m"><rect width="5" height="5" fill="#FFFFFF"/></mask><filter id="f"><feGaussianBlur stdDeviation="1"/></filter></defs>\
            <rect id="a" width="5" height="5" mask="url(#m)" filter="url('#f')" clip-path="none" cursor="pointer"/>\
            <rect id="b" width="5" height="5" filter="blur(2px)" mask="url(#m) luminance"/></svg>
            """
        let parsed = try ParsedSVG(try #require(SVGSanitizer.clean(markup, mode: .nested)))
        let a = try #require(parsed.element(id: "a"))
        #expect(a[attribute: "mask"] == "url(#m)")
        #expect(a[attribute: "filter"] == "url('#f')")
        #expect(a[attribute: "clip-path"] == "none")
        #expect(a[attribute: "cursor"] == nil)
        let b = try #require(parsed.element(id: "b"))
        #expect(b[attribute: "filter"] == nil && b[attribute: "mask"] == nil)
    }

    @Test("too large, not an svg, or broken markup is refused")
    func refuses() {
        let big = "<svg xmlns=\"http://www.w3.org/2000/svg\">" + String(repeating: "<g/>", count: 60_000) + "</svg>"
        #expect(SVGSanitizer.clean(big, mode: .nested) == nil)
        #expect(SVGSanitizer.clean(big, mode: .standalone) != nil)
        #expect(SVGSanitizer.clean("<html><body/></html>", mode: .standalone) == nil)
        #expect(SVGSanitizer.clean("<svg><g></svg>", mode: .standalone) == nil)
    }
}
