import Foundation
import Testing
@testable import CreativeVaultCore

/// A Webflow copy read back for checks.
struct WebflowCopy {
    typealias Object = [String: WebflowJSON]
    let top: Object
    let nodes: [Object]
    let styles: [Object]

    init(_ json: String) throws {
        let value = try #require(WebflowJSON.decode(Data(json.utf8)))
        top = try #require(value.object)
        nodes = (top["payload"]?["nodes"]?.array ?? []).compactMap(\.object)
        styles = (top["payload"]?["styles"]?.array ?? []).compactMap(\.object)
    }

    var root: Object { nodes[0] }
    var elements: [Object] { nodes.filter { $0["text"]?.bool != true } }

    func node(_ id: String) -> Object? { nodes.first { $0["_id"]?.string == id } }
    func children(_ node: Object) -> [Object] { (node["children"]?.array ?? []).compactMap { $0.string.flatMap(self.node) } }
    func type(_ node: Object) -> String { node["text"]?.bool == true ? "text" : node["type"]?.string ?? "" }
    func types(_ node: Object) -> [String] { children(node).map(type) }
    func nodes(_ type: String) -> [Object] { nodes.filter { self.type($0) == type } }

    /// All the text inside a node.
    func text(_ node: Object) -> String {
        if node["text"]?.bool == true { return node["v"]?.string ?? "" }
        return children(node).map(text).joined()
    }

    func style(_ node: Object) -> Object? {
        guard let id = node["classes"]?.array?.first?.string else { return nil }
        return styles.first { $0["_id"]?.string == id }
    }

    func styleLess(_ node: Object) -> String { style(node)?["styleLess"]?.string ?? "" }

    func declarations(_ node: Object) -> [String: String] {
        var out: [String: String] = [:]
        for part in styleLess(node).split(separator: ";") {
            guard let colon = part.firstIndex(of: ":") else { continue }
            out[part[..<colon].trimmingCharacters(in: .whitespaces)] = part[part.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return out
    }
}

/// Lowercase UUID shaped ids, counted from one, for stable output.
final class SeededIDs {
    private var n = 0
    func next() -> String {
        n += 1
        return String(format: "00000000-0000-4000-8000-%012x", n)
    }
}

@Suite("Webflow copy")
struct WebflowXscpTests {
    typealias Element = DesignLayout.Element
    static let saveID = "01M7TEST0000000000000000AB"

    static let base: [String: String] = [
        "display": "block", "color": "rgb(10, 10, 10)", "-webkit-text-fill-color": "rgb(10, 10, 10)", "font-family": "Helvetica",
        "font-size": "16px", "font-weight": "400", "font-style": "normal", "line-height": "normal", "letter-spacing": "normal",
        "text-align": "start", "text-transform": "none", "white-space": "normal", "visibility": "visible",
    ]

    static func el(_ tag: String, _ r: [Double] = [0, 0, 400, 40], s: [String: String] = [:], a: [String: String] = [:], svg: String? = nil, k: [DesignLayout.Node] = []) -> Element {
        Element(tag: tag, a: a, r: r, s: base.merging(s) { $1 }, svg: svg, k: k)
    }

    static func text(_ string: String, _ r: [Double] = [0, 0, 120, 18], lead: Bool = false, trail: Bool = false) -> DesignLayout.Node {
        .text(.init(lead: lead, trail: trail, l: [.init(s: string, r: r, b: r[1] + 14)]))
    }

    static func layout(_ root: Element, viewport: Double = 1280, backdrop: String? = "rgb(255, 255, 255)") -> DesignLayout {
        DesignLayout(size: [root.r[2], root.r[3]], viewport: [viewport, 900], backdrop: backdrop, root: root)
    }

    private func make(_ layout: DesignLayout, background: RGBA? = nil) throws -> (WebflowXscp.Result, WebflowCopy) {
        let ids = SeededIDs()
        let result = try WebflowXscp.make(layout, saveID: Self.saveID, title: "Test", background: background, newID: ids.next)
        return (result, try WebflowCopy(result.json))
    }

    private func fixture(_ name: String) throws -> (WebflowXscp.Result, WebflowCopy) {
        try make(try DesignFixtures.layout(name))
    }

    static func knownGood() throws -> WebflowJSON {
        try #require(WebflowJSON.decode(Data(contentsOf: DesignFixtures.folder.appendingPathComponent("webflow-known-good.json"))))
    }

    // MARK: Envelope and validation

    @Test("the envelope has Webflow's keys, and nothing but nodes and classes in the payload")
    func envelope() throws {
        let (result, copy) = try fixture("card")
        #expect(Set(copy.top.keys) == ["type", "payload", "meta"])
        #expect(copy.top["type"]?.string == "@webflow/XscpData")
        #expect(Set(copy.top["payload"]?.object?.keys ?? [:].keys) == ["nodes", "styles", "assets", "ix1", "ix2"])
        #expect(copy.top["payload"]?["assets"]?.array?.isEmpty == true)
        #expect(copy.top["payload"]?["ix1"]?.array?.isEmpty == true)
        #expect(Set(copy.top["payload"]?["ix2"]?.object?.keys ?? [:].keys) == ["interactions", "events", "actionLists"])
        #expect(Set(copy.top["meta"]?.object?.keys ?? [:].keys) == ["unlinkedSymbolCount", "droppedLinks", "dynBindRemovedCount", "dynListBindRemovedCount",
                                                                    "paginationRemovedCount", "universalBindingsRemovedCount", "codeComponentsRemovedCount"])
        #expect(copy.top["meta"]?.object?.values.allSatisfy { $0 == .int(0) } == true)
        #expect(!result.json.contains("\\/"))
        // The Designer's own copies start like this, so ours do too.
        #expect(result.json.hasPrefix("{\"type\":\"@webflow/XscpData\",\"payload\":{"))
        #expect(result.json.contains("},\"meta\":{"))
    }

