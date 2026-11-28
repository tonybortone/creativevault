import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Safe XML")
struct SafeXMLTests {
    static let entity = """
        <?xml version="1.0"?><!DOCTYPE svg [<!ENTITY hosts SYSTEM "file:///etc/hosts">]>\
        <svg xmlns="http://www.w3.org/2000/svg"><text>&hosts;</text></svg>
        """

    @Test("a DOCTYPE or ENTITY declaration is refused in any case")
    func refusesDeclarations() {
        #expect(throws: SafeXML.ParseError.declarationRefused) { try SafeXML.parse(Self.entity) }
        #expect(throws: SafeXML.ParseError.declarationRefused) { try SafeXML.parse("<!doctype svg><svg/>") }
        #expect(throws: SafeXML.ParseError.declarationRefused) { try SafeXML.parse("<svg><!EnTiTy x \"y\"></svg>") }
        #expect(throws: SafeXML.ParseError.malformed) { try SafeXML.parse("<svg><g></svg>") }
        #expect((try? SafeXML.parse("<svg xmlns=\"http://www.w3.org/2000/svg\"><g/></svg>")) != nil)
    }

    @Test("an entity pointing at /etc/hosts never reaches any output")
    func entityNeverResolves() {
        #expect(SVGSanitizer.clean(Self.entity, mode: .standalone) == nil)
        #expect(SVGSanitizer.clean(Self.entity, mode: .nested) == nil)
        #expect(IconSVG.standalone(html: Self.entity, title: "Icon") == nil)
        #expect(IconSVG.image(svg: Self.entity, title: "Image") == nil)
        let hosts = (try? String(contentsOfFile: "/etc/hosts", encoding: .utf8)) ?? "localhost"
        let marker = hosts.split(separator: "\n").first { !$0.hasPrefix("#") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(String.init) ?? "localhost"
        let swatch = SwatchSVG.make(colours: [Save.Colour(name: "Ink", hex: "#0A0A0A")], title: "Colours") ?? ""
        #expect(!swatch.contains(marker))
    }

    @Test("an SVG file that names the SVG 1.1 DTD is read without it; one with an internal subset is still refused")
    func externalDoctype() throws {
        let illustrator = """
            <?xml version="1.0" encoding="utf-8"?>
            <!-- Generator: a design app -->
            <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
            <svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="20" height="10"><rect width="20" height="10" fill="#FF0000"/></svg>
            """
        #expect(!SafeXML.hasDeclaration(SafeXML.removingExternalDoctype(illustrator)))
        let logo = try #require(IconSVG.image(svg: illustrator, title: "Logo"))
        #expect(!logo.lowercased().contains("doctype") && !logo.contains("w3.org/Graphics"))
        #expect(try ParsedSVG(logo).all("rect").count == 1)
        #expect(IconSVG.image(svg: "<!DOCTYPE svg SYSTEM \"svg11.dtd\"><svg xmlns=\"http://www.w3.org/2000/svg\"/>", title: "Logo") != nil)

        // An internal subset, an entity, or a DOCTYPE after the root element: unchanged, refused.
        #expect(SafeXML.removingExternalDoctype(Self.entity) == Self.entity)
        let subset = "<!DOCTYPE svg PUBLIC \"-//W3C//DTD SVG 1.1//EN\" \"svg11.dtd\" [<!ATTLIST svg x CDATA #IMPLIED>]><svg/>"
        #expect(SafeXML.removingExternalDoctype(subset) == subset)
        #expect(IconSVG.image(svg: subset, title: "Logo") == nil)
        let late = "<svg xmlns=\"http://www.w3.org/2000/svg\"><!DOCTYPE svg></svg>"
        #expect(SafeXML.removingExternalDoctype(late) == late)
        #expect(IconSVG.image(svg: late, title: "Logo") == nil)
    }

    @Test("every character XML forbids is stripped, and tabs and line breaks stay")
    func stripsInvalid() {
        let input = "\u{0}a\u{8}b\u{B}c\u{C}d\u{E}e\u{1F}f\u{FFFE}g\u{FFFF}h\t\n\r"
        #expect(SafeXML.stripInvalid(input) == "abcdefgh\t\n\r")
        #expect(SafeXML.stripInvalid("plain") == "plain")
    }

    @Test("& < > \" ' are escaped in text and attributes")
    func escapes() throws {
        #expect(SafeXML.escapeText("a & b < c > d \" e ' f") == "a &amp; b &lt; c &gt; d &quot; e &apos; f")
        #expect(SafeXML.escapeAttribute("\"x\"\n'y'") == "&quot;x&quot;&#10;&apos;y&apos;")
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\"><text id=\"\(SafeXML.escapeAttribute("<a&b>\u{8}"))\">\(SafeXML.escapeText("</text><script>\u{1}"))</text></svg>"
        let parsed = try ParsedSVG(svg)
        #expect(parsed.all("script").isEmpty)
        #expect(parsed.all("text").first?.stringValue == "</text><script>")
        #expect(parsed.ids == ["<a&b>"])
    }
}
