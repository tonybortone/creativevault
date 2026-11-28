import CreativeVaultCore
@testable import CreativeVaultRender
import Foundation
import Testing

/// Real WebKit renders without a window, with the Live tab's lock. One at a time. A runner where
/// WebKit cannot start may set `CV_SKIP_WEBKIT_TESTS`; the suite stays required locally.
@Suite("Offscreen design render", .serialized, .enabled(if: ProcessInfo.processInfo.environment["CV_SKIP_WEBKIT_TESTS"] == nil))
@MainActor
struct DesignRendererTests {
    @Test("R1: neither the page's script nor a script inside an inline SVG runs, and the walk returns", .timeLimit(.minutes(1)))
    func scriptsStayOff() async throws {
        let input = try RenderSupport.input("scripts")
        let layout = try await RenderSupport.renderer.layout(input)
        #expect(layout.root.tag == "section")
        let marks = try await RenderSupport.evaluate(input, "return [document.documentElement.getAttribute('data-page-script') || 'none', document.documentElement.getAttribute('data-svg-script') || 'none'].join(',')")
        #expect(marks as? String == "none,none")
        let svg = try #require(RenderSupport.elements(layout.root).first { $0.tag == "svg" })
        let markup = try #require(svg.svg)
        #expect(markup.contains("<rect"))
        #expect(SVGSanitizer.clean(markup, mode: .nested)?.contains("script") == false)
    }

    @Test("R2: the part is found in a bare fragment, inside saved wrappers, and in computed mode, at the forced width", .timeLimit(.minutes(1)))
    func findsTheRoot() async throws {
        let wrapped = try await RenderSupport.renderer.layout(try RenderSupport.input("wrappers", forceWidth: 640))
        #expect(wrapped.root.tag == "section")
        #expect(wrapped.root.cls == ["feature"])
        #expect(wrapped.width == 640)
        #expect(wrapped.backdrop == "rgb(250, 250, 250)")

        let computed = try await RenderSupport.renderer.layout(try RenderSupport.input("computed", forceWidth: 500))
        #expect(computed.root.cls == ["cv-1"])
        #expect(computed.width == 500)

        let bare = try await RenderSupport.renderer.layout(try RenderSupport.input("paragraph"))
        #expect(bare.root.cls == ["column"])

        let named = try await RenderSupport.renderer.layout(try RenderSupport.input("named", forceWidth: 600))
        #expect(named.root.cls == ["signup"])
        #expect(named.width == 600)
        let tags = RenderSupport.elements(named.root).map(\.tag)
        #expect(tags.contains("form") && tags.contains("img") && tags.contains("p"))
        #expect(RenderSupport.runs(named.root).flatMap(\.l).map(\.s).contains { $0.hasPrefix("Names on forms") })
    }

    @Test("R3: a 300 px paragraph wraps into lines whose baselines step by the line height and sit in their boxes", .timeLimit(.minutes(1)))
    func wrapsText() async throws {
        let layout = try await RenderSupport.renderer.layout(try RenderSupport.input("paragraph"))
        let lines = try #require(RenderSupport.runs(layout.root).first).l
        #expect(lines.count == 3)
        #expect(lines.map(\.s).joined(separator: " ") == "The quick brown fox jumps over the lazy dog again and again until the line wraps")
        for (a, b) in zip(lines, lines.dropFirst()) {
            #expect(abs((b.b - a.b) - 30) < 0.6)
        }
        for line in lines {
            #expect(line.b > line.rect.minY && line.b < line.rect.maxY)
            #expect(line.rect.minX == 10)
            #expect(line.rect.height == 23) // Helvetica 20px: ascent 18 plus descent 5
            #expect(abs(line.b - line.rect.minY - 18) < 0.01)
        }
    }

    @Test("R4: a blocked image never loads and a remote font stays unloaded, and the render finishes", .timeLimit(.minutes(1)))
    func nothingFromTheNetwork() async throws {
        let input = try RenderSupport.input("remote")
        let layout = try await RenderSupport.renderer.layout(input)
        #expect(RenderSupport.elements(layout.root).contains { $0.tag == "img" })
        let state = try await RenderSupport.evaluate(input, """
            const img = document.querySelector('img');
            let font = 'none';
            document.fonts.forEach((f) => { if (f.family.includes('Northwind')) font = f.status; });
            return img.naturalWidth + ',' + font;
            """)
        let parts = (state as? String)?.split(separator: ",").map(String.init) ?? []
        #expect(parts.first == "0")
        #expect(parts.last != "loaded")
    }

