import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import CreativeVaultCore

/// Copy for AI on a whole space or folder: one PDF with every save, never past the 100 pages
/// at which Claude stops looking at the pictures, saying what is not in it.
@Suite("A whole space for an AI")
struct SpaceForAITests {
    // MARK: Helpers

    /// A picture of one colour, as a PNG file.
    static func picture(at url: URL, width: Int = 120, height: Int = 80, red: CGFloat = 0.2) throws {
        let context = try #require(Canvas.make(width: width, height: height))
        context.setFillColor(CGColor(srgbRed: red, green: 0.4, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        try #require(Canvas.encode(image, type: "public.png", quality: 1)).write(to: url)
    }

    static func id(_ number: Int) -> String { "01JF3K8V2Q9M4T7B5N1R6C" + String(format: "%04d", number) }

    /// A save on disk, in the `refs` space of a temporary library.
    static func item(_ number: Int, in library: TempLibrary, kind: SaveKind = .section, title: String? = nil, pictured: Bool = true, html: String? = nil, change: (inout Save) -> Void = { _ in }) throws -> SavedItem {
        let folder = library.root.appendingPathComponent("spaces/refs/2026-11-28-save-\(id(number))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("code"), withIntermediateDirectories: true)
        var save = Sample.save(kind: kind, title: title ?? "Save \(number)", space: "refs")
        save.id = id(number)
        var files = Save.Files()
        if pictured {
            try picture(at: folder.appendingPathComponent("preview.png"))
            files.preview = "preview.png"
        }
        if let html {
            try Data(html.utf8).write(to: folder.appendingPathComponent("code/index.html"))
            files.html = "code/index.html"
        }
        save.files = files
        change(&save)
        return SavedItem(save: save, folderURL: folder, spaceFolder: "refs")
    }

    static func text(_ data: Data) throws -> String {
        try #require(PDFDocument(data: data)).string ?? ""
    }

    // MARK: Pages

    @Test("up to 50 saves have a page each, more share one, never past the limit", arguments: [1, 12, 50, 51, 100, 101, 200, 201, 300, 450, 600])
    func layouts(count: Int) {
        let layout = SpacePDF.Layout.fitting(cells: count, pages: SpaceForAI.maxPicturePages)
        #expect(layout.pages(for: count) <= SpaceForAI.maxPicturePages)
        if count <= 50 { #expect(layout.perPage == 1) } else { #expect(layout.perPage > 1) }
        // The roomiest one that fits: the next roomier would not.
        if let index = SpacePDF.Layout.all.firstIndex(of: layout), index > 1 {
            #expect(SpacePDF.Layout.all[index - 1].pages(for: count) > SpaceForAI.maxPicturePages)
        }
    }

    @Test("the numbers add up to at most 100 pages whatever the space holds")
    func limitsAddUp() {
        let contents = SpacePDF.pages(contents: SpaceForAI.maxSaves)
        #expect(contents + SpaceForAI.maxPicturePages < SpaceForAI.maxPages)
        #expect((contents + SpaceForAI.maxPicturePages) * SpaceForAI.tokensPerPage < SpaceForAI.maxTokens)
    }

    @Test("a large space stays within 100 pages, names every save it holds and says what is left out")
    func largeSpace() async throws {
        let library = try TempLibrary(copyFixture: false)
        let first = try Self.item(1, in: library)
        // The same files under other names: 1,100 saves without 1,100 folders.
        let items = (1...1_100).map { number -> SavedItem in
            var save = first.save
            save.id = Self.id(number)
            save.title = "Save \(number)"
            return SavedItem(save: save, folderURL: first.folderURL, spaceFolder: "refs")
        }
        let space = SpaceForAI.make(name: "Everything", items: items, settings: .init(), store: library.store())
        let held = space.entries.count
        #expect(held >= 400 && held <= 600)
        #expect(space.omitted == 1_100 - held)
        #expect(space.contents.count == held)
        #expect(space.overview.contains { $0.contains("\(1_100 - held) older saves not in this file") })
        #expect(space.summary(provider: "iCloud") == "Copied for AI: the newest \(held) of 1100 saves in one PDF. Paste it in your AI chat.")
        #expect(Self.planned(space).pages <= SpaceForAI.maxPages)
        #expect(Self.planned(space).tokens <= SpaceForAI.maxTokens)
    }

    /// The pages and the tokens of a space before it is drawn, by the app's own measure.
    static func planned(_ space: SpaceForAI) -> (pages: Int, tokens: Int) {
        let pages = SpacePDF.pages(contents: space.contents.count) + space.layout.pages(for: space.cells.count) + (space.flow.count + SpacePDF.linesPerPage - 1) / SpacePDF.linesPerPage
        let words = space.overview + space.contents.map(\.text) + space.cells.flatMap { [$0.heading] + space.layout.wrapped($0.facts).prefix(space.layout.factLines * space.layout.factColumns) } + space.flow.map(\.text)
        // The signs over the pictures too: a board's numbers, and a time on each frame.
        let signs = space.cells.flatMap(\.pictures).flatMap { picture -> [String] in
            if case .video = picture.source { return Array(repeating: "0.0 s", count: SpacePDF.frames) }
            return [picture.label].compactMap { $0 }
        }
        return (pages, pages * SpaceForAI.tokensPerPage + (words + signs).reduce(0) { $0 + SpaceForAI.tokens($1) })
    }

    @Test("many saves with many details stay within what a chat holds, and cut details are said", arguments: [120, 301, 600])
    func manyDetails(count: Int) throws {
        let library = try TempLibrary(copyFixture: false)
        let first = try Self.item(1, in: library) { save in
            save.colours = (0..<8).map { .init(hex: "#10203\($0)") }
            save.fonts = [.init(family: "Inter"), .init(family: "Instrument Serif")]
            save.note = String(repeating: "Keep the space between the cards. ", count: 30)
        }
        let items = (1...count).map { number -> SavedItem in
            var save = first.save
            save.id = Self.id(number)
            save.title = "A section about the number \(number) with a long name"
            return SavedItem(save: save, folderURL: first.folderURL, spaceFolder: "refs")
        }
        let space = SpaceForAI.make(name: "Details", items: items, settings: .init(), store: library.store())
        let planned = Self.planned(space)
        #expect(planned.pages <= SpaceForAI.maxPages)
        #expect(planned.tokens <= SpaceForAI.maxTokens + 1_000, "\(planned)")
        #expect(space.entries.count + space.omitted == count)
        #expect(space.entries.count >= min(count, 250), "\(space.entries.count)")
        #expect(space.entries.contains(where: \.factsCut) == space.overview.contains { $0.contains("are cut to fit this file") })
        // Every save in the file still shows its first details.
        #expect(space.cells.allSatisfy { !$0.facts.isEmpty })
    }

    /// Saves that share the files of `first`, so a large space costs a test nothing.
    static func copies(of first: SavedItem, _ numbers: ClosedRange<Int>, change: (inout Save, Int) -> Void) -> [SavedItem] {
        numbers.map { number in
            var save = first.save
            save.id = id(number)
            change(&save, number)
            return SavedItem(save: save, folderURL: first.folderURL, spaceFolder: "refs")
        }
    }

    static func notes(_ numbers: ClosedRange<Int>, in library: TempLibrary, text: String) throws -> [SavedItem] {
        let first = try item(numbers.lowerBound, in: library, kind: .note, pictured: false) { $0.files = .init(text: "note.md") }
        try Data(text.utf8).write(to: first.folderURL.appendingPathComponent("note.md"))
        return copies(of: first, numbers) { save, number in save.title = "Note \(number)" }
    }

    @Test("roomier pages never take the room of the person's own texts", arguments: [200, 280, 300], ["A long name for a page about cards, lists and the space between them, saved to look at", "カードとリストと余白についての長い名前のページで、後でもう一度見るために保存したもの"])
    func roomForTexts(count: Int, title: String) throws {
        let library = try TempLibrary(copyFixture: false)
        let first = try Self.item(1, in: library, kind: .link)
        let links = Self.copies(of: first, 1...count) { save, number in
            save.title = "\(title) \(number)"
            save.source = .init(url: "https://example.com/" + String(repeating: "a-long-address/", count: 14) + "\(number)", domain: "example.com")
            save.note = String(repeating: "\(title). ", count: 8)
        }
        let notes = try Self.notes((count + 1)...(count + 5), in: library, text: String(repeating: "Words the person wrote and wants to share. ", count: 120))
        let space = SpaceForAI.make(name: "Links", items: notes + links, settings: .init(), store: library.store())
        #expect(Self.planned(space).tokens <= SpaceForAI.maxTokens + 1_000, "\(Self.planned(space))")
        for entry in space.entries.prefix(5) { #expect((entry.texts.first?.text.count ?? 0) > 3_000, "\(entry.texts.first?.text.count ?? 0)") }
    }

    @Test("a long prompt stays whole before every picture has a page to itself", arguments: [(50, 45_000), (50, 54_000), (45, 54_000)])
    func wholePrompt(count: Int, length: Int) throws {
        let library = try TempLibrary(copyFixture: false)
        let first = try Self.item(1, in: library)
        let sections = Self.copies(of: first, 1...count) { save, number in
            save.note = String(repeating: "Keep the space between the cards and the small title over them, number \(number). ", count: 14)
        }
        let prompt = try Self.item(count + 1, in: library, kind: .prompt, pictured: false) { $0.files = .init(text: "prompt.md") }
        let words = "A prompt with many words about the page to make. "
        try Data(String(repeating: words, count: length / words.count).utf8).write(to: prompt.folderURL.appendingPathComponent("prompt.md"))
        let space = SpaceForAI.make(name: "Prompt", items: [prompt] + sections, settings: .init(), store: library.store())
        let text = try #require(space.entries[0].texts.first?.text)
        #expect(!text.contains("[Cut here, "), "\(text.count) of \(length)")
        #expect(Self.planned(space).tokens <= SpaceForAI.maxTokens + 1_000, "\(Self.planned(space))")
    }

    @Test("a board in many places, with a number on every picture, stays within what a chat holds", arguments: [40, 100])
    func largeBoards(count: Int) throws {
        let library = try TempLibrary(copyFixture: false)
        let first = try Self.item(1, in: library, kind: .board, pictured: false) { save in
            save.board = .init(items: (1...60).map { .init(file: "images/\($0).png") })
        }
        try FileManager.default.createDirectory(at: first.folderURL.appendingPathComponent("images"), withIntermediateDirectories: true)
        for number in 1...60 { try Self.picture(at: first.folderURL.appendingPathComponent("images/\(number).png"), width: 12, height: 8) }
        let boards = Self.copies(of: first, 1...count) { save, number in save.title = "A board with a long name about the many ways to show a list of cards, number \(number)" }
        let notes = try Self.notes((count + 1)...(count + 20), in: library, text: String(repeating: "Words to fill what is left of the file. ", count: 2_000))
        let space = SpaceForAI.make(name: "Boards", items: boards + notes, settings: .init(), store: library.store())
        #expect(space.cells.count > space.entries.filter { !$0.pictures.isEmpty }.count)
        #expect(Self.planned(space).tokens <= SpaceForAI.maxTokens + 1_000, "\(Self.planned(space))")
    }

    @Test("details cut beside a picture end in … as they are drawn", arguments: [60, 200, 300])
    func cutSign(count: Int) throws {
        let library = try TempLibrary(copyFixture: false)
        let first = try Self.item(1, in: library)
        let words = ["every", "label", "sits", "on", "the", "grid", "with", "illustrations", "and", "small", "titles", "in", "sentence", "case"]
        let items = Self.copies(of: first, 1...count) { save, number in
            save.note = (0..<400).map { words[($0 * 7 + number * 3 + $0 / 5) % words.count] }.joined(separator: " ")
        }
        let space = SpaceForAI.make(name: "Cut", items: items, settings: .init(), store: library.store())
        let room = space.layout.factLines * space.layout.factColumns
        var cut = 0
        for (entry, cell) in zip(space.entries, space.cells) where entry.factsCut {
            let lines = space.layout.wrapped(cell.facts)
            #expect(lines.count <= room && lines.last?.hasSuffix("\u{2026}") == true, "\(entry.number): \(lines.suffix(2))")
            cut += 1
        }
        #expect(cut > 10)
    }

    @Test("the first page has room for every line it needs, however scattered what is missing is")
    func firstPage() throws {
        let library = try TempLibrary(copyFixture: false)
        let short = try Self.item(1, in: library, html: "<p>Short</p>") { save in
            save.colours = (0..<12).map { .init(hex: String(format: "#1020%02X", $0)) }
            save.fonts = (0..<8).map { .init(family: "A font family with a long name \($0)") }
        }
        let long = try Self.item(2, in: library, html: String(repeating: "<p>Long</p>", count: 60_000))
        let items = Self.copies(of: short, 1...1_100) { _, _ in }.enumerated().map { index, item in
            index.isMultiple(of: 2) ? item : SavedItem(save: { var save = long.save; save.id = item.id; return save }(), folderURL: long.folderURL, spaceFolder: "refs")
        }
        var settings = CopyForAISettings()
        settings.screenshot = false
        let space = SpaceForAI.make(name: "Scattered", items: items, waiting: 3, settings: settings, store: library.store())
        let out = space.entries.filter(\.codeLeftOut).count
        #expect(out > 100)
        let lines = space.overview.flatMap { SpacePDF.wrap($0, font: .plain(14), width: SpacePDF.content.width) }
        #expect(lines.count <= 16, "\(lines.count) lines")
        // Only what has code is said to miss it.
        #expect(space.overview.contains { $0.contains("The code of \(out) saves (\(out) sections) is too long for this file. The code that fits is in the text pages") })
        #expect(space.overview.contains { $0.contains("older saves not in this file") })
    }

    @Test("texts and code never push the file past 100 pages, and what is cut or left out is said")
    func longTexts() async throws {
        let library = try TempLibrary(copyFixture: false)
        let line = "The quick brown fox jumps over the lazy dog and runs home again.\n"
        var items: [SavedItem] = []
        for number in 1...40 {
            items.append(try Self.item(number, in: library, kind: .note, pictured: false) { save in
                save.files = .init(text: "note.md")
            })
            try Data(String(repeating: line, count: 400).utf8).write(to: items[number - 1].folderURL.appendingPathComponent("note.md"))
        }
        for number in 41...90 {
            items.append(try Self.item(number, in: library, html: String(repeating: "<p>\(number)</p>\n", count: 300)))
        }
        let space = SpaceForAI.make(name: "Long", items: items, settings: .init(), store: library.store())
        let data = try #require(await SpacePDF.data(for: space))
        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount <= SpaceForAI.maxPages)
        #expect(space.entries.contains { $0.codeLeftOut })
        #expect(space.overview.contains { $0.contains("too long for this file") })
        let text = document.string ?? ""
        #expect(text.contains("Cut here, "))
        for item in items { #expect(text.contains(item.title)) }
    }

    @Test("cutting a text never takes more than its room, and says how much is missing", arguments: [5, 6, 20, 60])
    func cuts(lines: Int) {
        let text = (1...200).map { "Line \($0)" }.joined(separator: "\n")
        let room = SpaceForAI.Room(lines: lines, tokens: 100_000)
        let block = SpaceForAI.cut(.init(language: nil, text: text), to: room)
        #expect(SpacePDF.columnLines(block.text).count + 1 <= lines)
        #expect(block.text.contains("more characters"))
        // One endless line is cut inside.
        let endless = SpaceForAI.cut(.init(language: "css", text: String(repeating: "a", count: 90_000)), to: .init(lines: 10, tokens: 1_000_000))
        #expect(SpacePDF.columnLines(endless.text).count + 1 <= 10)
        #expect(endless.text.hasPrefix("aaaa"))
        // Tokens count as lines do.
        let dear = SpaceForAI.cut(.init(language: nil, text: String(repeating: "word ", count: 9_000)), to: .init(lines: 5_000, tokens: 500))
        #expect(SpaceForAI.tokens(dear.text) <= 500)
        // A short first line, then one that never ends: the room that is left goes to its start.
        let licence = "/*! lib 3.1 */\n" + String(repeating: "a{b:c}", count: 20_000)
        let byLines = SpaceForAI.cut(.init(language: "css", text: licence), to: .init(lines: 60, tokens: 1_000_000))
        #expect((54...60).contains(SpacePDF.columnLines(byLines.text).count + 1))
        let byTokens = SpaceForAI.cut(.init(language: "css", text: licence), to: .init(lines: 5_000, tokens: 4_000))
        #expect((3_700...4_000).contains(SpaceForAI.Room.cost(lines: SpacePDF.columnLines(byTokens.text).count + 1, words: SpaceForAI.tokens(byTokens.text))))
        // Between words where it can.
        #expect(dear.text.contains("word\n[Cut here, "))
        // What fits stays as it is.
        #expect(SpaceForAI.cut(.init(language: nil, text: "a\nb"), to: .init(lines: 3, tokens: 100)).text == "a\nb")
    }

    @Test("one long text never takes the room of the short ones")
    func shareOfTexts() throws {
        let library = try TempLibrary(copyFixture: false)
        var items: [SavedItem] = []
        for number in 1...31 {
            let note = try Self.item(number, in: library, kind: .note, pictured: false) { $0.files = .init(text: "note.md") }
            let text = number == 1 ? String(repeating: "A very long text indeed. ", count: 16_000) : String(repeating: "Short \(number). ", count: 30)
            try Data(text.utf8).write(to: note.folderURL.appendingPathComponent("note.md"))
            items.append(note)
        }
        let space = SpaceForAI.make(name: "Texts", items: items, settings: .init(), store: library.store())
        #expect(space.entries[0].texts.first?.text.contains("Cut here, ") == true)
        #expect(space.entries.dropFirst().allSatisfy { $0.texts.first?.text.contains("Cut here, ") == false })
        // In the file they keep the order of their numbers.
        #expect(space.entries.map(\.number) == Array(1...31))
        #expect(Self.planned(space).tokens <= SpaceForAI.maxTokens + 1_000)
    }

    @Test("a letter of Japanese costs what an AI pays for it")
    func tokensByScript() {
        #expect(SpaceForAI.tokens("abcdef") == 2)
        #expect(SpaceForAI.tokens("日本語") == 3)
        #expect(SpaceForAI.tokens("caffè") == 2)
        #expect(SpaceForAI.tokens("") == 0)
    }

    // MARK: What is in it

    @Test("every save is in the PDF as words: number, title, kind, source, fonts, colours, note")
    func details() async throws {
        let library = try TempLibrary(copyFixture: false)
        let hero = try Self.item(1, in: library, title: "Northwind office flow", html: "<main class=\"hero\">Fine office</main>") { save in
            save.colours = [.init(hex: "#1a2b3c")]
            save.fonts = [.init(family: "Inter")]
            save.note = "For the pricing page"
        }
        let store = library.store()
        let space = SpaceForAI.make(name: "References", items: [hero], settings: .init(), store: store)
        let data = try #require(await SpacePDF.data(for: space))
        let text = try Self.text(data)
        // "ffi" and "fl" read back as letters, never as one sign.
        for expected in ["References", "1. Northwind office flow (section)", "https://linear.app", "#1A2B3C", "Inter", "For the pricing page", "<main class=\"hero\">Fine office</main>", "HTML"] {
            #expect(text.contains(expected), "missing: \(expected)")
        }
        // Beside the file only one line, so a chat that takes both never reads it all twice.
        #expect(space.text == "References: 1 save from CreativeVault (1 section)")
        #expect(space.summary(provider: "iCloud") == "Copied for AI: 1 save in one PDF. Paste it in your AI chat.")
    }

    @Test("Settings › Copy for AI decides about code, screenshots, fonts and colours, and links")
    func settings() throws {
        let library = try TempLibrary(copyFixture: false)
        let section = try Self.item(1, in: library, html: "<b>secret sauce</b>") { $0.colours = [.init(hex: "#123456")] }
        let image = try Self.item(2, in: library, kind: .image)
        let off = CopyForAISettings(code: false, screenshot: false, fontsAndColours: false, motion: false, sourceLink: false)
        let space = SpaceForAI.make(name: "Less", items: [section, image], settings: off, store: library.store())
        #expect(space.entries[0].pictures.isEmpty)
        #expect(space.entries[0].code.isEmpty)
        #expect(space.entries[0].facts.allSatisfy { !$0.hasPrefix("Source") && !$0.hasPrefix("Colours") })
        // An image is its picture and its link, so both always go.
        #expect(space.entries[1].pictures.count == 1)
        #expect(space.entries[1].facts.contains { $0.hasPrefix("Source") })
        #expect(!space.flow.contains { $0.text.contains("secret sauce") })
    }

    @Test("an animation without a recording follows the settings, as it does on its own")
    func codeAnimation() async throws {
        let library = try TempLibrary(copyFixture: false)
        let coded = try Self.item(1, in: library, kind: .motion, html: "<i>spin</i>")
        let off = CopyForAISettings(code: true, screenshot: false, fontsAndColours: false, motion: false, sourceLink: false)
        let entry = SpaceForAI.make(name: "Motion", items: [coded], settings: off, store: library.store()).entries[0]
        #expect(entry.pictures.isEmpty)
        #expect(entry.code.count == 1)
        #expect(!entry.facts.contains { $0.hasPrefix("Source") })
        #expect(SpaceForAI.make(name: "Motion", items: [coded], settings: .init(), store: library.store()).entries[0].pictures.count == 1)
        // A recording is the save, so it goes, with its link.
        let recorded = try await MotionPosterTests.motionSave(in: library, blank: 0, shown: 3)
        let shown = SpaceForAI.make(name: "Motion", items: [recorded], settings: off, store: library.store()).entries[0]
        #expect(shown.pictures.count == 1)
        #expect(shown.facts.contains { $0.hasPrefix("Source") })
    }

    @Test("keys are masked in titles and notes too, and links stay whole")
    func maskedEverywhere() async throws {
        let library = try TempLibrary(copyFixture: false)
        let key = "sk-" + String(repeating: "a1B2", count: 8)
        let item = try Self.item(1, in: library, title: "Deploy \(key)") { $0.note = "Staging \(key)" }
        let space = SpaceForAI.make(name: "Keys", items: [item], settings: .init(), store: library.store())
        let text = try Self.text(try #require(await SpacePDF.data(for: space)))
        #expect(!text.contains(key))
        #expect(text.contains(SecretText.replacement))
        #expect(space.entries[0].facts.contains("Source: \(item.save.source.url)"))
    }

    @Test("the whole page is never shown in place of the part that was saved")
    func partOnly() throws {
        let library = try TempLibrary(copyFixture: false)
        let box = try JSONDecoder().decode(Save.Box.self, from: Data(#"{"width":300,"height":120,"x":40,"y":20,"viewportWidth":1280,"viewportHeight":800,"scrollX":0,"scrollY":0}"#.utf8))
        func pictures(_ placed: Bool) throws -> [URL] {
            let item = try Self.item(placed ? 1 : 2, in: library) { save in
                save.files?.screenshot = "screenshot.png"
                save.box = placed ? box : nil
            }
            #expect((item.placement != nil) == placed)
            guard case .file(let files) = try #require(SpaceForAI.pictures(of: item, settings: .init()).first).source else { return [] }
            return files
        }
        #expect(try pictures(true).map(\.lastPathComponent) == ["preview.png"])
        #expect(try pictures(false).map(\.lastPathComponent) == ["preview.png", "screenshot.png"])
    }

    @Test("a stand in that is still in the cloud is never opened")
    func standIns() throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try Self.item(1, in: library) { save in
            save.files?.screenshot = "screenshot.png"
            save.box = nil
        }
        let probe = FakeCloudProbe()
        let store = library.store(probe: probe)
        func files() throws -> [String] {
            guard case .file(let files) = try #require(SpaceForAI.make(name: "Cloud", items: [item], settings: .init(), store: store).cells.first?.pictures.first).source else { return [] }
            return files.map(\.lastPathComponent)
        }
        let screenshot = item.folderURL.appendingPathComponent("screenshot.png")
        try Self.picture(at: screenshot)
        #expect(try files() == ["preview.png", "screenshot.png"])
        probe.set(.notDownloaded, for: screenshot)
        #expect(try files() == ["preview.png"])
        #expect(probe.requested.isEmpty)
    }

    @Test("code that cannot be read is said")
    func unreadCode() throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try Self.item(1, in: library, html: "<b>gone</b>")
        try FileManager.default.removeItem(at: try #require(item.htmlURL))
        let space = SpaceForAI.make(name: "Gone", items: [item], settings: .init(), store: library.store())
        #expect(space.entries[0].codeUnread)
        #expect(space.overview.contains("The code of 1 could not be read."))
    }

    @Test("kinds are counted in words, and numbers in spans")
    func counting() throws {
        let library = try TempLibrary(copyFixture: false)
        let one = try Self.item(1, in: library, kind: .colours)
        let two = try Self.item(2, in: library, kind: .colours)
        #expect(SpaceForAI.make(name: "Brand", items: [one], settings: .init(), store: library.store()).text == "Brand: 1 save from CreativeVault (1 colour)")
        #expect(SpaceForAI.make(name: "Brand", items: [one, two], settings: .init(), store: library.store()).text == "Brand: 2 saves from CreativeVault (2 colours)")
        #expect(SpaceForAI.spans([3]) == "3")
        #expect(SpaceForAI.spans([3, 5]) == "3 and 5")
        #expect(SpaceForAI.spans([1, 4, 5, 6, 7, 9, 10]) == "1, 4 to 7, 9 and 10")
    }

    @Test("prompts, skills, code, boards and their pictures go whole, with secrets masked")
    func kinds() async throws {
        let library = try TempLibrary(fixture: TempLibrary.kindsFixture)
        let store = library.store()
        let items = store.load().items
        let prompt = try #require(items.first { $0.kind == .prompt })
        let url = try #require(prompt.textURL)
        let key = "sk-" + String(repeating: "a1B2", count: 8)
        try Data("A neon fox\nkey \(key)".utf8).write(to: url)
        let space = SpaceForAI.make(name: "Kinds", items: items, settings: .init(), store: store)
        #expect(space.entries.map(\.number) == Array(1...items.count))
        #expect(space.flow.contains { $0.text.contains("A neon fox") })
        #expect(space.flow.contains { $0.text.contains(SecretText.replacement) })
        let text = try Self.text(try #require(await SpacePDF.data(for: space)))
        #expect(!text.contains(key))
        for item in items { #expect(text.contains(String(item.title.prefix(12)))) }
        for board in items where board.kind == .board {
            let entry = try #require(space.entries.first { $0.id == board.id })
            #expect(entry.pictures.count == board.boardImageURLs.count)
        }
    }

    @Test("an animation is its frames over time, and its own picture when the video cannot be read")
    func animations() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try await MotionPosterTests.motionSave(in: library, blank: 0, shown: 20)
        let space = SpaceForAI.make(name: "Motion", items: [item], settings: .init(), store: library.store())
        let cell = try #require(space.cells.first)
        let tiles = await SpacePDF.tiles(of: cell, in: CGSize(width: 1_000, height: 600))
        #expect(tiles.count == SpacePDF.frames)
        #expect(tiles.first?.label == "0.0 s")
        #expect(tiles.allSatisfy { $0.label?.hasSuffix(" s") == true })
        #expect(space.overview.contains { $0.contains("frames of its recording") })

        try Data("not a video".utf8).write(to: try #require(item.videoURL))
        try Self.picture(at: item.folderURL.appendingPathComponent("preview.webp"))
        let still = await SpacePDF.tiles(of: cell, in: CGSize(width: 1_000, height: 600))
        #expect(still.count == 1)
        #expect(still.first?.label == nil)
    }

    @Test("frames are spread from the first to just before the end")
    func frameTimes() {
        #expect(MotionPoster.frameTimes(duration: 0, count: 6) == [0])
        #expect(MotionPoster.frameTimes(duration: .nan, count: 6) == [0])
        let times = MotionPoster.frameTimes(duration: 5.05, count: 6)
        #expect(times.count == 6)
        #expect(times.first == 0)
        #expect(abs((times.last ?? 0) - 5) < 0.001)
        #expect(MotionPoster.frameTimes(duration: 0.3, count: 6).count == 3)
    }

    @Test("a tall picture is cut in parts that together are the whole of it")
    func tallPictures() throws {
        let library = try TempLibrary(copyFixture: false)
        let url = library.base.appendingPathComponent("tall.png")
        try Self.picture(at: url, width: 300, height: 3_000)
        let tiles = SpacePDF.whole([url], in: CGSize(width: 1_120, height: 680))
        #expect(tiles.count > 1)
        #expect(tiles.allSatisfy { $0.label?.contains("top to bottom") == true })
        let width = try #require(tiles.first?.image).width
        let height = tiles.reduce(0) { $0 + ($1.image?.height ?? 0) }
        #expect(abs(Double(height) / Double(width) - 10) < 0.1)
        // A small one stays whole, though as tall: it is shown at its size.
        try Self.picture(at: url, width: 120, height: 640)
        #expect(SpacePDF.whole([url], in: CGSize(width: 1_120, height: 680)).count == 1)
        // A wide one too.
        try Self.picture(at: url, width: 800, height: 500)
        #expect(SpacePDF.whole([url], in: CGSize(width: 1_120, height: 680)).count == 1)
    }

    @Test("a picture keeps at most twice the pixels it is shown at")
    func pictureSize() throws {
        let library = try TempLibrary(copyFixture: false)
        let url = library.base.appendingPathComponent("wide.png")
        try Self.picture(at: url, width: 3_000, height: 2_000)
        #expect(try #require(SpacePDF.whole([url], in: CGSize(width: 1_120, height: 680)).first?.image).width == 1_600)
        #expect(try #require(SpacePDF.whole([url], in: CGSize(width: 262, height: 181)).first?.image).width == 524)
        // An SVG too, whatever the screen's scale.
        let drawing = library.base.appendingPathComponent("logo.svg")
        try Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"20\"><rect width=\"40\" height=\"20\" fill=\"#c00\"/></svg>".utf8).write(to: drawing)
        #expect(try #require(SpacePDF.read([drawing], maxPixel: 600)).width == 600)
    }

    @Test("the pictures of a board and the frames of an animation too, in their own places")
    func gridSizes() async throws {
        let library = try TempLibrary(copyFixture: false)
        let url = library.base.appendingPathComponent("large.png")
        try Self.picture(at: url, width: 1_600, height: 1_000)
        let board = SpaceForAI.Cell(heading: "1. Board (board)", ending: " (board)", pictures: (1...12).map { .init(source: .file([url]), label: "\($0)") }, facts: [])
        let motion = try await MotionPosterTests.motionSave(in: library, blank: 0, shown: 20)
        let recorded = SpaceForAI.Cell(heading: "2. Motion (animation)", ending: " (animation)", pictures: [.init(source: .video(try #require(motion.videoURL), otherwise: []))], facts: [])
        for layout in [SpacePDF.Layout.all[0], .densest] {
            let area = SpacePDF.pictureFrame(layout.frame(0), layout: layout)
            for cell in [board, recorded] {
                let tiles = await SpacePDF.tiles(of: cell, in: area.size)
                let grid = SpacePDF.Grid.best(for: tiles.map(\.size), labelled: true, in: area.size)
                for (index, tile) in tiles.enumerated() {
                    let shown = grid.frame(index, in: area).picture(tile.size)
                    let kept = CGFloat(try #require(tile.image).width)
                    #expect(kept <= max(64, shown.width * 2 + 4), "\(cell.heading) \(layout.perPage): \(kept) for \(shown.width)")
                }
            }
        }
    }

    @Test("a picture of a board that cannot be read keeps its place and its number")
    func brokenInBoard() async throws {
        let library = try TempLibrary(copyFixture: false)
        var pictures: [SpaceForAI.Picture] = []
        for number in 1...3 {
            let url = library.base.appendingPathComponent("\(number).png")
            if number == 2 { try Data("broken".utf8).write(to: url) } else { try Self.picture(at: url) }
            pictures.append(.init(source: .file([url]), label: "\(number)"))
        }
        let cell = SpaceForAI.Cell(heading: "1. Board (board)", ending: " (board)", pictures: pictures, facts: [])
        let tiles = await SpacePDF.tiles(of: cell, in: CGSize(width: 1_000, height: 600))
        #expect(tiles.map(\.label) == ["1", "2", "3"])
        #expect(tiles.map { $0.image == nil } == [false, true, false])
        // Not one of them: the place says it once.
        let none = SpaceForAI.Cell(heading: cell.heading, ending: cell.ending, pictures: [pictures[1], pictures[1]], facts: [])
        #expect(await SpacePDF.tiles(of: none, in: CGSize(width: 1_000, height: 600)).isEmpty)
    }

    @Test("a picture that cannot be read is said, never skipped")
    func brokenPicture() async throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try Self.item(1, in: library)
        try Data("broken".utf8).write(to: item.folderURL.appendingPathComponent("preview.png"))
        let space = SpaceForAI.make(name: "Broken", items: [item], settings: .init(), store: library.store())
        let text = try Self.text(try #require(await SpacePDF.data(for: space)))
        #expect(text.contains("Its picture could not be read."))
        #expect(text.contains("1. Save 1"))
    }

    @Test("a white logo on a clear background is drawn on black, so it shows")
    func lightOnClear() throws {
        let context = try #require(Canvas.make(width: 64, height: 64))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 20, y: 20, width: 24, height: 24))
        #expect(SpacePDF.isLightOnClear(try #require(context.makeImage())))
        context.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 20, y: 20, width: 24, height: 24))
        #expect(!SpacePDF.isLightOnClear(try #require(context.makeImage())))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.clear(CGRect(x: 0, y: 0, width: 64, height: 64))
        context.fill(CGRect(x: 20, y: 20, width: 24, height: 12))
        context.setFillColor(CGColor(srgbRed: 0.88, green: 0.11, blue: 0.28, alpha: 1))
        context.fill(CGRect(x: 20, y: 34, width: 24, height: 10))
        #expect(SpacePDF.isLightOnClear(try #require(context.makeImage())), "white words beside a red sign")
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        #expect(!SpacePDF.isLightOnClear(try #require(context.makeImage())), "a full white picture has no clear background")
    }

    @Test("saves still downloading are counted in the file and in the toast")
    func waiting() throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try Self.item(1, in: library)
        let space = SpaceForAI.make(name: "Some", items: [item], waiting: 2, settings: .init(), store: library.store())
        #expect(space.total == 3)
        #expect(space.overview.contains { $0.contains("2 more saves still downloading") })
        #expect(space.summary(provider: "iCloud") == "Copied for AI: 1 of 3 saves in one PDF. 2 are still downloading from iCloud.")
    }

    @Test("details too long for the picture page go to the text pages whole")
    func longNote() async throws {
        let library = try TempLibrary(copyFixture: false)
        let note = (1...120).map { "thought \($0) about spacing" }.joined(separator: ", ")
        let item = try Self.item(1, in: library) { $0.note = note }
        let space = SpaceForAI.make(name: "Notes", items: [item], settings: .init(), store: library.store())
        #expect(space.cells.first?.facts == ["Its details are in the text pages, under 1."])
        #expect(space.flow.contains { $0.text.contains("thought 120") })
    }

    @Test("the files it reads are the ones asked for from iCloud")
    func files() async throws {
        let library = try TempLibrary(copyFixture: false)
        let section = try Self.item(1, in: library, html: "<p>1</p>")
        #expect(SpaceForAI.files(for: section, settings: .init()).map(\.lastPathComponent) == ["preview.png", "index.html"])
        #expect(SpaceForAI.files(for: section, settings: .init(code: false, screenshot: false)).isEmpty)
        let motion = try await MotionPosterTests.motionSave(in: library, blank: 0, shown: 3)
        #expect(SpaceForAI.files(for: motion, settings: .init()).map(\.lastPathComponent).first == "motion.mp4")
    }

    @Test("a folder inside the space is named with the save")
    func folders() throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try Self.item(1, in: library)
        let inside = SavedItem(save: item.save, folderURL: item.folderURL, spaceFolder: "refs", subfolder: "landing-pages")
        let shown = SpaceForAI.make(name: "Refs", items: [inside], showFolders: true, settings: .init(), store: library.store())
        #expect(shown.entries[0].facts.contains { $0.hasPrefix("Folder: ") })
        let hidden = SpaceForAI.make(name: "Refs", items: [inside], settings: .init(), store: library.store())
        #expect(!hidden.entries[0].facts.contains { $0.hasPrefix("Folder: ") })
    }

    @Test("web font rules do not go, and the file says so")
    func fontRules() throws {
        let library = try TempLibrary(copyFixture: false)
        let item = try Self.item(1, in: library, html: "<style>@font-face { font-family: A; src: url(\"a.woff2\"); }\n@font-face{font-family:B}\nb { color: red }</style>")
        let space = SpaceForAI.make(name: "Fonts", items: [item], settings: .init(), store: library.store())
        #expect(space.entries[0].code.first?.text == "<style>b { color: red }</style>")
        #expect(space.overview.contains { $0.hasSuffix("no @font-face rules.") })
        let named = try Self.item(2, in: library, html: "<b>b</b>") { $0.fonts = [.init(family: "Inter")] }
        #expect(SpaceForAI.make(name: "Fonts", items: [named], settings: .init(), store: library.store()).overview.contains { $0.contains("the details name the fonts") })
        #expect(SpaceForAI.withoutFontRules("a { b: c }") == "a { b: c }")
    }

    @Test("the whole file stays within what a chat holds, however much there is to say")
    func tokens() async throws {
        let library = try TempLibrary(copyFixture: false)
        var items: [SavedItem] = []
        for number in 1...120 {
            items.append(try Self.item(number, in: library, html: String(repeating: "<p>\(number) words of code</p>\n", count: 200)))
        }
        for number in 121...160 {
            let note = try Self.item(number, in: library, kind: .note, pictured: false) { $0.files = .init(text: "note.md") }
            try Data(String(repeating: "Some words to keep. ", count: 1_000).utf8).write(to: note.folderURL.appendingPathComponent("note.md"))
            items.append(note)
        }
        let space = SpaceForAI.make(name: "Much", items: items, settings: .init(), store: library.store())
        let data = try #require(await SpacePDF.data(for: space))
        let document = try #require(PDFDocument(data: data))
        let tokens = document.pageCount * SpaceForAI.tokensPerPage + SpaceForAI.tokens(document.string ?? "")
        #expect(tokens <= SpaceForAI.maxTokens + 5_000)
        #expect(document.pageCount <= SpaceForAI.maxPages)
    }

    // MARK: Words

    @Test("lines never pass the column and lose no letter")
    func wrapping() {
        let text = "body{font-family:\"Inter\",sans-serif}" + String(repeating: "x", count: 400) + " caffè 日本語 👩‍👩‍👧 end"
        let lines = SpacePDF.columnLines(text)
        #expect(lines.allSatisfy { SpacePDF.width($0, font: .mono(SpacePDF.textSize)) <= SpacePDF.columnWidth + 0.5 })
        #expect(lines.joined().replacingOccurrences(of: " ", with: "") == text.replacingOccurrences(of: " ", with: ""))
        #expect(SpacePDF.columnLines("a\n\nb") == ["a", "", "b"])
        // Minified code is one line, far longer than Core Text is given at once.
        for long in [String(repeating: "a{color:red} ", count: 2_000), String(repeating: "👩‍👩‍👧é", count: 1_500)] {
            let lines = SpacePDF.columnLines(long)
            #expect(lines.allSatisfy { SpacePDF.width($0, font: .mono(SpacePDF.textSize)) <= SpacePDF.columnWidth + 0.5 })
            #expect(lines.joined().replacingOccurrences(of: " ", with: "") == long.replacingOccurrences(of: " ", with: ""))
            // No short line where one stretch ends and the next begins.
            #expect(lines.dropLast().allSatisfy { SpacePDF.width($0, font: .mono(SpacePDF.textSize)) > SpacePDF.columnWidth * 0.7 })
        }
        #expect(SpacePDF.clean("a\r\nb\tc\u{0}d") == "a\nb  cd")
    }

    @Test("a long title is cut, never the kind after it")
    func longTitle() {
        let ending = " (link)"
        for title in [String(repeating: "Come creare contenuti ", count: 8), String(repeating: "a1b2", count: 60)] {
            let line = SpacePDF.oneLine("2. " + title + ending, keeping: ending)
            #expect(line.hasSuffix("\u{2026}" + ending))
            #expect(line.count > 40, "\(line)")
            #expect(SpacePDF.width(line, font: .mono(SpacePDF.textSize)) <= SpacePDF.columnWidth + 0.5)
        }
        #expect(SpacePDF.oneLine("2. Short (link)", keeping: ending) == "2. Short (link)")
    }

    // MARK: The file

    @Test("nothing is made for a library that is not open any more")
    func cancelled() async throws {
        let library = try TempLibrary(copyFixture: false)
        let space = SpaceForAI.make(name: "Old", items: [try Self.item(1, in: library)], settings: .init(), store: library.store())
        let task = Task { () -> Data? in
            while !Task.isCancelled { await Task.yield() }
            return await SpacePDF.data(for: space)
        }
        task.cancel()
        #expect(await task.value == nil)
    }

    @Test("the PDF is kept outside the library under the space's name, and replaced by the next one")
    func pasteCache() throws {
        let library = try TempLibrary(copyFixture: false)
        let cache = PasteCache(support: library.support)
        let first = try cache.write(Data("one".utf8), id: "space-refs", title: "My references", extension: "pdf")
        #expect(first.lastPathComponent == "My references.pdf")
        #expect(first.path.hasPrefix(library.support.path))
        let second = try cache.write(Data("two".utf8), id: "space-refs", title: "New name", extension: "pdf")
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(try Data(contentsOf: second) == Data("two".utf8))
        let emoji = try cache.write(Data("three".utf8), id: "space-b", title: "///", extension: "pdf")
        #expect(emoji.lastPathComponent == "Space.pdf")
    }
}
