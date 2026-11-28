import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Layer names")
struct LayerNamesTests {
    private func element(_ tag: String, id: String = "", cls: [String] = [], a: [String: String] = [:]) -> DesignLayout.Element {
        DesignLayout.Element(tag: tag, id: id, cls: cls, a: a, r: [0, 0, 10, 10])
    }

    @Test("a readable id comes first, humanised")
    func ids() {
        #expect(LayerNames.base(for: element("div", id: "hero-title")) == "Hero title")
        #expect(LayerNames.base(for: element("div", id: "heroTitle")) == "Hero title")
        #expect(LayerNames.base(for: element("div", id: "pricing_table")) == "Pricing table")
    }

    @Test("generated ids are skipped")
    func generatedIds() {
        #expect(LayerNames.looksGenerated("a1b2c3d4e5f6g7h8"))
        #expect(LayerNames.looksGenerated("section-12345"))
        #expect(!LayerNames.looksGenerated("hero-title"))
        #expect(LayerNames.base(for: element("section", id: "a1b2c3d4e5f6g7h8i9")) == "Section")
        #expect(LayerNames.base(for: element("div", id: "block-20261113", cls: ["card"])) == "Card")
    }

    @Test("aria-label next, cut at 40 characters")
    func labels() {
        #expect(LayerNames.base(for: element("button", a: ["aria-label": "Close menu"])) == "Close menu")
        let long = String(repeating: "word ", count: 20)
        let name = LayerNames.base(for: element("nav", a: ["aria-label": long]))
        #expect(name.hasSuffix("…"))
        #expect(name.count <= 41)
    }

    @Test("utility classes, module hashes and cv-N classes are skipped; BEM reads as words")
    func classes() {
        #expect(LayerNames.base(for: element("div", cls: ["cv-12", "flex", "md:px-4", "p-4", "bg-[#fff]", "Hero_title__a1B2c", "card__title--big"])) == "Card title big")
        #expect(!LayerNames.isMeaningful("rounded-lg"))
        #expect(!LayerNames.isMeaningful("text-sm"))
        #expect(!LayerNames.isMeaningful("styles_x9Fq2"))
        #expect(LayerNames.isMeaningful("card__title"))
        #expect(LayerNames.isMeaningful("hero"))
    }

    @Test("tag words when nothing else names it")
    func tags() {
        #expect(LayerNames.base(for: element("h2")) == "Heading 2")
        #expect(LayerNames.base(for: element("nav")) == "Navigation")
        #expect(LayerNames.base(for: element("p")) == "Paragraph")
        #expect(LayerNames.base(for: element("a")) == "Link")
        #expect(LayerNames.base(for: element("li")) == "Item")
        #expect(LayerNames.base(for: element("ol")) == "List")
        #expect(LayerNames.base(for: element("img", a: ["alt": "Team photo"])) == "Team photo")
        #expect(LayerNames.base(for: element("img")) == "Image")
        #expect(LayerNames.base(for: element("svg")) == "Icon")
        #expect(LayerNames.base(for: element("div")) == "Group")
    }

    @Test("repeats get a number, and text names stop at 40 characters")
    func uniqueAndText() {
        var names = LayerNames()
        #expect(names.unique("Button") == "Button")
        #expect(names.unique("Button") == "Button 2")
        #expect(names.unique("Button") == "Button 3")
        #expect(names.unique("Button 2") == "Button 2 2")
        #expect(LayerNames.text("Short") == "Short")
        let long = LayerNames.text("Linear is a better way to build products and plans")
        #expect(long == "Linear is a better way to build products…")
        #expect(LayerNames.text("  spaced\n  out  ") == "spaced out")
    }

    @Test("names with XML characters are escaped where they are written")
    func escaping() throws {
        let name = LayerNames.base(for: element("div", a: ["aria-label": "Tom & \"Jerry\" <Show>"]))
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\"><g id=\"\(SafeXML.escapeAttribute(name))\"/></svg>"
        let parsed = try ParsedSVG(svg)
        #expect(parsed.ids == ["Tom & \"Jerry\" <Show>"])
    }
}
