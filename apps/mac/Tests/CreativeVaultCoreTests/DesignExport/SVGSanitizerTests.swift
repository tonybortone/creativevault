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

    @Test("too large, not an svg, or broken markup is refused")
    func refuses() {
        let big = "<svg xmlns=\"http://www.w3.org/2000/svg\">" + String(repeating: "<g/>", count: 60_000) + "</svg>"
        #expect(SVGSanitizer.clean(big, mode: .nested) == nil)
        #expect(SVGSanitizer.clean(big, mode: .standalone) != nil)
        #expect(SVGSanitizer.clean("<html><body/></html>", mode: .standalone) == nil)
        #expect(SVGSanitizer.clean("<svg><g></svg>", mode: .standalone) == nil)
    }
}
