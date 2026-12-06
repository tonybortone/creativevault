import Foundation
import Testing
@testable import CreativeVaultCore

/// The five tools, ported from the Node server's tests (packages/mcp/test/tools.test.ts) with
/// the same fixture. Where the Swift server deliberately differs (DESIGN items), the comment
/// says so.
@Suite("MCP tools")
struct MCPToolsTests {
    let fixture: MCPFixture
    let server: MCPServer

    init() throws {
        fixture = try MCPFixture()
        server = fixture.server()
    }

    func library() -> MCPLibrary {
        MCPLibrary(root: fixture.root, probe: AlwaysLocalProbe(), location: LibraryLocation(kind: .thisMac))
    }

    // MARK: Library

    @Test("lists spaces with their names and counts; a broken save is left out")
    func listSpaces() {
        let out = server.tool("list_spaces").texts
        #expect(out.contains("Inspiration (folder inspiration): 3 saves"))
        #expect(out.contains("Other things (folder other): 0 saves"))
        #expect(out == "- Inspiration (folder inspiration): 3 saves\n- Other things (folder other): 0 saves")
    }

    @Test("finds a space by name, folder or spacing")
    func findSpace() {
        let library = library()
        #expect(library.findSpace("inspiration")?.folder == "inspiration")
        #expect(library.findSpace("Other Things")?.folder == "other")
        #expect(library.findSpace("other_things")?.folder == "other")
        #expect(library.findSpace("nope") == nil)
    }

    @Test("groups websites by main site")
    func listSites() {
        #expect(server.tool("list_sites").texts == "- substack.com: 2 saves\n- linear.app: 1 save")
    }

    // MARK: get_space

    @Test("starts with what the space shares, then each save with its picture")
    func getSpace() {
        let out = server.tool("get_space", ["space": "Inspiration"])
        let all = out.texts
        #expect(!out.isError)
        #expect(out.object["isError"] == nil, "a successful result has no isError key")
        #expect(all.contains("# Space: Inspiration"))
        #expect(all.contains("#0A0A0A (2)"))
        #expect(all.contains("Inter (1)"))
        #expect(all.contains("Easings: cubic-bezier(0.2, 0, 0, 1) (1)"))
        #expect(all.contains("Durations: 320 to 320 ms"))
        #expect(all.contains("That is every save in the space."))
        // Newest first.
        let fox = all.range(of: "Neon fox")?.lowerBound
        let hero = all.range(of: "Linear hero")?.lowerBound
        #expect(fox != nil && hero != nil && fox! < hero!)
        #expect(all.contains(#"<section class="hero">Plan</section>"#))
        #expect(all.contains("Motion: 320 ms, easing cubic-bezier(0.2, 0, 0, 1), animates transform, on hover"))
        #expect(all.contains("Colour roles: #0A0A0A background"))
        #expect(all.contains("Size: 1200 × 640 px"))
        #expect(all.contains("a neon fox, studio light"))
        // The hero has a screenshot (its preview is missing), the prompt a result, the motion save none.
        #expect(out.images.count == 2)
        #expect(all.contains("Screenshot: attached"))
        #expect(all.contains("Id: 01A\nFolder: \(fixture.realRoot)/spaces/inspiration/2026-11-13-linear-hero-01A\nFiles: code/index.html, code/styles.css"))
    }

    @Test("cuts long code and names the full file")
    func cut() {
        let all = server.tool("get_space", ["space": "inspiration"]).texts
        #expect(all.contains("Cut to 12000 characters. Full file: \(fixture.realRoot)/spaces/inspiration/2026-11-13-linear-hero-01A/code/styles.css"))
    }

    @Test("pages through a space")
    func paging() {
        let first = server.tool("get_space", ["space": "inspiration", "limit": 2]).texts
        #expect(first.contains("Saves 1 to 2 of 3"))
        #expect(first.contains("offset 2"))
        let second = server.tool("get_space", ["space": "inspiration", "offset": 2, "limit": 2]).texts
        #expect(!second.contains("# Space:"))
        #expect(second.contains("Saves 3 to 3 of 3"))
        #expect(second.contains("Linear hero"))
        let past = server.tool("get_space", ["space": "inspiration", "offset": 9]).texts
        #expect(past == "The space has 3 saves; offset 9 is past the end.")
        let empty = server.tool("get_space", ["space": "other"]).texts
        #expect(empty.hasSuffix("\n\nThe space is empty."))
        #expect(empty.hasPrefix("# Space: Other things\n0 saves: "))
    }

