import AppKit
import Foundation
import Testing
@testable import CreativeVaultCore

/// Notes after the review: nothing typed is lost or written to the wrong place, formatting
/// survives cut, paste and drag, and the editor keeps its own undo.
@Suite("Notes: nothing is lost")
struct NoteSafetyStoreTests {
    let library: TempLibrary
    let store: LibraryStore

    init() throws {
        library = try TempLibrary()
        store = library.store()
    }

    func noteFile(_ item: SavedItem) -> URL { item.folderURL.appendingPathComponent("note.md") }

    @Test("a note.md over the limit, written in another app, is never opened for editing")
    func tooLongOnDisk() throws {
        let note = try store.createNote(inSpace: "inspiration", now: Sample.date)
        #expect(!store.noteIsTooLong(note))
        let big = String(repeating: "a paragraph written in Obsidian\n", count: 40_000)
        #expect(big.utf8.count > TextFiles.limit(for: .note))
        try Data(big.utf8).write(to: noteFile(note))
        #expect(store.noteIsTooLong(note))
        // And typing can never make one: the write is refused and the file stays whole.
        #expect(throws: LibraryError.self) { try store.updateNote(note, markdown: big + "more", expected: nil) }
        #expect(try String(contentsOf: noteFile(note), encoding: .utf8) == big)
    }

    @Test("text that could not be saved is kept in the Trash under the note's title")
    func keepUnsaved() throws {
        let name = try store.keepUnsavedNote(markdown: "# Meeting: Monday/Tuesday\nlong text\n")
        #expect(name.hasPrefix("Meeting Monday Tuesday (not saved)"))
        #expect(name.contains(".md"))
        let trashed = try #require(SyncSupport.trashNames(library).first)
        #expect(try String(contentsOf: library.trash.appendingPathComponent(trashed), encoding: .utf8) == "# Meeting: Monday/Tuesday\nlong text\n")
    }

    @Test("typing after Move To writes the note where it is now, never its old folder")
    func afterMove() throws {
        let note = try store.updateNote(try store.createNote(inSpace: "inspiration", now: Sample.date), markdown: "# Moving\n", expected: nil, now: Sample.date)
        let moved = try store.move(note, toSpace: "clients")
        // The editor still holds the old place.
        let written = try store.updateNote(note, markdown: "# Moving\ntyped after\n", expected: store.textModificationDate(moved))
        #expect(written.folderURL.standardizedFileURL == moved.folderURL.standardizedFileURL)
        #expect(written.spaceFolder == "clients")
        #expect(!FileManager.default.fileExists(atPath: note.folderURL.path))
        #expect(try String(contentsOf: noteFile(moved), encoding: .utf8) == "# Moving\ntyped after\n")
        #expect(store.load().items.filter { $0.id == note.id }.map(\.spaceFolder) == ["clients"])
        #expect(SyncSupport.trashNames(library).isEmpty)
    }

    @Test("typing after its folder was renamed writes the note in the renamed folder")
    func afterFolderRename() throws {
        _ = try store.createFolder(named: "Ideas", inSpace: "inspiration")
        let note = try store.createNote(inSpace: "inspiration", subfolder: "ideas", now: Sample.date)
        let renamed = try store.renameFolder("ideas", inSpace: "inspiration", to: "Later")
        let written = try store.updateNote(note, markdown: "# Renamed\n", expected: nil)
        #expect(written.subfolder == renamed)
        #expect(!FileManager.default.fileExists(atPath: note.folderURL.deletingLastPathComponent().path))
        #expect(store.load().items.filter { $0.id == note.id }.count == 1)
    }

    @Test("a save after Move to Trash is refused and the old folder is not made again")
    func afterTrash() throws {
        let note = try store.updateNote(try store.createNote(inSpace: "inspiration", now: Sample.date), markdown: "# Gone\n", expected: nil, now: Sample.date)
        let trashed = try #require(try store.trash(note))
        #expect(throws: LibraryError.notFound("Gone")) { try store.updateNote(note, markdown: "# Gone\nlate\n", expected: nil) }
        #expect(!FileManager.default.fileExists(atPath: note.folderURL.path))
        // So Undo can still put it back.
        _ = try store.restore(trashed: trashed, to: note.folderURL)
        #expect(store.readSaveText(note) == "# Gone\n")
    }