    @Test("every layout fixture makes a copy that validates, parents before children", arguments: DesignFixtures.layoutNames)
    func fixturesValidate(_ name: String) throws {
        let (result, copy) = try fixture(name)
        #expect(WebflowXscp.validate(Data(result.json.utf8)) == [])
        let index = Dictionary(uniqueKeysWithValues: copy.nodes.enumerated().map { ($0.element["_id"]!.string!, $0.offset) })
        for (i, node) in copy.nodes.enumerated() {
            for child in node["children"]?.array ?? [] { #expect(index[child.string!]! > i) }
        }
        let ids = copy.nodes.compactMap { $0["_id"]?.string }
        #expect(ids.allSatisfy { $0.range(of: #"^[0-9a-f-]{36}$"#, options: .regularExpression) != nil })
        for (key, declarations) in copy.styles.map({ ($0["name"]!.string!, $0["styleLess"]!.string!) }) {
            #expect(!declarations.lowercased().contains("url("), "\(key)")
            #expect(!declarations.contains("!important") && !declarations.contains("var("), "\(key)")
        }
    }

    @Test("our own known good copy validates")
    func knownGoodValidates() throws {
        let data = try Data(contentsOf: DesignFixtures.folder.appendingPathComponent("webflow-known-good.json"))
        #expect(WebflowXscp.validate(data) == [])
    }

    /// The known good copy with one change, as JSON.
    private func broken(_ change: (inout [[String: WebflowJSON]], inout [[String: WebflowJSON]]) -> Void) throws -> [String] {
        let good = try Self.knownGood()
        var top = try #require(good.object)
        var payload = try #require(top["payload"]?.object)
        var nodes = (payload["nodes"]?.array ?? []).compactMap(\.object)
        var styles = (payload["styles"]?.array ?? []).compactMap(\.object)
        change(&nodes, &styles)
        payload["nodes"] = .array(nodes.map { .object($0) })
        payload["styles"] = .array(styles.map { .object($0) })
        top["payload"] = .object(payload)
        return WebflowXscp.validate(Data(try WebflowJSON.object(top).encoded().utf8))
    }

    private func setData(_ node: inout [String: WebflowJSON], _ key: String, _ value: WebflowJSON) {
        var data = node["data"]?.object ?? [:]
        data[key] = value
        node["data"] = .object(data)
    }

    @Test("validate refuses an orphan, a node with two parents, an empty heading and a block beside text")
    func refusesStructure() throws {
        let orphan = try broken { nodes, _ in nodes.append(["_id": "ffffffff-0000-4000-8000-000000000001", "text": true, "v": "Lost"]) }
        #expect(orphan.contains { $0.contains("orphan") })

        let twoParents = try broken { nodes, _ in
            var heading = nodes[1]
            heading["children"] = ["7d1f0c2a-31b4-4c1e-9a52-000000000003", "7d1f0c2a-31b4-4c1e-9a52-000000000005"]
            nodes[1] = heading
        }
        #expect(twoParents.contains { $0.contains("two parents") })

        let empty = try broken { nodes, _ in
            nodes[1]["children"] = []
            nodes.remove(at: 2)
        }
        #expect(empty.contains { $0.contains("Heading") && $0.contains("empty") })

        let besideText = try broken { nodes, _ in
            var root = nodes[0]
            root["children"] = .array((root["children"]?.array ?? []) + [.string("ffffffff-0000-4000-8000-000000000002")])
            nodes[0] = root
            nodes.append(["_id": "ffffffff-0000-4000-8000-000000000002", "text": true, "v": "Loose text"])
        }
        #expect(besideText.contains { $0.contains("block beside text") })

        let notRoot = try broken { nodes, _ in nodes.swapAt(0, 1) }
        #expect(!notRoot.isEmpty)
    }

    @Test("validate refuses an embed with a script and links outside the allowlist")
    func refusesUnsafe() throws {
        let script = try broken { nodes, _ in
            let markup = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 10\"><script>alert(1)</script><rect width=\"10\" height=\"10\"/></svg>"
            var embed: [String: WebflowJSON] = ["_id": "ffffffff-0000-4000-8000-000000000003", "type": "HtmlEmbed", "tag": "div", "classes": [], "children": [], "v": .string(markup)]
            setData(&embed, "embed", ["type": "html", "meta": ["html": .string(markup), "div": false, "script": false, "compilable": false, "iframe": false]])
            nodes.append(embed)
            nodes[0]["children"] = .array((nodes[0]["children"]?.array ?? []) + [.string("ffffffff-0000-4000-8000-000000000003")])
        }
        #expect(script.contains { $0.contains("not clean") })

        for href in ["javascript:alert(1)", " JaVa\tScript:alert(1)", "data:text/html,<script>alert(1)</script>", "file:///etc/hosts"] {
            let problems = try broken { nodes, _ in setData(&nodes[5], "link", ["mode": "external", "url": .string(href)]) }
            #expect(problems.contains { $0.contains("allowlist") }, "\(href)")
        }
        let image = try broken { nodes, _ in setData(&nodes[7], "attr", ["id": "", "src": "javascript:alert(1)", "alt": ""]) }
        #expect(image.contains { $0.contains("allowlist") })
        let custom = try broken { nodes, _ in setData(&nodes[0], "xattr", [["name": "data-user-id", "value": "42"]]) }
        #expect(custom.contains { $0.contains("data-user-id") })
        let style = try broken { _, styles in styles[0]["styleLess"] = "background-image: url(https://example.com/a.png); color: red !important;" }
        #expect(style.contains { $0.contains("url(") })
        #expect(WebflowXscp.validate(Data("[]".utf8)) != [])
        #expect(WebflowXscp.validate(Data("{\"type\":\"@webflow/XscpData\"}".utf8)) != [])
    }

    @Test("our node data has the same keys as the known good copy, type by type")
    func sameDataKeys() throws {
        let good = try WebflowCopy(try Self.knownGood().encoded())
        var ours: [WebflowCopy.Object] = []
        for name in ["card", "page"] { ours += try fixture(name).1.elements }
        for type in ["Block", "Heading", "Paragraph", "Link", "Image"] {
            let expected = try #require(good.nodes(type).first?["data"]?.object.map { Set($0.keys) })
            let mine = ours.filter { $0["type"]?.string == type }
            #expect(!mine.isEmpty, "\(type)")
            for node in mine { #expect(Set(node["data"]?.object?.keys ?? [:].keys) == expected, "\(type)") }
            let nodeKeys = Set(good.nodes(type).first!.keys)
            for node in mine { #expect(Set(node.keys) == nodeKeys, "\(type)") }
        }
    }

    // MARK: Classes

    @Test("classes are named cv, the save id's last four, then the layer name")
    func classPrefix() throws {
        let (_, copy) = try fixture("card")
        #expect(!copy.styles.isEmpty)
        for style in copy.styles {
            let name = style["name"]?.string ?? ""
            #expect(name.hasPrefix("cv-00ab-"), "\(name)")
            #expect(name.range(of: #"^cv-[a-z0-9]{1,4}-[a-z0-9-]{1,30}(-[0-9]+)?$"#, options: .regularExpression) != nil, "\(name)")
            #expect(style["comb"]?.string == "" && style["fake"]?.bool == false && style["type"]?.string == "class")
        }
        #expect(copy.style(copy.root)?["name"]?.string == "cv-00ab-field-notes")
        let (_, page) = try fixture("page")
        #expect(page.style(page.root)?["name"]?.string == "cv-00ab-page")
        let (_, plain) = try make(Self.layout(Self.el("div", k: [Self.text("Hi")])))
        #expect(plain.style(plain.root)?["name"]?.string == "cv-00ab-test", "a root with no name of its own takes the save title")
    }

    @Test("identical styles share one class")
    func sharedClasses() throws {
        let (_, copy) = try fixture("page")
        let less = copy.styles.compactMap { $0["styleLess"]?.string }
        #expect(Set(less).count == less.count)
        let rows = copy.nodes("Block").filter { copy.style($0)?["name"]?.string == "cv-00ab-row" }
        #expect(rows.count == 3)
        #expect(Set(rows.compactMap { $0["classes"]?.array?.first?.string }).count == 1)
        let headings = copy.nodes("Heading").filter { $0["tag"]?.string == "h3" }
        #expect(headings.count == 3)
        #expect(Set(headings.compactMap { $0["classes"]?.array?.first?.string }).count == 1)
    }

    @Test("gaps use Webflow's names, and equal grid tracks become fr")
    func grid() throws {
        let (_, copy) = try fixture("page")
        let grid = try #require(copy.elements.first { copy.declarations($0)["display"] == "grid" })
        let d = copy.declarations(grid)
        #expect(d["grid-row-gap"] == "16px" && d["grid-column-gap"] == "16px")
        #expect(d["grid-template-columns"] == "1fr 1fr 1fr")
        for style in copy.styles {
            let less = style["styleLess"]?.string ?? ""
            #expect(!less.hasPrefix("row-gap") && !less.contains(" row-gap:") && !less.hasPrefix("column-gap") && !less.contains(" column-gap:"))
        }
        let uneven = Self.el("div", s: ["display": "grid", "grid-template-columns": "[full-start] 200px 100.5px [full-end]"], k: [.element(Self.el("div", k: [Self.text("One")]))])
        let (_, other) = try make(Self.layout(uneven))
        #expect(other.declarations(other.root)["grid-template-columns"] == "200px 100.5px")
    }

    @Test("the root carries all inherited typography and the page colour behind it")
    func rootTypography() throws {
        let (_, copy) = try fixture("mixed-inline")
        let d = copy.declarations(copy.root)
        for prop in CSSTable.inherited { #expect(d[prop] != nil, "\(prop)") }
        #expect(d["font-family"] == "Helvetica")
        #expect(d["background-color"] == "#ffffff")
        let paragraph = try #require(copy.nodes("Paragraph").first)
        #expect(copy.declarations(paragraph)["font-family"] == nil, "inherited values that match the parent stay out")

        let (_, banner) = try fixture("gradient-text")
        let b = banner.declarations(banner.root)
        #expect(b["background-color"] == "#09090b")
        #expect(b["background-image"]?.hasPrefix("linear-gradient(") == true)
        #expect(b["position"] == nil, "the root is placed by the paste, not by its old page")

        let (_, given) = try make(try DesignFixtures.layout("mixed-inline"), background: RGBA(r: 0.5, g: 0.5, b: 0.5, a: 0.5))
        #expect(given.declarations(given.root)["background-color"] == "rgba(128, 128, 128, 0.5)")
        let (_, card) = try fixture("card")
        #expect(card.declarations(card.root)["background-color"] == "#ffffff", "its own background stays")
        #expect(card.declarations(card.root)["max-width"] == "322px")
    }

    @Test("headings and paragraphs keep their own margins and type sizes")
    func forcedTypography() throws {
        let (_, copy) = try fixture("card")
        let heading = try #require(copy.nodes("Heading").first)
        let d = copy.declarations(heading)
        #expect(d["margin-top"] == "0px" && d["margin-bottom"] == "8px")
        #expect(d["font-size"] == "20px" && d["font-weight"] == "700" && d["line-height"] == "normal")
        #expect(d["letter-spacing"] == "-0.2px")
        let paragraph = try #require(copy.nodes("Paragraph").first)
        #expect(copy.declarations(paragraph)["color"] == "rgba(10, 10, 10, 0.7)")
    }

    @Test("WebKit's own values never leave as they are: its default font, auto minimum sizes and float noise")
    func webkitValues() throws {
        #expect(CSSFont.firstFamily("-webkit-standard") == "Inter")
        let root = Self.el("div", s: ["display": "flex", "font-family": "-webkit-standard"], k: [
            .element(Self.el("h3", s: ["min-width": "auto", "min-height": "auto", "font-size": "18.719999px", "margin-top": "18.71875px",
                                       "font-family": "\"Northwind Sans\", -webkit-body"], k: [Self.text("Plan")])),
        ])
        let (_, copy) = try make(Self.layout(root))
        #expect(copy.declarations(copy.root)["font-family"] == "serif")
        let heading = copy.declarations(try #require(copy.nodes("Heading").first))
        #expect(heading["min-width"] == nil && heading["min-height"] == nil)
        #expect(heading["font-size"] == "18.72px" && heading["margin-top"] == "18.72px")
        #expect(heading["font-family"] == "\"Northwind Sans\", serif")
    }

    // MARK: Elements

    @Test("a paragraph with bold, italic and a link stays one paragraph of inline nodes")
    func mixedInline() throws {
        let (_, copy) = try fixture("mixed-inline")
        let paragraph = try #require(copy.nodes("Paragraph").first)
        #expect(copy.types(paragraph) == ["text", "Strong", "text", "Emphasized", "text", "Link", "text"])
        #expect(copy.text(paragraph) == "Plain words, bold words, italic words and a link share one paragraph that wraps onto more lines.")
        #expect(copy.nodes("Block").count == 1)
    }

    @Test("links styled as buttons stay links, side by side in one text block, with the space between them")
    func inlineButtons() throws {
        let (_, copy) = try fixture("inline-button")
        #expect(copy.root["data"]?["text"]?.bool == true)
        #expect(copy.types(copy.root) == ["Link", "text", "Link"])
        let links = copy.children(copy.root).filter { $0["type"]?.string == "Link" }
        #expect(links.map { $0["data"]?["link"]?["url"]?.string } == ["https://example.com/start", "https://example.com/method"])
        #expect(copy.text(copy.root) == "Start building Read the method")
        let primary = copy.declarations(links[0])
        #expect(primary["background-color"] == "#4f46e5")
        #expect(primary["display"] == nil, "a link is inline on its own")
        #expect(primary["color"] != nil && primary["text-decoration-line"] != nil)
    }

    @Test("a card keeps its id, its image link, its heading and paragraph, and wraps the lone link in a text block")
    func card() throws {
        let (_, copy) = try fixture("card")
        #expect(copy.root["type"]?.string == "Block")
        #expect(copy.root["data"]?["attr"]?["id"]?.string == "field-notes")
        #expect(copy.types(copy.root) == ["Image", "Block"])
        let image = try #require(copy.nodes("Image").first)
        #expect(image["data"]?["attr"]?["src"]?.string == "https://example.com/field.jpg")
        #expect(image["data"]?["attr"]?["alt"]?.string == "Northwind field team")
        #expect(image["data"]?["img"] == nil, "no asset record")
        let size = copy.declarations(image)
        #expect(size["width"] == "320px" && size["height"] == "160px")
        let body = copy.children(copy.root)[1]
        #expect(copy.types(body) == ["Heading", "Paragraph", "Block"])
        let wrapper = copy.children(body)[2]
        #expect(wrapper["data"]?["text"]?.bool == true && wrapper["classes"]?.array?.isEmpty == true)
        #expect(copy.types(wrapper) == ["Link"])
        #expect(copy.text(body).contains("every Friday & shared with everyone."))
    }

    @Test("a page becomes one block named Page, with semantic tags kept and text never beside a block")
    func page() throws {
        let (_, copy) = try fixture("page")
        #expect(copy.root["tag"]?.string == "div")
        #expect(copy.types(copy.root) == ["Block", "Block", "Block"])
        #expect(copy.children(copy.root).map { $0["tag"]?.string } == ["header", "main", "footer"])
        let footer = copy.children(copy.root)[2]
        #expect(copy.types(footer) == ["Block"])
        #expect(copy.children(footer)[0]["data"]?["text"]?.bool == true)
        #expect(copy.text(footer) == "Made at Northwind")
        let sections = copy.nodes("Block").filter { $0["tag"]?.string == "section" }
        #expect(sections.compactMap { $0["data"]?["attr"]?["id"]?.string } == ["plans", "team"])
        let nav = try #require(copy.nodes("Block").first { $0["tag"]?.string == "nav" })
        #expect(copy.types(nav) == ["Link", "Link"])
        #expect(copy.children(nav).map { $0["data"]?["link"]?["url"]?.string } == ["#plans", "#team"])
    }

    @Test("only aria and role attributes go across, never data attributes")
    func attributes() throws {
        let root = Self.el("div", a: ["data-user-id": "42", "aria-label": "Close dialog", "role": "dialog", "title": "Hint", "aria-hidden": "false", "onclick": "x()"],
                           k: [Self.text("Hello")])
        let (_, copy) = try make(Self.layout(root))
        let xattr = copy.root["data"]?["xattr"]?.array ?? []
        #expect(xattr.compactMap { $0["name"]?.string } == ["aria-hidden", "aria-label", "role"])
        #expect(Set(copy.root["data"]?["attr"]?.object?.keys ?? [:].keys) == ["id"])
        let button = Self.el("div", k: [.element(Self.el("button", a: ["aria-label": "Send"], k: [Self.text("Send")]))])
        let (_, form) = try make(Self.layout(button))
        let link = try #require(form.nodes("Link").first)
        #expect(link["data"]?["button"]?.bool == true)
        #expect(link["data"]?["link"]?["url"]?.string == "#")
        #expect((link["data"]?["xattr"]?.array ?? []).contains { $0["name"]?.string == "role" && $0["value"]?.string == "button" })
    }

    @Test("links keep only web, mail, phone and anchor addresses")
    func links() throws {
        let hrefs = ["javascript:alert(1)", "data:text/html,x", "mailto:hello@example.com", "tel:+15550100", "/relative", "#top", "https://example.com/a?b=1&c=2", " java\tscript:x"]
        let root = Self.el("div", k: hrefs.map { .element(Self.el("a", s: ["display": "block"], a: ["href": $0], k: [Self.text("Go")])) })
        let (_, copy) = try make(Self.layout(root))
        let urls = copy.nodes("Link").compactMap { $0["data"]?["link"]?["url"]?.string }
        #expect(urls == ["#", "#", "mailto:hello@example.com", "tel:+15550100", "#", "#top", "https://example.com/a?b=1&c=2", "#"])
    }

    @Test("image sources must be web or picture data addresses, else a grey block named after the image")
    func images() throws {
        let sources = ["https://example.com/a.jpg", "/a.jpg", "javascript:alert(1)", "data:image/svg+xml;base64,PHN2Zy8+", "data:image/png;base64,iVBORw0KGgo="]
        let root = Self.el("div", k: sources.enumerated().map { i, src in
            .element(Self.el("img", [0, Double(i) * 50, 80, 40], s: ["display": "inline"], a: ["src": src, "alt": "Picture \(i)"]))
        })
        let (result, copy) = try make(Self.layout(root))
        #expect(copy.nodes("Image").compactMap { $0["data"]?["attr"]?["src"]?.string } == ["https://example.com/a.jpg", "data:image/png;base64,iVBORw0KGgo="])
        let grey = copy.nodes("Block").filter { copy.declarations($0)["background-color"] == "#d9d9d9" }
        #expect(grey.count == 3)
        #expect(grey.allSatisfy { copy.declarations($0)["width"] == "80px" && copy.declarations($0)["display"] == "inline-block" })
        #expect(result.dropped == ["Image: Picture 1", "Image: Picture 2", "Image: Picture 3"])
        #expect(copy.declarations(copy.nodes("Image")[0])["display"] == "inline")
    }

    @Test("background pictures never go across; gradients do")
    func backgrounds() throws {
        let root = Self.el("div", k: [
            .element(Self.el("div", s: ["background-image": "url(\"https://example.com/a.jpg\"), linear-gradient(rgb(0, 0, 0), rgb(255, 255, 255))"], a: ["aria-label": "Photo"], k: [Self.text("On a photo")])),
            .element(Self.el("div", s: ["background-image": "linear-gradient(90deg, rgb(79, 70, 229) 0%, rgba(236, 72, 153, 0.5) 100%)"], k: [Self.text("On a gradient")])),
        ])
        let (result, copy) = try make(Self.layout(root))
        let blocks = copy.children(copy.root)
        #expect(copy.declarations(blocks[0])["background-image"] == nil)
        #expect(copy.declarations(blocks[1])["background-image"] == "linear-gradient(90deg, #4f46e5 0%, rgba(236, 72, 153, 0.5) 100%)")
        #expect(result.dropped == ["Background image: Photo"])
    }

    @Test("an inline SVG becomes a clean embed at its own size; one over 50,000 characters is dropped")
    func svgEmbeds() throws {
        let small = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\" onload=\"alert(1)\" data-user-id=\"42\"><script>alert(1)</script><path d=\"M0 0L24 24\" fill=\"rgb(79, 70, 229)\" data-track=\"x\"/></svg>"
        let huge = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><path d=\"M0 0" + String(repeating: " L1 1", count: 12_000) + "\"/></svg>"
        let root = Self.el("div", k: [
            .element(Self.el("svg", [0, 0, 24, 24], s: ["display": "inline"], a: ["aria-label": "Plus"], svg: small)),
            .element(Self.el("svg", [0, 30, 24, 24], a: ["aria-label": "Map"], svg: huge)),
            .element(Self.el("svg", [0, 60, 24, 24], a: ["aria-label": "Lost"])),
        ])
        let (result, copy) = try make(Self.layout(root))
        let embeds = copy.nodes("HtmlEmbed")
        #expect(embeds.count == 1)
        let markup = try #require(embeds.first?["v"]?.string)
        #expect(embeds.first?["data"]?["embed"]?["meta"]?["html"]?.string == markup)
        #expect(!markup.contains("script") && !markup.contains("onload") && !markup.contains("data-"))
        #expect(!WebflowXscp.embedIsSafe("<svg xmlns=\"http://www.w3.org/2000/svg\" data-user-id=\"42\"/>"))
        let svg = try ParsedSVG(markup)
        #expect(svg.root[attribute: "width"] == "24" && svg.root[attribute: "height"] == "24")
        #expect(SVGSanitizer.clean(markup, mode: .nested) == markup)
        let d = copy.declarations(embeds[0])
        #expect(d["display"] == "inline-block" && d["width"] == "24px" && d["height"] == "24px")
        #expect(result.dropped == ["Icon: Map", "Icon: Lost"])
    }

    @Test("each embed's ids get the copy's own prefix, and its references follow them")
    func embedIDs() throws {
        let icon = "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" viewBox=\"0 0 24 24\" aria-labelledby=\"t\"><title id=\"t\">Star</title>"
            + "<defs><linearGradient id=\"cv1-g\"><stop offset=\"0\" stop-color=\"#FF0000\"/></linearGradient><clipPath id=\"clip0\"><rect width=\"24\" height=\"24\"/></clipPath></defs>"
            + "<rect width=\"24\" height=\"24\" fill=\"url(#cv1-g)\" clip-path=\"url('#clip0')\"/><use xlink:href=\"#clip0\"/></svg>"
        let root = Self.el("div", k: [
            .element(Self.el("svg", [0, 0, 24, 24], s: ["display": "inline"], svg: icon)),
            .element(Self.el("svg", [30, 0, 24, 24], s: ["display": "inline"], svg: icon)),
        ])
        let (_, copy) = try make(Self.layout(root))
        let embeds = copy.nodes("HtmlEmbed").compactMap { $0["v"]?.string }
        #expect(embeds.count == 2)
        var seen: Set<String> = []
        for (index, markup) in embeds.enumerated() {
            let svg = try ParsedSVG(markup)
            let ids = svg.ids
            #expect(ids.allSatisfy { $0.hasPrefix("cv-") && $0.contains("-e\(index + 1)-") }, "\(ids)")
            for id in ids { #expect(seen.insert(id).inserted, "\(id) is in two embeds") }
            let rect = try #require(svg.all("rect").last)
            #expect(rect[attribute: "fill"] == "url(#\(ids.first { $0.hasSuffix("cv1-g") } ?? ""))")
            #expect(rect[attribute: "clip-path"] == "url(#\(ids.first { $0.hasSuffix("clip0") } ?? ""))")
            #expect(svg.all("use").first?[attribute: "xlink:href"] == "#" + (ids.first { $0.hasSuffix("clip0") } ?? ""))
            #expect(svg.root[attribute: "aria-labelledby"] == ids.first { $0.hasSuffix("-t") })
        }
        let single = try #require(try WebflowXscp.icon(svg: icon, saveID: "01M7TEST0000000000000000AB", title: "Star"))
        #expect(single.json.contains("id=\\\"cv-00ab-e1-clip0\\\"") && single.json.contains("url(#cv-00ab-e1-clip0)"))
    }

    @Test("a video and a frame become rebuilt embeds with only safe attributes")
    func media() throws {
        let root = Self.el("div", k: [
            .element(Self.el("video", [0, 0, 320, 180], a: ["src": "https://example.com/clip.mp4", "poster": "https://example.com/clip.jpg\" onerror=\"x", "title": "Clip"])),
            .element(Self.el("video", [0, 200, 320, 180], a: ["src": "http://example.com/clip.mp4"])),
            .element(Self.el("iframe", [0, 400, 560, 315], a: ["src": "https://example.com/map", "width": "560", "height": "315", "title": "Map & more"])),
            .element(Self.el("iframe", [0, 720, 560, 315], a: ["src": "about:blank"])),
            .element(Self.el("canvas", [0, 1040, 100, 100])),
        ])
        let (result, copy) = try make(Self.layout(root))
        let embeds = copy.nodes("HtmlEmbed").compactMap { $0["v"]?.string }
        #expect(embeds.count == 2)
        #expect(embeds.first?.hasPrefix("<video src=\"https://example.com/clip.mp4\"") == true)
        #expect(embeds.first?.hasSuffix(" controls muted playsinline></video>") == true)
        #expect(embeds.last == "<iframe src=\"https://example.com/map\" width=\"560\" height=\"315\" title=\"Map &amp; more\" loading=\"lazy\"></iframe>")
        #expect(copy.nodes("HtmlEmbed").last?["data"]?["embed"]?["meta"]?["iframe"]?.bool == true)
        for embed in embeds { #expect(WebflowXscp.embedIsSafe(embed)) }
        #expect(!WebflowXscp.embedIsSafe("<iframe src=\"https://example.com\" srcdoc=\"x\"></iframe>"))
        #expect(!WebflowXscp.embedIsSafe("<video src=\"http://example.com/a.mp4\"></video>"))
        #expect(!WebflowXscp.embedIsSafe("<div><script>alert(1)</script></div>"))
        #expect(result.dropped == ["Video: Group", "Frame: Group", "Media: Group"])
    }

    @Test("form fields become plain elements without their values")
    func forms() throws {
        let root = Self.el("form", k: [
            .element(Self.el("label", k: [Self.text("Email")])),
            .element(Self.el("input", [0, 20, 200, 32], s: ["display": "inline-block"], a: ["type": "email", "name": "email", "placeholder": "you@example.com"])),
            .element(Self.el("input", [0, 60, 80, 32], s: ["display": "inline-block"], a: ["type": "submit", "title": "Join"])),
        ])
        let (_, copy) = try make(Self.layout(root))
        let dom = copy.nodes("DOM")
        #expect(dom.compactMap { $0["data"]?["tag"]?.string } == ["label", "input"])
        let attributes = dom[1]["data"]?["attributes"]?.array ?? []
        #expect(attributes.compactMap { $0["name"]?.string } == ["type", "placeholder"])
        #expect(copy.text(dom[0]) == "Email")
        let submit = try #require(copy.nodes("Link").first)
        #expect(submit["data"]?["button"]?.bool == true && copy.text(submit) == "Join")
        #expect(copy.declarations(dom[1])["width"] == "200px")
    }

    @Test("an icon is one block holding one clean embed, without a style sheet")
    func icon() throws {
        let item = try DesignFixtures.item("design/2026-11-20-plus-icon-01M73E28JT97KB6CQ643DZVMXX")
        let html = try String(contentsOf: try #require(item.htmlURL), encoding: .utf8)
        let svg = try #require(IconSVG.standalone(html: html, title: item.title))
        let ids = SeededIDs()
        let result = try #require(try WebflowXscp.icon(svg: svg + "", saveID: item.id, title: item.title, newID: ids.next))
        #expect(WebflowXscp.validate(Data(result.json.utf8)) == [])
        let copy = try WebflowCopy(result.json)
        #expect(copy.types(copy.root) == ["HtmlEmbed"])
        let markup = try #require(copy.nodes("HtmlEmbed").first?["v"]?.string)
        #expect(!markup.contains("<style") && !markup.contains("script"))
        #expect(try ParsedSVG(markup).root[attribute: "id"] == nil)
        let styled = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 4 4\"><style>.a { fill: red; }</style><rect class=\"a\" width=\"4\" height=\"4\" style=\"fill: blue\"/></svg>"
        let clean = try #require(IconSVG.standalone(html: styled, title: "Dot"))
        let dot = try #require(try WebflowXscp.icon(svg: clean, saveID: item.id, title: "Dot"))
        #expect(!dot.json.contains("<style"))
        #expect(dot.json.contains("fill=\\\"blue\\\""))
        #expect(try WebflowXscp.icon(svg: "<div/>", saveID: item.id, title: "No") == nil)
    }

    // MARK: Limits

    @Test("past 3000 elements the copy is cut and says so")
    func limit() throws {
        func layout(_ children: Int) -> DesignLayout {
            Self.layout(Self.el("div", [0, 0, 400, Double(children) * 10], k: (0..<children).map { i in
                .element(Self.el("div", [0, Double(i) * 10, 400, 10], s: ["background-color": "rgb(255, 0, 0)"]))
            }))
        }
        let (cut, cutCopy) = try make(layout(3000))
        #expect(cut.truncated)
        #expect(cutCopy.elements.count == WebflowXscp.maxElements)
        #expect(WebflowXscp.validate(Data(cut.json.utf8)) == [])
        let (whole, wholeCopy) = try make(layout(2999))
        #expect(!whole.truncated)
        #expect(wholeCopy.elements.count == 3000)
        var walked = layout(10)
        walked.truncated = true
        #expect(try make(walked).0.truncated)
    }

    @Test("a narrower block is held at its width and stays centred; a spacer keeps its size")
    func sizes() throws {
        let root = Self.el("div", [0, 0, 1000, 300], k: [
            .element(Self.el("div", [200, 0, 600, 100], s: ["margin-left": "200px", "margin-right": "200px", "max-width": "552px", "padding-left": "24px", "padding-right": "24px"],
                             k: [Self.text("Centred")])),
            .element(Self.el("div", [0, 100, 300, 40], k: [Self.text("Narrow")])),
            .element(Self.el("div", [0, 140, 1000, 1], s: ["background-color": "rgb(0, 0, 0)"])),
            .element(Self.el("div", [10, 150, 50, 50], s: ["position": "absolute", "top": "150px", "left": "10px", "right": "940px"], k: [Self.text("Pinned")])),
        ])
        let (_, copy) = try make(Self.layout(root, viewport: 1000))
        let kids = copy.children(copy.root)
        let centred = copy.declarations(kids[0])
        #expect(centred["max-width"] == "600px", "a content-box max width grows by its padding")
        #expect(centred["margin-left"] == "auto" && centred["margin-right"] == "auto")
        #expect(copy.declarations(kids[1])["max-width"] == "300px")
        #expect(copy.declarations(kids[2])["width"] == "1000px" && copy.declarations(kids[2])["height"] == "1px")
        let pinned = copy.declarations(kids[3])
        #expect(pinned["width"] == "50px" && pinned["top"] == "150px" && pinned["left"] == "10px" && pinned["right"] == nil)
        #expect(copy.declarations(copy.root)["max-width"] == nil, "as wide as its page")

        let (_, banner) = try fixture("gradient-text")
        let glow = try #require(banner.elements.first { banner.declarations($0)["position"] == "absolute" })
        let g = banner.declarations(glow)
        #expect(g["right"] == "24px" && g["top"] == "24px" && g["left"] == nil && g["bottom"] == nil, "pinned to the nearer sides")
    }

    @Test("a picture the render could not load and that has no size of its own keeps its own size in Webflow")
    func collapsedImage() throws {
        let root = Self.el("div", k: [
            .element(Self.el("img", [0, 0, 177, 22], s: ["display": "inline"], a: ["src": "https://example.com/photo.jpg", "alt": "A photo that never loads"])),
            .element(Self.el("img", [0, 30, 320, 160], s: ["display": "block"], a: ["src": "https://example.com/wide.jpg", "width": "320"])),
            .element(Self.el("img", [0, 200, 300, 20], s: ["display": "block", "object-fit": "cover"], a: ["src": "https://example.com/band.jpg"])),
        ])
        let (_, copy) = try make(Self.layout(root))
        let images = copy.nodes("Image").map(copy.declarations)
        #expect(images[0]["width"] == nil && images[0]["height"] == nil)
        #expect(images[1]["width"] == "320px" && images[1]["height"] == "160px")
        #expect(images[2]["width"] == "300px" && images[2]["height"] == "20px")
    }

    @Test("lists keep their items; text inside an item sits in a text block")
    func lists() throws {
        let root = Self.el("ul", s: ["display": "block", "padding-left": "40px", "margin-top": "16px", "margin-bottom": "16px"], k: [
            .element(Self.el("li", s: ["display": "list-item"], k: [Self.text("One")])),
            .element(Self.el("li", s: ["display": "list-item"], k: [Self.text("Two")])),
        ])
        let (_, copy) = try make(Self.layout(root))
        #expect(copy.root["type"]?.string == "List")
        #expect(copy.root["data"]?["list"]?["type"]?.string == "list")
        #expect(copy.types(copy.root) == ["ListItem", "ListItem"])
        let item = copy.children(copy.root)[0]
        #expect(copy.types(item) == ["Block"])
        #expect(copy.declarations(copy.root)["padding-left"] == "40px")
        #expect(copy.declarations(item)["display"] == nil)
    }

    @Test("the card matches its golden copy (CV_UPDATE_GOLDENS=1 refreshes it)")
    func golden() throws {
        let (result, _) = try fixture("card")
        let url = DesignFixtures.folder.appendingPathComponent("card.webflow.json")
        if ProcessInfo.processInfo.environment["CV_UPDATE_GOLDENS"] == "1" {
            try result.json.write(to: url, atomically: true, encoding: .utf8)
        }
        let golden = try String(contentsOf: url, encoding: .utf8)
        #expect(result.json == golden)
    }
}