    @Test("R4: nothing reaches a server on this Mac: no image, background or font", .timeLimit(.minutes(1)))
    func nothingReachesTheServer() async throws {
        let server = try await LoopbackServer()
        defer { server.stop() }
        #expect(try await server.checkCounts(), "the server must count a connection for this test to mean anything")
        let before = server.connections
        let origin = "http://127.0.0.1:\(server.port)"
        let html = "<section class=\"remote\"><img class=\"photo\" src=\"\(origin)/photo.png\" alt=\"A photo\"><h2 class=\"title\">Remote font</h2><div class=\"tile\">Tile</div></section>"
        let css = """
            @font-face { font-family: "Northwind Sans"; src: url("\(origin)/northwind.woff2") format("woff2"); }
            body { margin: 0; background-color: rgb(255, 255, 255); background-image: url("\(origin)/paper.png"); }
            .remote { padding: 16px; font-family: Helvetica; } .title { font-family: "Northwind Sans", Helvetica; }
            .tile { height: 40px; background-image: url("\(origin)/tile.png"); }
            """
        let input = DesignRenderInput(html: html, css: css, viewport: CGSize(width: 800, height: 600), forceWidth: nil, page: false, cutHeight: 1000)
        let layout = try await RenderSupport.renderer.layout(input)
        #expect(RenderSupport.elements(layout.root).contains { $0.tag == "img" })
        let state = try await RenderSupport.evaluate(input, """
            const img = document.querySelector('img');
            let font = 'none';
            document.fonts.forEach((f) => { if (f.family.includes('Northwind')) font = f.status; });
            return img.naturalWidth + ',' + font;
            """)
        let parts = (state as? String)?.split(separator: ",").map(String.init) ?? []
        #expect(parts.first == "0")
        #expect(parts.last != "loaded")
        try await Task.sleep(for: .milliseconds(300))
        #expect(server.connections == before)
    }

    @Test("R5: a page of 6000 elements stops at the limit and says so", .timeLimit(.minutes(1)))
    func truncates() async throws {
        let items = (0..<6000).map { "<li>Row \($0)</li>" }.joined()
        let input = DesignRenderInput(html: "<ul class=\"rows\">\(items)</ul>", css: "body{margin:0;font-family:Helvetica}", viewport: CGSize(width: 800, height: 900), forceWidth: nil, page: false, cutHeight: DesignWalker.maxCutHeight)
        let layout = try await RenderSupport.renderer.layout(input)
        #expect(layout.truncated)
        #expect(RenderSupport.elements(layout.root).count <= DesignWalker.maxElements)
    }