    @Test("the other Mac's version goes to the Trash under that version's title, and the caller hears of it")
    func olderNamed() throws {
        let note = try store.updateNote(try store.createNote(inSpace: "inspiration", now: Sample.date), markdown: "# Plan\n", expected: nil, now: Sample.date)
        let expected = store.textModificationDate(note)
        try Data("# Plan for Lisbon\nfrom the other Mac\n".utf8).write(to: noteFile(note))
        try SyncSupport.setDate(noteFile(note), Date().addingTimeInterval(5))
        var heard: String?
        _ = try store.updateNote(note, markdown: "# Plan\nmine\n", expected: expected, keptOlder: { heard = $0 })
        let trashed = try #require(SyncSupport.trashNames(library).first)
        #expect(trashed.hasPrefix("Plan for Lisbon (older)"))
        #expect(heard == trashed)
    }

    @Test("a change on disk since the editor read the note is noticed before typing")
    func changedOnDisk() throws {
        let note = try store.updateNote(try store.createNote(inSpace: "inspiration", now: Sample.date), markdown: "# Mine\n", expected: nil, now: Sample.date)
        let read = store.textModificationDate(note)
        #expect(!store.noteChangedOnDisk(note, since: read))
        try Data("# Theirs\n".utf8).write(to: noteFile(note))
        try SyncSupport.setDate(noteFile(note), Date().addingTimeInterval(5))
        #expect(store.noteChangedOnDisk(note, since: read))
    }

    @Test("the edited date written is the one save.json reads back")
    func editedAtPrecision() throws {
        let note = try store.createNote(inSpace: "inspiration", now: Sample.date)
        let now = Date(timeIntervalSince1970: 1_794_600_000.123_456_7)
        let written = try store.updateNote(note, markdown: "# Exact\n", expected: nil, now: now)
        let loaded = try #require(store.load().items.first { $0.id == note.id })
        #expect(loaded.save.editedAt == written.save.editedAt)
        #expect(abs((written.save.editedAt ?? .distantPast).timeIntervalSince(now)) < 0.001)
    }

    @Test("when the note closes its folder takes the note's title, once")
    func folderFollowsTitle() throws {
        let note = try store.createNote(inSpace: "inspiration", now: Sample.date)
        #expect(note.folderURL.lastPathComponent.contains("new-note"))
        let typed = try store.updateNote(note, markdown: "# Shopping list\nmilk\n", expected: nil, now: Sample.date)
        let settled = try store.settleNoteFolder(typed)
        #expect(settled.folderURL.lastPathComponent.contains("shopping-list"))
        #expect(settled.folderURL.lastPathComponent.hasSuffix(note.id.uppercased()))
        #expect(!FileManager.default.fileExists(atPath: note.folderURL.path))
        #expect(store.readSaveText(settled) == "# Shopping list\nmilk\n")
        #expect(try store.settleNoteFolder(settled).folderURL == settled.folderURL)
        #expect(store.load().items.filter { $0.id == note.id }.count == 1)
        // A note with no words keeps the folder it has.
        let empty = try store.createNote(inSpace: "inspiration", now: Sample.date)
        #expect(try store.settleNoteFolder(empty).folderURL == empty.folderURL)
    }

