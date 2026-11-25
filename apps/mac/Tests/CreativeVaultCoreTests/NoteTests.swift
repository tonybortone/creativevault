import AppKit
import Foundation
import Testing
@testable import CreativeVaultCore

/// Notes written in the app: the kind, note.md through the store, the Markdown and the styles of
/// the editor, search, Copy for AI, the card and the licence.
@Suite("Notes: the kind")
struct NoteKindTests {
    @Test("note is a kind of its own, never sent by the extension")
    func kind() {
        #expect(SaveKind(rawValue: "note") == .note)
        #expect(SaveKind.note.rawValue == "note")
        #expect(SaveKind.note.displayName == "Note")
        #expect(SaveKind.allCases.last == .note)
        #expect(!SaveKind.hostWritable.contains(.note))
        #expect(!SaveKind.hostWritable.contains(.board))
        #expect(!SaveKind.note.isContent)
        #expect(KindFilter.notes.title == "Notes")
        #expect(KindFilter.notes.matches(.note))
        #expect(!KindFilter.prompts.matches(.note))
        #expect(KindFilter.allCases.contains(.notes))
        #expect(SaveSort.kindRank(.note) < SaveSort.kindRank(.link), "notes sort with the kinds that have a chip")
    }

    @Test("note.md is its text: the name for a write, and where a reader looks")
    func textFile() throws {
        let save = Save(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", kind: .note, title: "Ideas", source: .init(url: "file:note", domain: "This Mac"), space: "inspiration", createdAt: Sample.date)
        #expect(TextFiles.path(for: save) == "note.md")
        #expect(TextFiles.locate(save: save, exists: { $0 == "note.md" }, codeFiles: { [] }) == "note.md")
    }

    @Test("editedAt is read and written back, and an older save without it still decodes")
    func editedAt() throws {
        var save = Save(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", kind: .note, title: "Ideas", source: .init(url: "file:note", domain: "This Mac"), space: "inspiration", createdAt: Sample.date)
        save.editedAt = Sample.date.addingTimeInterval(3600)
        let data = try JSONEncoder().encode(save)
        let object = try Sample.jsonObject(data)
        #expect(object["editedAt"] as? String == "2026-11-13T11:00:00.000Z")
        #expect(try JSONDecoder().decode(Save.self, from: data).editedAt == save.editedAt)
        #expect(try JSONDecoder().decode(Save.self, from: try JSONEncoder().encode(Sample.save())).editedAt == nil)
    }

    @Test("the host refuses a note and never lists it")
    func host() throws {
        let library = try TempLibrary()
        let host = library.host()
        let ping = try Sample.jsonObject(host.handle(Sample.request(["type": "ping"])))
        #expect((ping["kinds"] as? [String])?.contains("note") == false)
        var save = Sample.save(kind: .note, title: "Ideas")
        save.source = .init(url: "file:note", domain: "This Mac")
        let reply = try Sample.jsonObject(host.handle(Sample.request(["type": "save", "save": Sample.saveObject(save), "files": ["text": "# Ideas"]])))
        #expect(reply["ok"] as? Bool == false)
        let error = reply["error"] as? [String: Any]
        #expect(error?["code"] as? String == "bad_request")
        #expect(error?["message"] as? String == "Notes are written in the CreativeVault app.")
    }
}

@Suite("Notes: in the library folder")
struct NoteStoreTests {
    let library: TempLibrary
    let store: LibraryStore

    init() throws {
        library = try TempLibrary()
        store = library.store()
    }

    func text(_ item: SavedItem) throws -> String {
        try String(contentsOf: item.folderURL.appendingPathComponent("note.md"), encoding: .utf8)
    }

    @Test("a new note is an empty note.md and a save.json in the space or folder on screen")
    func create() throws {
        let created = Date(timeIntervalSince1970: 1_794_600_000)
        let note = try store.createNote(inSpace: "inspiration", now: created)
        #expect(note.kind == .note)
        #expect(note.title == "New note")
        #expect(note.save.files?.text == "note.md")
        #expect(note.save.source.url == "file:note")
        #expect(note.save.source.domain == LibraryStore.localDomain)
        #expect(note.save.editedAt == created)
        #expect(try text(note) == "")
        #expect(note.textURL?.lastPathComponent == "note.md")
        let loaded = try #require(store.load().items.first { $0.id == note.id })
        #expect(loaded.kind == .note)

        _ = try store.createFolder(named: "Ideas", inSpace: "inspiration")
        let inFolder = try store.createNote(inSpace: "inspiration", subfolder: "ideas", now: created)
        #expect(inFolder.subfolder == "ideas")
        #expect(store.load().items(in: .folder(space: "inspiration", name: "ideas")).map(\.id) == [inFolder.id])
    }

    @Test("typing writes note.md, the first line becomes the title and editedAt moves on")
    func update() throws {
        let note = try store.createNote(inSpace: "inspiration", now: Sample.date)
        let later = Sample.date.addingTimeInterval(120)
        let markdown = "# Shopping list\n- [ ] milk\n- [x] bread\n"
        let updated = try store.updateNote(note, markdown: markdown, expected: store.textModificationDate(note), now: later)
        #expect(try text(updated) == markdown)
        #expect(updated.title == "Shopping list")
        #expect(updated.save.editedAt == later)
        #expect(updated.createdAt == Sample.date)
        let loaded = try #require(store.load().items.first { $0.id == note.id })
        #expect(loaded.title == "Shopping list")
        #expect(store.readSaveText(loaded) == markdown)
        // Emptied again: the title says what it is.
        let empty = try store.updateNote(updated, markdown: "", expected: nil, now: later.addingTimeInterval(1))
        #expect(empty.title == "New note")
        #expect(try text(empty) == "")
    }

    @Test("CR LF becomes LF and a very long first line is cut to a title of 200 characters")
    func lineEndsAndLongTitle() throws {
        let note = try store.createNote(inSpace: "inspiration", now: Sample.date)
        let long = String(repeating: "word ", count: 80)
        let updated = try store.updateNote(note, markdown: "\(long)\r\nsecond\r\n", expected: nil, now: Sample.date)
        #expect(try text(updated) == "\(long)\nsecond\n")
        #expect(updated.title.count <= 200)
        #expect(updated.title.hasPrefix("word word"))
    }

    @Test("a write goes through a coordinator and leaves no staging file in the save", .timeLimit(.minutes(1)))
    func coordinated() async throws {
        let synced = library.store(location: LibraryLocation(kind: .iCloudDrive))
        let note = try synced.createNote(inSpace: "inspiration", now: Sample.date)
        let presenter = FolderPresenter(note.folderURL)
        defer { presenter.stop() }
        _ = try synced.updateNote(note, markdown: "# Heard\n", expected: nil, now: Sample.date)
        #expect(await SyncSupport.wait { presenter.notes.contains { $0.contains("note.md") } }, "heard: \(presenter.notes)")
        let names = try FileManager.default.contentsOfDirectory(atPath: note.folderURL.path).sorted()
        #expect(names == ["note.md", "save.json"])
    }

    @Test("changed on another Mac while typing: the newest edit wins and the older one goes to the Trash")
    func changedElsewhere() throws {
        let note = try store.createNote(inSpace: "inspiration", now: Sample.date)
        let first = try store.updateNote(note, markdown: "# Plan\nfrom this Mac\n", expected: nil, now: Sample.date)
        let expected = store.textModificationDate(first)
        // The other Mac's edit lands through iCloud.
        let file = first.folderURL.appendingPathComponent("note.md")
        try Data("# Plan\nfrom the other Mac\n".utf8).write(to: file)
        try SyncSupport.setDate(file, Date().addingTimeInterval(5))

        let mine = try store.updateNote(first, markdown: "# Plan\nfrom this Mac, typed later\n", expected: expected, now: Sample.date.addingTimeInterval(60))
        #expect(try text(mine) == "# Plan\nfrom this Mac, typed later\n")
        let trashed = SyncSupport.trashNames(library)
        #expect(trashed.count == 1)
        let older = try #require(trashed.first)
        #expect(older.hasPrefix("note (older).md"))
        #expect(try String(contentsOf: library.trash.appendingPathComponent(older), encoding: .utf8) == "# Plan\nfrom the other Mac\n")
    }

    @Test("a conflict copy of note.md from two Macs follows the existing rules: the newer one wins")
    func conflictCopy() throws {
        let probe = FakeCloudProbe()
        let synced = library.store(location: LibraryLocation(kind: .iCloudDrive), probe: probe)
        let note = try synced.createNote(inSpace: "inspiration", now: Sample.date)
        let file = try #require(try synced.updateNote(note, markdown: "# Trip\nolder\n", expected: nil, now: Sample.date).textURL)
        let now = Date()
        try SyncSupport.setDate(file, now.addingTimeInterval(-600))
        let copy = note.folderURL.appendingPathComponent("note 2.md")
        try Data("# Trip\nnewer, from the other Mac\n".utf8).write(to: copy)
        try SyncSupport.setDate(copy, now)

        let report = SyncRepair(store: synced, probe: probe, versions: FakeConflictVersions()).run(synced.load())
        #expect(report.promoted == 1)
        #expect(try String(contentsOf: file, encoding: .utf8) == "# Trip\nnewer, from the other Mac\n")
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(SyncSupport.trashNames(library).contains { $0.hasPrefix("note (older).md") })
    }

    @Test("a note moves, duplicates and goes to the Trash like any save")
    func organise() throws {
        let note = try store.updateNote(try store.createNote(inSpace: "inspiration", now: Sample.date), markdown: "# Moving\n", expected: nil, now: Sample.date)
        let moved = try store.move(note, toSpace: "clients")
        #expect(moved.spaceFolder == "clients")
        #expect(store.readSaveText(moved) == "# Moving\n")
        let copy = try store.duplicate(moved)
        #expect(copy.kind == .note)
        #expect(store.readSaveText(copy) == "# Moving\n")
        let trashed = try #require(try store.trash(moved))
        #expect(!store.load().items.contains { $0.id == moved.id })
        _ = try store.restore(trashed: trashed, to: moved.folderURL)
        #expect(store.load().items.contains { $0.id == moved.id })
    }

    @Test("notes are not counted as saves, also once the trial has ended")
    func licence() throws {
        let licence = library.licence
        _ = try licence.mutate { $0.savesMade = Licence.freeSaves }
        #expect(licence.status(of: licence.load()) == .trialEnded)
        let writes = CountedWrites(store: store, licence: licence)
        let note = try writes.createNote(inSpace: "inspiration", now: Sample.date)
        #expect(note.kind == .note)
        let copy = try writes.duplicate(note)
        #expect(copy.kind == .note)
        #expect(licence.load().savesMade == Licence.freeSaves)
        // Any other save still needs a free save.
        #expect(throws: LicenceError.trialEnded) { try writes.write(Sample.save(title: "Blocked")) }
    }

    @Test("Recent counts a note edited this week, even one made long ago")
    func recent() throws {
        let made = Date().addingTimeInterval(-30 * 24 * 3600)
        let note = try store.updateNote(try store.createNote(inSpace: "inspiration", now: made), markdown: "# Old idea\n", expected: nil, now: Date())
        #expect(store.load().items(in: .recent).contains { $0.id == note.id })
        #expect(note.lastChanged > note.createdAt)
    }

    @Test("notes have their own pile in Stack")
    func pile() throws {
        let note = try store.createNote(inSpace: "inspiration", now: Date())
        let piles = SitePile.group(store.load().items)
        let notes = try #require(piles.first { $0.isNotes })
        #expect(notes.items.map(\.id) == [note.id])
        #expect(notes.title == "Notes")
        #expect(SitePile.filter(store.load().items, pile: notes.id).map(\.id) == [note.id])
        #expect(piles.filter { !$0.isNotes }.allSatisfy { !$0.items.contains { $0.kind == .note } })
    }
}

@Suite("Notes: Markdown")
struct NoteMarkdownTests {
    typealias Block = NoteBlock

    /// Every style the editor has, in one document.
    static let everything = NoteDocument(blocks: [
        Block(.title, text: "Trip to Lisbon"),
        Block(.heading, text: "Plan"),
        Block(.subheading, text: "Day one"),
        Block(.body, runs: [
            NoteRun("Plain, "), NoteRun("bold", bold: true), NoteRun(", "), NoteRun("italic", italic: true), NoteRun(", "),
            NoteRun("underlined", underline: true), NoteRun(", "), NoteRun("struck", strikethrough: true), NoteRun(" and "),
            NoteRun("all of them", bold: true, italic: true, underline: true, strikethrough: true), NoteRun("."),
        ]),
        Block(.body, runs: [NoteRun("A "), NoteRun("link", link: "https://example.com/a?b=1"), NoteRun(" and a "), NoteRun("bold link", bold: true, link: "https://example.com/b")]),
        Block(.body, text: ""),
        Block(.body, list: .bulleted, text: "Bulleted"),
        Block(.body, list: .bulleted, indent: 1, text: "Inside it"),
        Block(.body, list: .dashed, text: "Dashed"),
        Block(.body, list: .numbered, text: "First"),
        Block(.body, list: .numbered, text: "Second"),
        Block(.body, list: .checklist(checked: false), text: "Pack"),
        Block(.body, list: .checklist(checked: true), runs: [NoteRun("Book "), NoteRun("flights", bold: true)]),
        Block(.monospaced, text: "let total = 3 * 4"),
        Block(.monospaced, text: "  indented `code`"),
        Block(.body, text: "Symbols * _ ~ [ ] < > ` \\ stay as typed"),
        Block(.body, text: "# not a heading"),
        Block(.body, text: "- not a list"),
        Block(.body, text: "2026. not a number"),
        Block(.body, text: "snake_case_name"),
    ])

    @Test("every style survives a round trip through Markdown")
    func roundTrip() {
        let markdown = NoteMarkdown.render(Self.everything)
        #expect(NoteMarkdown.parse(markdown) == Self.everything)
        #expect(NoteMarkdown.render(NoteMarkdown.parse(markdown)) == markdown)
    }

    @Test("the Markdown is the plain kind other apps read")
    func written() {
        let markdown = NoteMarkdown.render(Self.everything)
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(lines[0] == "# Trip to Lisbon")
        #expect(lines[1] == "## Plan")
        #expect(lines[2] == "### Day one")
        #expect(lines[3] == "Plain, **bold**, *italic*, <u>underlined</u>, ~~struck~~ and ***~~<u>all of them</u>~~***.")
        #expect(lines[4] == "A [link](https://example.com/a?b=1) and a [**bold link**](https://example.com/b)")
        #expect(lines[5] == "")
        #expect(lines[6] == "* Bulleted")
        #expect(lines[7] == "\t* Inside it")
        #expect(lines[8] == "- Dashed")
        #expect(lines[9] == "1. First")
        #expect(lines[10] == "2. Second")
        #expect(lines[11] == "- [ ] Pack")
        #expect(lines[12] == "- [x] Book **flights**")
        #expect(lines[13] == "```")
        #expect(lines[14] == "let total = 3 * 4")
        #expect(lines[15] == "  indented `code`")
        #expect(lines[16] == "```")
        #expect(lines[18] == "\\# not a heading")
        #expect(lines[19] == "\\- not a list")
        #expect(lines[20] == "2026\\. not a number")
        #expect(lines[21] == "snake_case_name")
        #expect(markdown.hasSuffix("snake_case_name\n"))
    }

    @Test("styles from Markdown written by hand or in another app")
    func readsCommonMarkdown() {
        let doc = NoteMarkdown.parse("Title\n#### Deep heading\n+ plus item\n  * two spaces in\n3) third\n- [X] done\n__bold__ and _italic_\n<https://a.com>\n~~~\ntilde fence\n~~~\n")
        #expect(doc.blocks[0] == Block(.body, text: "Title"))
        #expect(doc.blocks[1] == Block(.subheading, text: "Deep heading"))
        #expect(doc.blocks[2] == Block(.body, list: .bulleted, text: "plus item"))
        #expect(doc.blocks[3] == Block(.body, list: .bulleted, indent: 1, text: "two spaces in"))
        #expect(doc.blocks[4] == Block(.body, list: .numbered, text: "third"))
        #expect(doc.blocks[5] == Block(.body, list: .checklist(checked: true), text: "done"))
        #expect(doc.blocks[6] == Block(.body, runs: [NoteRun("bold", bold: true), NoteRun(" and "), NoteRun("italic", italic: true)]))
        #expect(doc.blocks[7] == Block(.body, runs: [NoteRun("https://a.com", link: "https://a.com")]))
        #expect(doc.blocks[8] == Block(.monospaced, text: "tilde fence"))
        #expect(doc.blocks.count == 9)
    }

    @Test("a marker with no closer stays as typed")
    func unmatched() {
        #expect(NoteMarkdown.parse("2 * 3 = 6\n").blocks == [Block(.body, text: "2 * 3 = 6")])
        #expect(NoteMarkdown.parse("[not a link\n").blocks == [Block(.body, text: "[not a link")])
        #expect(NoteMarkdown.parse("a <u>open\n").blocks == [Block(.body, text: "a <u>open")])
    }

    @Test("empty items, an empty title and an empty note")
    func empties() {
        let doc = NoteDocument(blocks: [Block(.title, text: ""), Block(.body, list: .checklist(checked: false), text: ""), Block(.body, list: .dashed, text: ""), Block(.body, text: "")])
        #expect(NoteMarkdown.render(doc) == "#\n- [ ]\n-\n\n")
        #expect(NoteMarkdown.parse(NoteMarkdown.render(doc)) == doc)
        #expect(NoteMarkdown.parse("").blocks.isEmpty)
        #expect(NoteMarkdown.render(NoteDocument(blocks: [])) == "")
    }

    @Test("a fence inside monospaced text gets a longer fence")
    func fenceInCode() {
        let doc = NoteDocument(blocks: [Block(.monospaced, text: "```"), Block(.monospaced, text: "inside")])
        let markdown = NoteMarkdown.render(doc)
        #expect(markdown.hasPrefix("````\n"))
        #expect(NoteMarkdown.parse(markdown) == doc)
    }

    @Test("numbers count again after something else, and per indent")
    func numbering() {
        let doc = NoteDocument(blocks: [
            Block(.body, list: .numbered, text: "a"), Block(.body, list: .numbered, indent: 1, text: "a.1"),
            Block(.body, list: .numbered, indent: 1, text: "a.2"), Block(.body, list: .numbered, text: "b"),
            Block(.body, text: "break"), Block(.body, list: .numbered, text: "c"),
        ])
        #expect(doc.numbers == [1, 1, 2, 2, nil, 1])
        #expect(NoteMarkdown.render(doc) == "1. a\n\t1. a.1\n\t2. a.2\n2. b\nbreak\n1. c\n")
    }

    @Test("the title is the first line with words in it, without Markdown")
    func title() {
        #expect(NoteMarkdown.title(of: "\n\n# **Big** idea\nmore") == "Big idea")
        #expect(NoteMarkdown.title(of: "- [ ] milk\n") == "milk")
        #expect(NoteMarkdown.title(of: "") == "New note")
        #expect(NoteMarkdown.title(of: "   \n#\n") == "New note")
    }

    @Test("plain text for search, and the first lines for a card")
    func plainAndExcerpt() {
        let markdown = "# Shopping\n- [ ] **milk**\n- [x] bread\n\n1. eggs\n* jam\n- tea\nsee [the shop](https://shop.example)\n"
        #expect(NoteMarkdown.plainText(markdown) == "Shopping\nmilk\nbread\n\neggs\njam\ntea\nsee the shop")
        let lines = NoteMarkdown.excerpt(markdown, lines: 4)
        #expect(lines.map(\.text) == ["milk", "bread", "eggs", "jam"])
        #expect(lines.map(\.marker) == [.checkbox(checked: false), .checkbox(checked: true), .number(1), .bullet])
        #expect(NoteMarkdown.excerpt("# Only a title\n", lines: 4).isEmpty)
    }
}

@Suite("Notes: the editor's text")
struct NoteTextTests {
    @Test("every style survives the editor: Markdown, attributed text and back")
    func roundTrip() {
        let doc = NoteMarkdownTests.everything
        let text = NoteText.attributed(doc)
        #expect(text.string.components(separatedBy: "\n").count == doc.blocks.count)
        #expect(NoteText.document(from: text) == doc)
        #expect(NoteMarkdown.render(NoteText.document(from: text)) == NoteMarkdown.render(doc))
    }

    @Test("fonts follow the style: SF Pro sizes, bold and italic, SF Mono for monospaced")
    func fonts() throws {
        let typography = NoteText.Typography.standard
        let text = NoteText.attributed(NoteDocument(blocks: [
            NoteBlock(.title, text: "T"), NoteBlock(.body, runs: [NoteRun("b", bold: true), NoteRun("i", italic: true)]), NoteBlock(.monospaced, text: "m"),
        ]))
        let title = try #require(text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(title.pointSize == typography.title)
        #expect(title.fontDescriptor.symbolicTraits.contains(.bold))
        let bold = try #require(text.attribute(.font, at: 2, effectiveRange: nil) as? NSFont)
        #expect(bold.fontDescriptor.symbolicTraits.contains(.bold))
        #expect(bold.pointSize == typography.body)
        let italic = try #require(text.attribute(.font, at: 3, effectiveRange: nil) as? NSFont)
        #expect(italic.fontDescriptor.symbolicTraits.contains(.italic))
        let mono = try #require(text.attribute(.font, at: 5, effectiveRange: nil) as? NSFont)
        #expect(mono.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    @Test("a style, a list and a checkbox change whole paragraphs; bold changes the selection")
    func edits() {
        let storage = NSMutableAttributedString(attributedString: NoteText.attributed(NoteDocument(blocks: [
            NoteBlock(.title, text: "Groceries"), NoteBlock(.body, text: "milk"), NoteBlock(.body, text: "bread"),
        ])))
        let second = (storage.string as NSString).range(of: "milk")
        let third = (storage.string as NSString).range(of: "bread")
        NoteText.setList(.checklist(checked: false), in: storage, range: NSRange(location: second.location, length: third.upperBound - second.location))
        #expect(NoteText.document(from: storage).blocks.map(\.list) == [nil, .checklist(checked: false), .checklist(checked: false)])
        NoteText.toggleChecked(in: storage, at: third.location)
        #expect(NoteText.document(from: storage).blocks[2].list == .checklist(checked: true))
        // The same list again takes it away.
        NoteText.setList(.checklist(checked: false), in: storage, range: second)
        #expect(NoteText.document(from: storage).blocks[1].list == nil)
        NoteText.setStyle(.heading, in: storage, range: NSRange(location: second.location + 1, length: 0))
        #expect(NoteText.document(from: storage).blocks[1].style == .heading)
        NoteText.toggle(.bold, in: storage, range: NSRange(location: third.location, length: 2))
        #expect(NoteText.document(from: storage).blocks[2].runs == [NoteRun("br", bold: true), NoteRun("ead")])
        NoteText.toggle(.bold, in: storage, range: NSRange(location: third.location, length: 2))
        #expect(NoteText.document(from: storage).blocks[2].runs == [NoteRun("bread")])
        NoteText.setLink("https://example.com", in: storage, range: third)
        #expect(NoteText.document(from: storage).blocks[2].runs == [NoteRun("bread", link: "https://example.com")])
        NoteText.setIndent(by: 1, in: storage, range: third)
        #expect(NoteText.document(from: storage).blocks[2].indent == 1)
    }

    @Test("a paragraph typed or pasted without styles takes the style of where it starts")
    func normalise() {
        let storage = NSMutableAttributedString(attributedString: NoteText.attributed(NoteDocument(blocks: [NoteBlock(.body, list: .dashed, text: "one")])))
        // Typed at the end with the paragraph's own attributes, then a plain line pasted after it.
        storage.append(NSAttributedString(string: "\nplain"))
        NoteText.normalise(storage, range: NSRange(location: 0, length: storage.length))
        let doc = NoteText.document(from: storage)
        #expect(doc.blocks.count == 2)
        #expect(doc.blocks[0].list == .dashed)
        #expect(doc.blocks[1] == NoteBlock(.body, text: "plain"))
    }
}

@Suite("Notes: search, Copy for AI and the card")
struct NoteFindingTests {
    @Test("search finds a note by the words in it")
    func search() throws {
        let library = try TempLibrary()
        let store = library.store()
        let note = try store.updateNote(try store.createNote(inSpace: "inspiration", now: Sample.date), markdown: "# Lisbon\n- [ ] book the **tram** tour\n", expected: nil, now: Sample.date)
        let cache = BodyTextCache()
        let index = SearchIndex(snapshot: store.load(), bodyText: { cache.body(for: $0, store: store) })
        let hit = try #require(index.search("tram").first)
        #expect(hit.item.id == note.id)
        #expect(hit.reason == .note)
        #expect(index.search("lisbon").first?.item.id == note.id)
        #expect(index.search("note", kind: .notes).map(\.item.id) == [note.id])
    }

    @Test("Copy for AI gives the Markdown of the note, secrets masked")
    func copyForAI() throws {
        var save = Save(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", kind: .note, title: "Keys", source: .init(url: "file:note", domain: "This Mac"), space: "inspiration", createdAt: Sample.date)
        save.files = .init(text: "note.md")
        let input = CopyForAI.Input(save: save, text: "# Keys\n- [x] rotate sk-test-not-a-real-key-0000000000\n")
        let settings = CopyForAISettings()
        #expect(CopyForAI.markdown(input, settings: settings) == "# Keys\n- [x] rotate [secret removed]")
        #expect(CopyForAI.markdown(CopyForAI.Input(save: save, text: ""), settings: settings) == "## Keys (note)")
        let json = try Sample.jsonObject(Data(CopyForAI.json(input, settings: settings).utf8))
        #expect(json["kind"] as? String == "note")
        #expect((json["text"] as? String)?.contains("[secret removed]") == true)
        #expect(CopyForAI.summary(input, settings: settings, attached: false) == "Copied for AI: the note")
    }

    @Test("a note's card is a square, and every other card keeps its picture shape")
    func cardShape() {
        #expect(CardShape.of(.note) == .square)
        #expect(CardShape.of(.note).aspectRatio == 1)
        #expect(CardShape.of(.section) == .picture)
        #expect(CardShape.of(.prompt) == .picture)
        // A square shows more lines as the card grows.
        #expect(CardShape.noteExcerptLines(for: .small) < CardShape.noteExcerptLines(for: .large))
        #expect(CardShape.noteExcerptLines(for: .medium) >= 3)
    }
}

/// The editor itself, as typing drives it: no window needed.
@MainActor
@Suite("Notes: typing in the editor")
struct NoteTextViewTests {
    /// The undo manager a window would give the text view.
    final class Undo: NSObject, NSTextViewDelegate {
        let manager = UndoManager()
        func undoManager(for view: NSTextView) -> UndoManager? { manager }
    }

    let undo = Undo()

    func editor(_ markdown: String = "") -> NoteTextView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(containerSize: NSSize(width: 480, height: 100_000))
        layout.addTextContainer(container)
        let view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 600), textContainer: container)
        view.isEditable = true
        view.isRichText = true
        view.allowsUndo = true
        view.load(markdown: markdown)
        return view
    }

    func type(_ view: NoteTextView, _ text: String) {
        for character in text {
            if character == "\n" { view.insertNewline(nil) } else { view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        }
    }

    func caretAtEnd(_ view: NoteTextView) {
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
    }

    @Test("a new note starts with its title, and Return after it goes on in body text")
    func titleFirst() {
        let view = editor()
        type(view, "Groceries\nmilk")
        #expect(view.markdown == "# Groceries\nmilk\n")
    }

    @Test("Return in a checklist makes an unticked item; Return on an empty item ends the list")
    func checklistReturn() {
        let view = editor("# Pack\n- [x] passport\n")
        caretAtEnd(view)
        // The caret sits after "passport", on the line break that ends the file.
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        type(view, "\ncharger\n\nafter")
        #expect(view.markdown == "# Pack\n- [x] passport\n- [ ] charger\nafter\n")
    }

    @Test("- , * , 1.  and [] at the start of a line make a list, as in Notes")
    func autoLists() {
        let view = editor()
        type(view, "List\n- dash\n\n* bullet\n\n1. one\ntwo\n\n[] box")
        #expect(view.markdown == "# List\n- dash\n* bullet\n1. one\n2. two\n- [ ] box\n")
    }

    @Test("Tab moves a list item in, Shift Tab and Backspace at its start move it out")
    func indenting() {
        let view = editor("* top\n* inner\n")
        let inner = (view.string as NSString).range(of: "inner")
        view.setSelectedRange(NSRange(location: inner.location, length: 0))
        view.insertTab(nil)
        #expect(view.markdown == "* top\n\t* inner\n")
        view.deleteBackward(nil)
        #expect(view.markdown == "* top\n* inner\n")
        view.deleteBackward(nil)
        #expect(view.markdown == "* top\ninner\n")
    }

    @Test("a click on a checkbox, and Mark as Checked, tick and untick it, with undo")
    func ticking() {
        let view = editor("- [ ] milk\n- [ ] bread\n")
        view.delegate = undo
        undo.manager.groupsByEvent = false
        let bread = (view.string as NSString).range(of: "bread")
        undo.manager.beginUndoGrouping()
        view.toggleCheckbox(at: bread.location)
        undo.manager.endUndoGrouping()
        #expect(view.markdown == "- [ ] milk\n- [x] bread\n")
        view.setSelectedRange(NSRange(location: 1, length: 0))
        undo.manager.beginUndoGrouping()
        view.perform(.toggleChecked)
        undo.manager.endUndoGrouping()
        #expect(view.markdown == "- [x] milk\n- [x] bread\n")
        undo.manager.undo()
        #expect(view.markdown == "- [ ] milk\n- [x] bread\n")
    }

    @Test("bold with nothing selected applies to what is typed next; with a selection, to it")
    func boldTyping() {
        let view = editor("Plain\n")
        view.setSelectedRange(NSRange(location: 5, length: 0))
        view.perform(.inline(.bold))
        type(view, " strong")
        view.perform(.inline(.bold))
        type(view, " plain")
        #expect(view.markdown == "Plain **strong** plain\n")
        view.setSelectedRange(NSRange(location: 0, length: 5))
        view.perform(.inline(.italic))
        #expect(view.markdown == "*Plain* **strong** plain\n")
    }

    @Test("a style from the bar changes the line at the caret, and typing at its start keeps it")
    func styleAtCaret() {
        let view = editor("Title line\nbody line\n")
        view.setSelectedRange(NSRange(location: 2, length: 0))
        view.perform(.style(.heading))
        #expect(view.markdown == "## Title line\nbody line\n")
        let body = (view.string as NSString).range(of: "body")
        view.setSelectedRange(NSRange(location: body.location, length: 0))
        type(view, "the ")
        #expect(view.markdown == "## Title line\nthe body line\n")
        view.setSelectedRange(NSRange(location: body.location, length: 0))
        view.perform(.style(.monospaced))
        #expect(view.markdown == "## Title line\n```\nthe body line\n```\n")
    }

    @Test("what the format bar shows follows the caret")
    func formatState() {
        let view = editor("# Head\n- [x] **done**\n")
        var state = NoteFormatState()
        view.onFormatChange = { state = $0 }
        view.setSelectedRange(NSRange(location: 1, length: 0))
        #expect(state.style == .title)
        let done = (view.string as NSString).range(of: "done")
        view.setSelectedRange(done)
        #expect(state.list == .checklist(checked: true))
        #expect(state.bold)
    }

    @Test("lines inserted in one go, as a plain paste does, stay in the list they land in")
    func insertedLines() {
        let view = editor("- [ ] one\n")
        caretAtEnd(view)
        view.setSelectedRange(NSRange(location: 9, length: 0))
        view.insertText("\ntwo\nthree", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.markdown == "- [ ] one\n- [ ] two\n- [ ] three\n")
    }
}