    @Test("R6: the initial values are WebKit's own on a blank div, and every property name is supported", .timeLimit(.minutes(1)))
    func initialValues() async throws {
        let input = DesignRenderInput(html: "<div id=\"blank\"></div>", css: nil, viewport: CGSize(width: 800, height: 600), forceWidth: nil, page: false, cutHeight: 1000)
        let names = CSSTable.properties.map { "'\($0)'" }.joined(separator: ",")
        let result = try await RenderSupport.evaluate(input, """
            const cs = getComputedStyle(document.getElementById('blank'));
            const out = {};
            for (const p of [\(names)]) out[p] = [cs.getPropertyValue(p), CSS.supports(p, 'initial')];
            return JSON.stringify(out);
            """)
        let data = Data(try #require(result as? String).utf8)
        let values = try #require(try JSONSerialization.jsonObject(with: data) as? [String: [Any]])
        for property in CSSTable.properties {
            let entry = try #require(values[property])
            #expect(entry[1] as? Bool == true, "\(property) is not supported")
            if let initial = CSSTable.initial[property] {
                #expect(entry[0] as? String == initial, "\(property): WebKit gives \(entry[0])")
            }
        }
        #expect(Set(CSSTable.always).isSubset(of: Set(CSSTable.properties)))
    }

    @Test("R7: an inline link with a background gives one fragment per line", .timeLimit(.minutes(1)))
    func paintedInlineFragments() async throws {
        let layout = try await RenderSupport.renderer.layout(try RenderSupport.input("inline-wrap"))
        let pill = try #require(RenderSupport.elements(layout.root).first { $0.cls.contains("pill") })
        let fragments = try #require(pill.fr)
        #expect(fragments.count >= 2)
        let lines = RenderSupport.runs(pill).flatMap(\.l)
        #expect(lines.count == fragments.count)
        #expect(pill.s["background-color"] == "rgb(79, 70, 229)")

        let button = try await RenderSupport.renderer.layout(try RenderSupport.input("inline-button"))
        let primary = try #require(RenderSupport.elements(button.root).first { $0.cls.contains("button--primary") })
        #expect(primary.fr?.count == 1)
        let plain = try #require(RenderSupport.elements(button.root).first { $0.cls == ["button"] })
        #expect(plain.fr == nil)
    }

    @Test("R8: a visually hidden span and a display none paragraph give no text", .timeLimit(.minutes(1)))
    func hiddenText() async throws {
        let layout = try await RenderSupport.renderer.layout(try RenderSupport.input("hidden"))
        let text = RenderSupport.runs(layout.root).flatMap(\.l).map(\.s).joined(separator: " ")
        #expect(text == "Visible words")
    }

    @Test("R8: the content of a closed details element gives no text; its summary and an open one do", .timeLimit(.minutes(1)))
    func closedDetails() async throws {
        let layout = try await RenderSupport.renderer.layout(try RenderSupport.input("details"))
        let text = RenderSupport.runs(layout.root).flatMap(\.l).map(\.s)
        #expect(text == ["Question one", "Question two", "Open answer", "After the questions"])
    }

    @Test("a page with html and body at full height is as tall as its document, and its body paints all of it", .timeLimit(.minutes(1)))
    func fullHeightPage() async throws {
        let layout = try await RenderSupport.renderer.layout(try RenderSupport.input("fullheight", page: true))
        #expect(layout.root.tag == "body")
        #expect(layout.height > 2700)
        #expect(layout.root.r == [0, 0, layout.size[0], layout.size[1]])
        #expect(!layout.truncated)
        let footer = try #require(RenderSupport.runs(layout.root).flatMap(\.l).first { $0.s == "Made at Northwind" })
        #expect(footer.rect.maxY <= layout.height)
        let svg = try LayeredSVG.make(layout, title: "Northwind", crops: nil, background: nil).svg
        #expect(svg.contains("height=\"\(SVGNumber.format(layout.height))\""))
    }

    @Test("a page longer than its screenshot stops at the cut: the canvas, the body and every shape", .timeLimit(.minutes(1)))
    func pageCut() async throws {
        var input = try RenderSupport.input("fullheight", page: true)
        input.cutHeight = 1000
        let layout = try await RenderSupport.renderer.layout(input)
        #expect(layout.size[1] == 1000)
        #expect(layout.root.r[3] == 1000)
        #expect(layout.truncated)
        let parsed = try XMLDocument(xmlString: try LayeredSVG.make(layout, title: "Northwind", crops: nil, background: nil).svg, options: [.nodeLoadExternalEntitiesNever])
        let root = try #require(parsed.rootElement())
        #expect(root.attribute(forName: "height")?.stringValue == "1000")
        for node in try parsed.nodes(forXPath: "//*[local-name()='rect']") {
            guard let rect = node as? XMLElement else { continue }
            let y = Double(rect.attribute(forName: "y")?.stringValue ?? "0") ?? 0
            let height = Double(rect.attribute(forName: "height")?.stringValue ?? "0") ?? 0
            #expect(y + height <= 1000.01, "\(rect.xmlString)")
        }
    }

    @Test("a sprite's symbol keeps the paint its own CSS gives it, and drops its classes", .timeLimit(.minutes(1)))
    func spritePaint() async throws {
        let html = """
            <div class="wrap"><svg class="sprite" width="24" height="24"><use href="#star"/></svg></div>\
            <svg style="display:none"><symbol id="star" viewBox="0 0 24 24"><path class="star" d="M12 2l3 7h7z"/><path class="tail" d="M0 0h2v2z"/></symbol></svg>
            """
        let css = ".wrap { color: rgb(20, 120, 60); } .sprite { fill: currentColor; } .star { fill: rgb(250, 180, 0); }"
        let input = DesignRenderInput(html: html, css: css, viewport: CGSize(width: 400, height: 300), forceWidth: nil, page: false, cutHeight: 1000)
        let layout = try await RenderSupport.renderer.layout(input)
        let markup = try #require(RenderSupport.elements(layout.root).first { $0.tag == "svg" }?.svg)
        #expect(!markup.contains("class="))
        let document = try SafeXML.parse(markup)
        let paths = try document.nodes(forXPath: "//*[local-name()='symbol']/*[local-name()='path']").compactMap { $0 as? XMLElement }
        #expect(paths.count == 2)
        #expect(paths.first?.attribute(forName: "fill")?.stringValue == "rgb(250, 180, 0)")
        // The second path has no paint of its own, so it takes the icon's colour through the use.
        #expect(paths.last?.attribute(forName: "fill") == nil)
        #expect(document.rootElement()?.attribute(forName: "fill")?.stringValue == "rgb(20, 120, 60)")
    }

    @Test("a job cancelled during its load never hands its document to the next job", .timeLimit(.minutes(1)))
    func cancelledJob() async throws {
        let renderer = DesignRenderer(rules: RenderSupport.rules)
        var rows = "<main id=\"saveA\">"
        for i in 0..<2500 { rows += "<div class=\"row\"><p>Alpha row \(i) with some words in it</p></div>" }
        rows += "</main>"
        let a = DesignRenderInput(html: rows, css: "body{margin:0}", viewport: CGSize(width: 1280, height: 900), forceWidth: 1280, page: false, cutHeight: 16384)
        let b = DesignRenderInput(html: "<section id=\"saveB\"><h1>Bravo</h1></section>", css: "body{margin:0}", viewport: CGSize(width: 1280, height: 900), forceWidth: 800, page: false, cutHeight: 16384)
        _ = try await renderer.layout(b)
        for delay in [0, 2, 12, 30, 80] {
            for _ in 0..<2 {
                let warm = Task { @MainActor in try await renderer.layout(a) }
                if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
                warm.cancel()
                let layout = try await renderer.layout(b)
                let text = RenderSupport.runs(layout.root).flatMap(\.l).map(\.s)
                #expect(text == ["Bravo"], "after \(delay) ms the next job got \(text.prefix(2))")
                _ = await warm.result
            }
        }
    }

    @Test("a walk, a load or a whole job that runs too long fails with its own error, drops the view, and the next job runs", .timeLimit(.minutes(1)))
    func timeouts() async throws {
        let input = try RenderSupport.input("paragraph")
        let hang = "await new Promise(() => {}); return 'never';"

        let walk = DesignRenderer(rules: RenderSupport.rules, walkTimeout: .milliseconds(500))
        await #expect(throws: DesignExportError.walkTimedOut) { _ = try await walk.run(input, script: hang, arguments: [:]) }
        #expect(walk.webView == nil)
        #expect(try await walk.layout(input).root.cls == ["column"])

        let load = DesignRenderer(rules: RenderSupport.rules, loadTimeout: .milliseconds(1))
        await #expect(throws: DesignExportError.loadTimedOut) { _ = try await load.layout(input) }
        #expect(load.webView == nil)

        let job = DesignRenderer(rules: RenderSupport.rules, jobTimeout: .milliseconds(300))
        await #expect(throws: DesignExportError.jobTimedOut) { _ = try await job.run(input, script: hang, arguments: [:]) }
        #expect(job.webView == nil)

        // A script error is a failed walk, not a raw WebKit error.
        await #expect(throws: DesignExportError.walkFailed) { _ = try await walk.run(input, script: "throw new Error('no')", arguments: [:]) }
    }

    @Test("the web view goes after the idle time and comes back for the next job", .timeLimit(.minutes(1)))
    func idleDrop() async throws {
        let renderer = DesignRenderer(rules: RenderSupport.rules, idleTimeout: .milliseconds(300))
        let input = try RenderSupport.input("paragraph")
        _ = try await renderer.layout(input)
        #expect(renderer.webView != nil)
        try await Task.sleep(for: .milliseconds(1200))
        #expect(renderer.webView == nil)
        #expect(try await renderer.layout(input).root.cls == ["column"])
    }

    @Test("an inline SVG keeps its paint as attributes, with ids made its own", .timeLimit(.minutes(1)))
    func inlineSVGMarkup() async throws {
        let html = """
            <div class="icons"><svg class="icon" width="24" height="24" viewBox="0 0 24 24"><defs><linearGradient id="g"><stop offset="0" stop-color="red"/></linearGradient></defs><path class="shape" d="M0 0h24v24H0z" fill="url(#g)"/><use href="#dot"/></svg>\
            <svg style="display:none"><symbol id="dot"><circle cx="4" cy="4" r="4"/></symbol></svg></div>
            """
        let css = ".icon { color: rgb(255, 0, 0); } .icon .shape { stroke: currentColor; stroke-width: 2px; }"
        let input = DesignRenderInput(html: html, css: css, viewport: CGSize(width: 400, height: 300), forceWidth: nil, page: false, cutHeight: 1000)
        let layout = try await RenderSupport.renderer.layout(input)
        let svg = try #require(RenderSupport.elements(layout.root).first { $0.tag == "svg" }?.svg)
        #expect(svg.contains("stroke=\"rgb(255, 0, 0)\""))
        #expect(svg.contains("id=\"cv1-g\""))
        #expect(svg.contains("url(#cv1-g)"))
        #expect(svg.contains("id=\"cv1-dot\"") && svg.contains("href=\"#cv1-dot\""))
        #expect(!svg.contains("class="))
    }

    @Test("the sample linear hero, pricing table and floating nav walk to their parts", .timeLimit(.minutes(1)))
    func sampleLibrary() async throws {
        let hero = try RenderSupport.sample("inspiration/2026-11-13-linear-hero-01M7A4EEC0M9S346Q3D25VT4F5")
        let heroLayout = try await RenderSupport.renderer.layout(try RenderSupport.sampleInput(hero))
        #expect(heroLayout.root.cls == ["hero"])
        #expect(heroLayout.width == 1280)
        #expect(RenderSupport.elements(heroLayout.root).count == 10)
        let heroText = RenderSupport.runs(heroLayout.root).flatMap(\.l).map(\.s)
        #expect(heroText.contains("Start building") && heroText.contains("Read the method"))
        let primary = try #require(RenderSupport.elements(heroLayout.root).first { $0.cls.contains("button--primary") })
        #expect(primary.fr?.count == 1)
        #expect(heroLayout.root.s["background-image"]?.hasPrefix("linear-gradient(") == true)

        let pricing = try RenderSupport.sample("clients/2026-11-12-pricing-table-01M788Y4W0SS6YS3C4DWA7N360")
        let pricingLayout = try await RenderSupport.renderer.layout(try RenderSupport.sampleInput(pricing))
        #expect(pricingLayout.root.cls == ["pricing"])
        #expect(RenderSupport.elements(pricingLayout.root).filter { $0.tag == "article" }.count == 3)
        #expect(RenderSupport.runs(pricingLayout.root).flatMap(\.l).count == 9)

        let nav = try RenderSupport.sample("inspiration/heroes/2026-11-13-floating-nav-01M79RDXP0V37E3S3E28JT97KB")
        let navLayout = try await RenderSupport.renderer.layout(try RenderSupport.sampleInput(nav))
        #expect(navLayout.root.tag == "header")
        #expect(navLayout.width == 960)
        #expect(RenderSupport.runs(navLayout.root).flatMap(\.l).count == 5)
    }

    @Test("a renderer can run again after a job, and jobs never overlap", .timeLimit(.minutes(1)))
    func oneAtATime() async throws {
        let a = try RenderSupport.input("paragraph")
        let b = try RenderSupport.input("hidden")
        async let first = RenderSupport.renderer.layout(a)
        async let second = RenderSupport.renderer.layout(b)
        let (one, two) = try await (first, second)
        #expect(one.root.cls == ["column"])
        #expect(two.root.cls == ["box"])
    }

    /// The Core tests read these layouts, so they must be what the walker gives today. With
    /// CV_UPDATE_FIXTURES=1 the test writes them; else it checks them, and names the first
    /// place that differs.
    @Test("the layout fixtures of the Core tests are the walker's own output", .timeLimit(.minutes(1)))
    func layoutFixtures() async throws {
        let cases: [(String, Double, Double?, Bool)] = [
            ("card", 1280, 322, false), ("mixed-inline", 1280, nil, false), ("inline-button", 1280, 480, false),
            ("gradient-text", 1280, 720, false), ("rounded-clip", 1280, nil, false), ("area-mismatch", 1280, 448, false),
            ("page", 1024, nil, true), ("fullheight", 1280, nil, true),
        ]
        let update = ProcessInfo.processInfo.environment["CV_UPDATE_FIXTURES"] == "1"
        for (name, width, force, page) in cases {
            let input = try RenderSupport.input(name, width: width, forceWidth: force, page: page)
            let json = try await RenderSupport.renderer.layoutJSON(input)
            let layout = try DesignLayout.decode(Data(json.utf8))
            #expect(layout.width > 0 && layout.height > 0, "\(name)")
            let object = try JSONSerialization.jsonObject(with: Data(json.utf8))
            let url = RenderSupport.coreFixtures.appendingPathComponent("\(name).layout.json")
            if update {
                let pretty = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                try FileManager.default.createDirectory(at: RenderSupport.coreFixtures, withIntermediateDirectories: true)
                try pretty.write(to: url)
            } else {
                let committed = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
                let difference = firstDifference(object, committed)
                #expect(difference == nil, "\(name).layout.json is not the walker's output (CV_UPDATE_FIXTURES=1 refreshes it): \(difference ?? "")")
                #expect(layout == (try DesignLayout.decode(Data(contentsOf: url))), "\(name)")
            }
        }
    }
}