    @Test("Duplicate on a note or a book needs no free save; on any other kind it does")
    func duplicateNeedsNoFreeSave() {
        #expect(!CountedWrites.countsAsSave(.note))
        #expect(!CountedWrites.countsAsSave(.book))
        for kind in SaveKind.allCases where kind != .note && kind != .book { #expect(CountedWrites.countsAsSave(kind)) }
    }

    @Test("search finds a word at the end of a long note")
    func searchLongNote() throws {
        let filler = String(repeating: "minutes of the weekly meeting\n", count: 4_000)
        #expect(filler.utf8.count > 64 * 1024)
        let note = try store.updateNote(try store.createNote(inSpace: "inspiration", now: Sample.date), markdown: "# Meeting\n" + filler + "zanzibar\n", expected: nil)
        let cache = BodyTextCache(isLocal: { _ in true })
        #expect(cache.body(for: note, store: store)?.contains("zanzibar") == true)
    }
}

@Suite("Notes: Markdown edges")
struct NoteMarkdownEdgeTests {
    @Test("a monospaced line of a tab and backticks stays inside its block")
    func tabFence() {
        for line in ["\t```", "\t\t~~~", "    ```"] {
            let document = NoteDocument(blocks: [NoteBlock(.monospaced, text: "let a = 1"), NoteBlock(.monospaced, text: line), NoteBlock(.monospaced, text: "b"), NoteBlock(.body, text: "after")])
            #expect(NoteMarkdown.parse(NoteMarkdown.render(document)) == document, "\(line.debugDescription)")
        }
    }

    @Test("spaces and tabs at the start of a heading are kept")
    func headingIndent() {
        for style in [NoteBlock.Style.title, .heading, .subheading] {
            let document = NoteDocument(blocks: [NoteBlock(style, text: "  two spaces"), NoteBlock(style, text: "\ttab")])
            #expect(NoteMarkdown.parse(NoteMarkdown.render(document)) == document)
        }
        // A heading written by hand with one space reads as before.
        #expect(NoteMarkdown.parse("# Title\n").blocks == [NoteBlock(.title, text: "Title")])
    }
}

@MainActor @Suite("Notes: the editor keeps its formatting and its own undo")
struct NoteEditorSafetyTests {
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

    func pasteboard() -> NSPasteboard {
        let board = NSPasteboard(name: NSPasteboard.Name("cv-test-\(UUID().uuidString)"))
        board.clearContents()
        return board
    }

    func copy(_ view: NoteTextView, _ range: NSRange, to board: NSPasteboard) {
        view.setSelectedRange(range)
        #expect(view.writeSelection(to: board, types: view.writablePasteboardTypes))
    }

    @Test("cut and paste moves checklist items with their ticks, bold, italic and links")
    func cutAndPaste() {
        let view = editor("# Pack\n- [x] **passport** and *visa*\n- [ ] [tickets](https://example.com)\n- [ ] charger\n")
        let ns = view.string as NSString
        let first = ns.paragraphRange(for: ns.range(of: "passport"))
        let board = pasteboard()
        copy(view, first, to: board)
        #expect(board.types?.contains(NoteTextView.pasteboardType) == true)
        // Cut: the line goes (the test keeps off the general pasteboard), then ⌘V at the start of "charger".
        view.delete(nil)
        let charger = (view.string as NSString).range(of: "charger")
        view.setSelectedRange(NSRange(location: charger.location, length: 0))
        #expect(view.readSelection(from: board))
        #expect(view.markdown == "# Pack\n- [ ] [tickets](https://example.com)\n- [x] **passport** and *visa*\n- [ ] charger\n")
    }

    @Test("a dragged heading keeps its style where it lands")
    func dragHeading() {
        let view = editor("Body one\n## Heading\nbody two\n")
        let ns = view.string as NSString
        let heading = ns.paragraphRange(for: ns.range(of: "Heading"))
        let board = pasteboard()
        copy(view, heading, to: board)
        // A drop reads the pasteboard at the drop point, here the start of the note.
        view.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(view.readSelection(from: board, type: NoteTextView.pasteboardType))
        #expect(view.markdown == "## Heading\nBody one\n## Heading\nbody two\n")
    }

    @Test("part of a line pasted at the start of another keeps its bold and takes that line's style")
    func partialLine() {
        let view = editor("## A **bold** heading\nplain line\n")
        let ns = view.string as NSString
        let board = pasteboard()
        copy(view, ns.range(of: "bold"), to: board)
        let plain = (view.string as NSString).range(of: "plain")
        view.setSelectedRange(NSRange(location: plain.location, length: 0))
        #expect(view.readSelection(from: board))
        #expect(view.markdown == "## A **bold** heading\n**bold**plain line\n")
    }