    @Test("leaves out code and pictures when asked")
    func noCodeNoPictures() {
        let out = server.tool("get_space", ["space": "inspiration", "code": false, "pictures": false])
        #expect(out.images.isEmpty)
        #expect(!out.texts.contains("<section"))
        // Nothing attached, so the text never says so.
        #expect(!out.texts.contains("attached"))
        // A prompt's own text is always there.
        #expect(out.texts.contains("a neon fox, studio light"))
    }

    @Test("says when a space is not there")
    func missingSpace() {
        #expect(server.tool("get_space", ["space": "nope"]).texts == #"No space called "nope". Call list_spaces to see them."#)
        #expect(server.tool("search_saves", ["query": "", "space": "nope"]).texts.contains(#"No space called "nope""#))
    }

    // MARK: get_save and search_saves

    @Test("gives one save in full")
    func getSave() throws {
        let out = server.tool("get_save", ["id": "01A"])
        #expect(out.texts.contains("Source: https://linear.app/"))
        #expect(!out.texts.contains("Cut to"))
        #expect(out.texts.contains(String(repeating: "/* long */\n", count: 2999)))
        #expect(out.images.first?["mimeType"] as? String == "image/png")
        let data = try #require(out.images.first?["data"] as? String)
        #expect(Data(base64Encoded: data) == Pictures.tile, "a small PNG goes as it is, base64 without a data: prefix")
        #expect(server.tool("get_save", ["id": "zzz"]).texts == "No save with id zzz. Call search_saves to find one.")
    }

    @Test("never reads a file outside the save folder")
    func containment() {
        #expect(server.tool("get_save", ["id": "01B"]).images.isEmpty)
    }

