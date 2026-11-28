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