    @Test("rich text from another app comes in plain, with no looks the note cannot keep")
    func richFromElsewhere() throws {
        let view = editor("Start\n")
        let board = pasteboard()
        let rich = NSAttributedString(string: "from Safari", attributes: [.backgroundColor: NSColor.red, .kern: 4, .font: NSFont.boldSystemFont(ofSize: 30)])
        let rtf = try rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        board.setData(rtf, forType: .rtf)
        board.setString("from Safari", forType: .string)
        view.setSelectedRange(NSRange(location: 5, length: 0))
        #expect(view.readSelection(from: board))
        #expect(view.markdown == "Startfrom Safari\n")
        let storage = try #require(view.textStorage)
        var foreign = false
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, _, _ in
            if attributes[.backgroundColor] != nil || attributes[.kern] != nil { foreign = true }
        }
        #expect(!foreign)
    }

    @Test("pasted Windows line ends become plain line breaks")
    func windowsLineEnds() {
        let view = editor("")
        let board = pasteboard()
        board.setString("one\r\ntwo\r\n", forType: .string)
        #expect(view.readSelection(from: board))
        #expect(!view.string.contains("\r"))
        #expect(view.markdown.hasPrefix("# one\ntwo\n"))
    }

    @Test("an edit that would take the note over its limit is refused; shortening always works")
    func limit() {
        let view = editor("# Short\n")
        view.textLimit = 64
        var refused = 0
        view.onRefuse = { refused += 1 }
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        view.insertText(String(repeating: "x", count: 100), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.markdown == "# Short\n")
        #expect(refused == 1)
        view.insertText("ok", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.markdown == "# Shortok\n")
        view.setSelectedRange(NSRange(location: 0, length: 2))
        view.delete(nil)
        #expect(refused == 1)
    }

    @Test("each note has its own undo, emptied when a note loads; the window's undo is left alone")
    func ownUndo() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        let view = editor("# One\n")
        window.contentView?.addSubview(view)
        let undo = try #require(view.undoManager)
        #expect(undo !== window.undoManager)
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        view.insertText("typed", replacementRange: NSRange(location: NSNotFound, length: 0))
        undo.endUndoGrouping()
        #expect(undo.canUndo)
        #expect(window.undoManager?.canUndo != true)
        view.load(markdown: "# Two\n")
        #expect(!undo.canUndo)
        view.removeFromSuperview()
    }

    @Test("a note opened in a window gets the keyboard at once")
    func focus() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        let view = editor("# Open me\n")
        view.focusWhenShown = true
        window.contentView?.addSubview(view)
        #expect(window.firstResponder === view)
        view.removeFromSuperview()
    }

    @Test("VoiceOver finds headings and checklist items with their state")
    func rotors() {
        let view = editor("# Trip\n- [x] passport\n- [ ] charger\n## Later\n")
        #expect(view.accessibilityEntries(.headings).map(\.label) == ["Title, Trip", "Heading, Later"])
        #expect(view.accessibilityEntries(.checklist).map(\.label) == ["Ticked, passport", "Not ticked, charger"])
        #expect(view.accessibilityCustomRotors().map(\.label) == ["Headings", "Checklist"])
    }
}

@Suite("Keys in a note while composing")
struct DetailKeysComposingTests {
    @Test("while an input method is composing, the arrows and Esc go to the text")
    func composing() {
        for key in [DetailKey.left, .right, .escape] {
            #expect(DetailKeys.action(for: key, focus: .text, editing: false, composing: true) == .passToText)
        }
        #expect(DetailKeys.action(for: .escape, focus: .text, editing: false, composing: false) == .closeDetail)
        #expect(DetailKeys.action(for: .left, focus: .none, editing: false, composing: true) == .previousSave)
    }
}