    @Test("searches words and filters")
    func search() {
        #expect(server.tool("search_saves", ["query": "hero"]).texts.contains("id 01A"))
        #expect(server.tool("search_saves", ["query": "", "site": "substack.com"]).texts.contains("2 saves match"))
        #expect(server.tool("search_saves", ["query": "", "kind": "motion"]).texts.contains("Button hover"))
        #expect(server.tool("search_saves", ["query": "inter"]).texts.contains("Linear hero"))
        #expect(server.tool("search_saves", ["query": "nothing here"]).texts == "No saves match.")
        #expect(server.tool("search_saves", ["query": "hero"]).texts == """
        1 save match. Call get_save with an id for its code and picture.
        - Linear hero (section) · id 01A · space inspiration · https://linear.app/
        """)
    }

    @Test("search folds case and accents, finds space names, and says how many more there are")
    func searchFolding() throws {
        try fixture.save("inspiration", "2026-11-16-cafe-01D", [
            "id": "01D", "kind": "link", "title": "Café Crème", "createdAt": "2026-11-16T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"],
        ])
        #expect(server.tool("search_saves", ["query": "CAFE creme"]).texts.contains("id 01D"))
        #expect(server.tool("search_saves", ["query": "inspiration fox"]).texts.contains("id 01C"), "the space name is searched")
        let limited = server.tool("search_saves", ["query": "", "limit": 2]).texts
        #expect(limited.hasPrefix("4 saves match."))
        #expect(limited.hasSuffix("\n2 more; narrow the search or raise limit."))
        #expect(server.tool("search_saves", ["query": "", "space": "Other Things"]).texts == "No saves match.")
    }

    @Test("main sites follow the app")
    func mainSite() {
        #expect(MainSite.of("designnotes.substack.com") == "substack.com")
        #expect(MainSite.of("m.youtube.com") == "youtube.com")
        #expect(MainSite.of("news.bbc.co.uk") == "bbc.co.uk")
        #expect(MainSite.of("twitter.com") == "x.com")
        #expect(MainSite.of("localhost") == "localhost")
        #expect(MainSite.of("127.0.0.1") == "127.0.0.1")
        #expect(MainSite.of("This Mac") == "This Mac")
    }

    // MARK: The app's view of the library (DESIGN item 1)

    @Test("saves in a folder of a space are included and say which folder")
    func subfolders() throws {
        try fixture.save("inspiration", "heroes/2026-11-10-stripe-hero-01E", [
            "id": "01E", "kind": "section", "title": "Stripe hero", "createdAt": "2026-11-10T10:00:00Z",
            "source": ["url": "https://stripe.com/", "domain": "stripe.com"],
        ])
        #expect(server.tool("list_spaces").texts.contains("Inspiration (folder inspiration): 4 saves"))
        let space = server.tool("get_space", ["space": "inspiration"]).texts
        #expect(space.contains("Saves 1 to 4 of 4, newest first."))
        #expect(space.contains("Folder: \(fixture.realRoot)/spaces/inspiration/heroes/2026-11-10-stripe-hero-01E\nFolder in the space: heroes"))
        #expect(server.tool("search_saves", ["query": "heroes"]).texts.contains("id 01E"), "the folder name is searched")
        #expect(server.tool("get_save", ["id": "01E"]).texts.contains("Folder in the space: heroes"))
    }

    @Test("a save in two folders is listed once")
    func duplicates() throws {
        try fixture.save("other", "2026-11-13-linear-hero-01A", [
            "id": "01A", "kind": "section", "title": "Linear hero", "createdAt": "2026-11-13T10:00:00Z",
            "source": ["url": "https://linear.app/", "domain": "linear.app"],
        ])
        let spaces = server.tool("list_spaces").texts
        let total = server.tool("search_saves", ["query": ""]).texts
        #expect(total.hasPrefix("3 saves match."))
        #expect(spaces.contains(": 3 saves") != spaces.contains("Other things (folder other): 1 save"))
    }

    @Test("saves still downloading are named, with where they come from")
    func pending() throws {
        let probe = CloudProbe(cloud: ["2026-11-14-button-01B/save.json"])
        let icloud = fixture.server(probe: probe, location: LibraryLocation(kind: .iCloudDrive))
        #expect(icloud.tool("list_spaces").texts.contains("- Inspiration (folder inspiration): 2 saves (1 still downloading from iCloud)"))
        let space = icloud.tool("get_space", ["space": "inspiration"]).texts
        #expect(space.contains("Saves 1 to 2 of 2, newest first.\n\nThat is every save in the space.\n\n1 more save is still downloading. Call get_space again in a minute to include it."))
        #expect(probe.requested.contains { $0.path.hasSuffix("2026-11-14-button-01B/save.json") }, "the save is asked for")

        try fixture.save("inspiration", "2026-11-17-late-01F", [
            "id": "01F", "kind": "link", "title": "Late", "createdAt": "2026-11-17T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"],
        ])
        let two = CloudProbe(cloud: ["01B/save.json", "01F/save.json"])
        let dropbox = fixture.server(probe: two, location: LibraryLocation(kind: .dropbox))
        #expect(dropbox.tool("list_spaces").texts.contains("(2 still downloading from Dropbox)"))
        #expect(dropbox.tool("get_space", ["space": "inspiration"]).texts.contains("2 more saves are still downloading. Call get_space again in a minute to include them."))
        let local = fixture.server(probe: two, location: LibraryLocation(kind: .thisMac))
        #expect(local.tool("list_spaces").texts.contains("2 saves (2 still downloading)"))
    }

    @Test("spaces come in the app's order with the app's names")
    func spaceOrder() throws {
        try fixture.put("spaces/aaa-first/space.json", #"{"name":"Zebra","created":"2027-01-01T00:00:00Z"}"#)
        try fixture.put("spaces/pinned/space.json", #"{"name":"Pinned","pinned":true,"created":"2027-02-01T00:00:00Z"}"#)
        try FileManager.default.createDirectory(at: fixture.root.appendingPathComponent("spaces/no-info"), withIntermediateDirectories: true)
        let lines = server.tool("list_spaces").texts.components(separatedBy: "\n")
        #expect(lines.first == "- Pinned (folder pinned): 0 saves")
        #expect(lines.last == "- Zebra (folder aaa-first): 0 saves")
        #expect(lines.contains("- No info (folder no-info): 0 saves"))
    }

    // MARK: Text of one save (DESIGN items 4 to 6)

    @Test("the per save text is the app's Copy for AI text")
    func copyForAIText() throws {
        let library = library()
        let hero = try #require(library.snapshot.item(id: "01A"))
        let heroText = CopyForAI.markdown(CopyForAI.input(for: hero, store: library.store, settings: CopyForAISettings()), settings: CopyForAISettings())
        #expect(server.tool("get_save", ["id": "01A"]).texts.hasPrefix(heroText + "\n"))

        // A prompt's results go one by one here, not on the app's sheet: the same text without
        // the attachment, and a line that counts them.
        let item = try #require(library.snapshot.item(id: "01C"))
        var input = CopyForAI.input(for: item, store: library.store, settings: CopyForAISettings())
        #expect(CopyForAI.markdown(input, settings: CopyForAISettings()).contains("Results: 1 image, attached"), "the app's own text is unchanged")
        input.attachment = .none
        let app = CopyForAI.markdown(input, settings: CopyForAISettings())
        let text = server.tool("get_save", ["id": "01C"]).texts
        #expect(text.hasPrefix(app + "\nPictures attached: 1 of 1\nId: 01C"))
    }

    @Test("a prompt's results and a board's pictures say how many are attached, never a sheet")
    func picturesAttached() throws {
        let prompt = "spaces/inspiration/2026-11-26-six-01V"
        try fixture.save("inspiration", "2026-11-26-six-01V", [
            "id": "01V", "kind": "prompt", "title": "Six results", "createdAt": "2026-11-26T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"],
            "files": ["text": "prompt.txt", "results": (1...6).map { "results/\($0).png" }],
        ])
        try fixture.put("\(prompt)/prompt.txt", "six foxes")
        for index in 1...6 { try fixture.put("\(prompt)/results/\(index).png", Pictures.make(width: 20 + index, height: 20)) }
        let board = "spaces/inspiration/2026-11-27-board-01W"
        try fixture.save("inspiration", "2026-11-27-board-01W", [
            "id": "01W", "kind": "board", "title": "Moodboard", "createdAt": "2026-11-27T10:00:00Z",
            "source": ["url": "file:board", "domain": "This Mac"],
            "board": ["items": (1...3).map { ["file": "board/\($0).png", "caption": "Picture \($0)"] }],
            // The cover the app draws from the first four pictures: never sent, never counted.
            "files": ["preview": "preview.jpg"],
        ])
        for index in 1...3 { try fixture.put("\(board)/board/\(index).png", Pictures.make(width: 30 + index, height: 30)) }
        try fixture.put("\(board)/preview.jpg", Pictures.make(width: 64, height: 64, type: "public.jpeg"))

        let six = server.tool("get_save", ["id": "01V"])
        #expect(six.images.count == 4)
        #expect(six.texts.contains("Results: 6 images\n"))
        #expect(six.texts.contains("Pictures attached: 4 of 6\n"))
        #expect(!six.texts.contains("sheet"))
        let three = server.tool("get_save", ["id": "01W"])
        #expect(three.images.count == 3)
        #expect(three.images.allSatisfy { $0["mimeType"] as? String == "image/png" })
        #expect(three.texts.contains("Images: 3\n"))
        #expect(three.texts.contains("Pictures attached: 3 of 3\n"))
        #expect(!three.texts.contains("sheet"))

        let space = server.tool("get_space", ["space": "inspiration", "limit": 2])
        #expect(space.images.count == 2)
        #expect(space.texts.contains("Pictures attached: 1 of 6\n"))
        #expect(space.texts.contains("Pictures attached: 1 of 3\n"))
        let none = server.tool("get_space", ["space": "inspiration", "limit": 2, "pictures": false]).texts
        #expect(!none.contains("attached"))
        #expect(none.contains("Results: 6 images\n") && none.contains("Images: 3\n"))
    }

    @Test("a note Copy for AI leaves out gets its own line; one it has is not repeated")
    func noteLine() throws {
        try fixture.save("inspiration", "2026-11-18-noted-01G", [
            "id": "01G", "kind": "section", "title": "Noted", "createdAt": "2026-11-18T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"], "note": "  Use the spacing  ",
        ])
        try fixture.save("inspiration", "2026-11-18-linked-01H", [
            "id": "01H", "kind": "link", "title": "Linked", "createdAt": "2026-11-18T11:00:00Z",
            "source": ["url": "https://example.com/a", "domain": "example.com"], "note": "Read later",
        ])
        let section = server.tool("get_save", ["id": "01G"]).texts
        #expect(section.contains("\nNote: Use the spacing\nId: 01G"))
        let link = server.tool("get_save", ["id": "01H"]).texts
        #expect(link.components(separatedBy: "Read later").count == 2, "the note shows once")
        #expect(link.hasPrefix("Linked\nhttps://example.com/a\nNote: Read later\nId: 01H"))
    }

    @Test("a note whose words are also in the code or the title still gets its line")
    func noteInText() throws {
        try fixture.save("inspiration", "2026-11-19-gradient-01I", [
            "id": "01I", "kind": "section", "title": "Hero", "createdAt": "2026-11-19T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"], "note": "gradient",
            "files": ["css": "code/styles.css"],
        ])
        try fixture.put("spaces/inspiration/2026-11-19-gradient-01I/code/styles.css", ".hero { background: linear-gradient(red, blue); }")
        try fixture.save("inspiration", "2026-11-19-linear-01J", [
            "id": "01J", "kind": "section", "title": "Linear landing", "createdAt": "2026-11-19T11:00:00Z",
            "source": ["url": "https://linear.app/", "domain": "linear.app"], "note": "Linear",
        ])
        try fixture.save("inspiration", "2026-11-19-hover-01K", [
            "id": "01K", "kind": "motion", "title": "Hover", "createdAt": "2026-11-19T12:00:00Z",
            "source": ["url": "https://example.com/hover", "domain": "example.com"], "note": "hover",
        ])
        #expect(server.tool("get_save", ["id": "01I"]).texts.contains("\nNote: gradient\nId: 01I"))
        #expect(server.tool("get_space", ["space": "inspiration", "limit": 3]).texts.contains("\nNote: gradient\nId: 01I"))
        #expect(server.tool("get_save", ["id": "01J"]).texts.contains("\nNote: Linear\nId: 01J"))
        #expect(server.tool("get_save", ["id": "01K"]).texts == "https://example.com/hover\nNote: hover\nId: 01K\nFolder: \(fixture.realRoot)/spaces/inspiration/2026-11-19-hover-01K")
    }

    @Test("Copy for AI writes the note itself for exactly the kinds that say so")
    func writesNote() {
        for kind in SaveKind.allCases {
            var save = Sample.save(kind: kind)
            save.note = "Keep the rhythm"
            let text = CopyForAI.markdown(CopyForAI.Input(save: save, text: "Some text"), settings: CopyForAISettings())
            #expect(text.contains("Note: Keep the rhythm") == CopyForAI.writesNote(kind), "\(kind.rawValue)")
        }
    }

    @Test("a long run of spaces in the code is trimmed at the end in one pass")
    func longWhitespace() throws {
        let html = "<div>" + String(repeating: " ", count: 50_000) + "</div>\n" + String(repeating: " \n", count: 20_000)
        try fixture.save("inspiration", "2026-11-19-spaces-01L", [
            "id": "01L", "kind": "section", "title": "Spaces", "createdAt": "2026-11-19T13:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"], "files": ["html": "index.html"],
        ])
        try fixture.put("spaces/inspiration/2026-11-19-spaces-01L/index.html", html)
        let start = Date()
        let text = server.tool("get_save", ["id": "01L"]).texts
        #expect(Date().timeIntervalSince(start) < 5)
        #expect(text.contains("<div>" + String(repeating: " ", count: 50_000) + "</div>"))
    }

    @Test("the trim removes what the regular expression \\s+$ removed, and nothing else")
    func trimMatchesRegex() {
        let pieces = ["a", " ", "\t", "\n", "\r\n", "\u{0B}", "\u{0C}", "\u{85}", "\u{A0}", "\u{2028}", "\u{3000}", "\u{200B}", "\u{301}", "e\u{301}", "\u{FEFF}", "\u{1C}"]
        var seed: UInt64 = 88_172_645_463_325_252
        for _ in 0..<3000 {
            var text = ""
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            for step in 0..<Int(seed % 7) {
                text += pieces[Int((seed >> UInt64(step * 5)) % UInt64(pieces.count))]
            }
            let regex = text.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            #expect(CopyForAI.trimmingTrailingWhitespace(text) == regex, "\(text.unicodeScalars.map { String($0.value, radix: 16) })")
        }
    }

    @Test("a book cut in get_space counts all its highlights and ends on a whole one")
    func bookCut() throws {
        let highlights = (1...300).map { index in
            Highlight(text: "Passage \(index) begins. It says something worth keeping about habits. Passage \(index) ends.", added: "2026-11-25")
        }
        let folder = "spaces/inspiration/2026-11-28-habits-01M"
        try fixture.save("inspiration", "2026-11-28-habits-01M", [
            "id": "01M", "kind": "book", "title": "Atomic Habits", "createdAt": "2026-11-28T10:00:00Z",
            "source": ["url": "file:book", "domain": "This Mac"], "book": ["authors": ["James Clear"]],
            "files": ["text": "highlights.md"],
        ])
        try fixture.put("\(folder)/highlights.md", HighlightsMarkdown.render(title: "Atomic Habits", authors: ["James Clear"], highlights: highlights))

        let space = server.tool("get_space", ["space": "inspiration", "limit": 1]).texts
        let heading = try #require(space.range(of: #"Highlights \(first (\d+) of 300\):"#, options: .regularExpression))
        let shown = Int(space[heading].dropFirst("Highlights (first ".count).prefix { $0.isNumber }) ?? 0
        #expect(shown > 50 && shown < 300)
        #expect(space.components(separatedBy: " begins.").count - 1 == shown)
        #expect(space.components(separatedBy: " ends.").count - 1 == shown, "no highlight stops in the middle")
        #expect(space.contains("Cut to 12000 characters. Full file: "))

        let save = server.tool("get_save", ["id": "01M"]).texts
        #expect(save.contains("Highlights (300):"))
        #expect(!save.contains("Cut to"))
    }

    @Test("a book with more than 2 MB of highlights still counts every one")
    func bookCutLarge() throws {
        // About 3 MB: past what was once read to count them, within the 5 MB a book holds.
        let highlights = (1...24_000).map { index in
            Highlight(text: "Passage \(index) begins. It says something worth keeping about habits and days. Passage \(index) ends.", added: "2026-11-25")
        }
        let folder = "spaces/inspiration/2026-11-29-long-01Y"
        try fixture.save("inspiration", "2026-11-29-long-01Y", [
            "id": "01Y", "kind": "book", "title": "Long Book", "createdAt": "2026-11-29T10:00:00Z",
            "source": ["url": "file:book", "domain": "This Mac"], "files": ["text": "highlights.md"],
        ])
        let text = HighlightsMarkdown.render(title: "Long Book", authors: [], highlights: highlights)
        #expect(text.utf8.count > 2_500_000 && text.utf8.count < Save.Limits.highlightsText)
        try fixture.put("\(folder)/highlights.md", text)
        let save = server.tool("get_save", ["id": "01Y"]).texts
        #expect(save.range(of: #"Highlights \(first \d+ of 24000\):"#, options: .regularExpression) != nil)
        let space = server.tool("get_space", ["space": "inspiration", "limit": 1]).texts
        #expect(space.range(of: #"Highlights \(first \d+ of 24000\):"#, options: .regularExpression) != nil)
    }

    @Test("a board none of whose pictures can go sends its cover, and says so")
    func boardCover() throws {
        let folder = "spaces/inspiration/2026-11-29-cover-01X"
        try fixture.save("inspiration", "2026-11-29-cover-01X", [
            "id": "01X", "kind": "board", "title": "Covered", "createdAt": "2026-11-29T10:00:00Z",
            "source": ["url": "file:board", "domain": "This Mac"],
            "board": ["items": [["file": "board/1.png"], ["file": "board/2.png"]]],
            "files": ["preview": "preview.jpg"],
        ])
        let picture = Pictures.make(width: 40, height: 40)
        let cover = Pictures.make(width: 64, height: 64, type: "public.jpeg")
        try fixture.put("\(folder)/board/1.png", Pictures.make(width: 1218, height: 1))
        try fixture.put("\(folder)/board/2.png", picture)
        try fixture.put("\(folder)/preview.jpg", cover)

        // Board picture 1 is a line, and picture 2 is not on this Mac yet.
        let probe = CloudProbe(cloud: ["01X/board/2.png"])
        let away = fixture.server(probe: probe).tool("get_save", ["id": "01X"])
        #expect(away.images.compactMap { $0["data"] as? String } == [cover.base64EncodedString()])
        #expect(away.texts.contains("Picture attached: the cover of the board, drawn from its first pictures\n"))
        #expect(!away.texts.contains("Pictures attached:"))
        #expect(probe.requested.contains { $0.path.hasSuffix("01X/board/2.png") })

        // Once it is here, it goes alone, and the line is not counted.
        let here = fixture.server().tool("get_save", ["id": "01X"])
        #expect(here.images.compactMap { $0["data"] as? String } == [picture.base64EncodedString()])
        #expect(here.texts.contains("Pictures attached: 1 of 1\n"))
        #expect(!here.texts.contains("cover of the board"))

        let space = fixture.server(probe: probe).tool("get_space", ["space": "inspiration", "limit": 1])
        #expect(space.texts.contains("Covered"))
        #expect(space.images.compactMap { $0["data"] as? String } == [cover.base64EncodedString()])
        #expect(space.texts.contains("Picture attached: the cover of the board, drawn from its first pictures\n"))
        let none = fixture.server(probe: probe).tool("get_space", ["space": "inspiration", "limit": 1, "pictures": false])
        #expect(none.images.isEmpty)
        #expect(!none.texts.contains("attached"))
    }

    @Test("numbers print as people write them")
    func numbers() throws {
        #expect(MCPTools.number(320) == "320")
        #expect(MCPTools.number(320.5) == "320.5")
        #expect(MCPTools.number(1.234) == "1.23")
        #expect(MCPTools.number(0.1) == "0.1")
        let motion = MCPTools.details(Sample.save(motion: Save.Motion(duration: 250.75, easing: "ease-out", delay: "40ms")))
        #expect(motion == ["Motion: 250.75 ms, easing ease-out, delay 40ms"])
        var save = Sample.save()
        save.box = Save.Box(width: 1199.6, height: 640.4)
        save.colours = [Save.Colour(name: "Ink", hex: "#0a0a0a", role: "text"), Save.Colour(hex: "#fff")]
        save.fonts = [Save.FontInfo(family: "Inter", usage: "body"), Save.FontInfo(family: "Geist")]
        #expect(MCPTools.details(save) == ["Size: 1200 × 640 px", "Colour roles: #0A0A0A Ink, text", "Font use: Inter for body"])
    }

    @Test("a text file is cut at a character, never inside one")
    func cutCharacters() {
        let flags = String(repeating: "🇮🇹", count: 10)
        let cut = MCPLibrary.cut(Data(flags.utf8), complete: true, max: 4)
        #expect(cut.text == "🇮🇹🇮🇹🇮🇹🇮🇹")
        #expect(cut.cut)
        let bom = MCPLibrary.cut(Data("\u{FEFF}abc".utf8), complete: true, max: 3)
        #expect(bom.text == "abc" && !bom.cut)
        let partial = MCPLibrary.cut(Data("ab🇮🇹".utf8).prefix(6), complete: false, max: 10)
        #expect(partial.cut && partial.text == "ab")
    }

    // MARK: Paging by size (DESIGN item 8)

    @Test("a page stops before its text passes 60,000 characters and says where to go on")
    func budget() throws {
        let big = String(repeating: "<div>x</div>\n", count: 1200)
        for index in 1...7 {
            try fixture.save("big", "2026-12-0\(index)-big-0\(index)Z", [
                "id": "BIG\(index)", "kind": "section", "title": "Big \(index)", "createdAt": "2026-12-0\(index)T10:00:00Z",
                "source": ["url": "https://example.com/", "domain": "example.com"], "files": ["html": "index.html", "css": "style.css"],
            ])
            try fixture.put("spaces/big/2026-12-0\(index)-big-0\(index)Z/index.html", big)
            try fixture.put("spaces/big/2026-12-0\(index)-big-0\(index)Z/style.css", big)
        }
        let first = server.tool("get_space", ["space": "big"])
        let texts = first.content.compactMap { $0["text"] as? String }
        #expect(texts.joined().count <= MCPTools.pageText)
        #expect(texts.count == 3, "the head and two saves of about 24,000 characters each")
        #expect(first.texts.contains("Saves 1 to 2 of 7, newest first.\n\nCall get_space again with offset 2 for the next ones"))
        let next = server.tool("get_space", ["space": "big", "offset": 2, "limit": 25]).texts
        #expect(next.contains("Saves 3 to 4 of 7, newest first."))

        // One save larger than the budget (its note is never cut) still comes, alone.
        try fixture.save("huge", "2026-12-09-huge-09Z", [
            "id": "HUGE", "kind": "section", "title": "Huge", "createdAt": "2026-12-09T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"], "note": String(repeating: "y", count: 70_000),
        ])
        try fixture.save("huge", "2026-12-08-small-08Z", [
            "id": "SMALL", "kind": "section", "title": "Small", "createdAt": "2026-12-08T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"],
        ])
        let alone = server.tool("get_space", ["space": "huge"]).texts
        #expect(alone.contains("Saves 1 to 1 of 2, newest first."))
        #expect(alone.contains("Call get_space again with offset 1"))
        #expect(server.tool("get_space", ["space": "huge", "offset": 1]).texts.contains("Saves 2 to 2 of 2, newest first."))
    }
}

/// Which library the helper reads, asked again on every call (DESIGN, Library resolution).
@Suite("MCP library resolution")
struct MCPLibraryLocatorTests {
    @Test("the argument, then CREATIVEVAULT_LIBRARY, then the app's choice, then iCloud Drive")
    func order() throws {
        let temp = try TempLibrary(copyFixture: false)
        let config = temp.support.appendingPathComponent("config.json")
        let fallback = temp.base.appendingPathComponent("Default", isDirectory: true)
        try Data(#"{"libraryPath":"  /Users/me/Picked  ","theme":"dark"}"#.utf8).write(to: config)

        let env = MCPLibraryLocator(argument: nil, environment: { ["CREATIVEVAULT_LIBRARY": "  /tmp/FromEnv \n"] }, configURL: config, defaultLibrary: fallback)
        #expect(env.root().path == "/tmp/FromEnv")
        var argument = env
        argument.argument = "/tmp/FromArgument"
        #expect(argument.root().path == "/tmp/FromArgument")
        let blankEnv = MCPLibraryLocator(argument: nil, environment: { ["CREATIVEVAULT_LIBRARY": "   "] }, configURL: config, defaultLibrary: fallback)
        #expect(blankEnv.root().path == "/Users/me/Picked")

        // Read again on every call: a library picked in the app meanwhile is used at once.
        try Data(#"{"libraryPath":"/Users/me/Moved"}"#.utf8).write(to: config)
        #expect(blankEnv.root().path == "/Users/me/Moved")

        try Data(#"{"setupComplete":false}"#.utf8).write(to: config)
        #expect(blankEnv.root() == fallback.standardizedFileURL)
        try Data(#"{"libraryPath":"   "}"#.utf8).write(to: config)
        #expect(blankEnv.root() == fallback.standardizedFileURL)
        let noApp = MCPLibraryLocator(argument: nil, environment: { [:] }, configURL: temp.base.appendingPathComponent("none/config.json"), defaultLibrary: fallback)
        #expect(noApp.root() == fallback.standardizedFileURL)
    }

    @Test("the live default is the app's iCloud Drive folder")
    func liveDefault() {
        #expect(MCPLibraryLocator().defaultLibrary == AppPaths.defaultLibrary)
        #expect(MCPLibraryLocator().configURL == AppPaths.config())
    }

    @Test("no library: every tool says so, and how to fix it")
    func missing() throws {
        let temp = try TempLibrary(copyFixture: false)
        let server = MCPServer(environment: .init(
            locator: MCPLibraryLocator(argument: temp.root.path, environment: { [:] }, configURL: temp.support.appendingPathComponent("config.json")),
            probe: AlwaysLocalProbe()
        ))
        for (tool, arguments) in [("list_spaces", [:]), ("list_sites", [:]), ("search_saves", ["query": "x"]), ("get_save", ["id": "x"]), ("get_space", ["space": "x"])] as [(String, [String: Any])] {
            let reply = server.tool(tool, arguments)
            #expect(reply.isError)
            #expect(reply.texts == "No CreativeVault library at \(temp.root.path). Open CreativeVault and finish its setup, or start the server with --library set to your library folder.")
        }
        #expect(!FileManager.default.fileExists(atPath: temp.root.appendingPathComponent("spaces").path), "nothing is created")
    }
}
