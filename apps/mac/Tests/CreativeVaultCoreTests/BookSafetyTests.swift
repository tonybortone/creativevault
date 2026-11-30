import Foundation
import Testing
@testable import CreativeVaultCore

/// Books after the review: highlights are never written over from a file that is not on this
/// Mac or was cut short, every change starts from the file as it is now, two Macs' highlights
/// are merged, imports can be retried, big imports stay quick, and New Book picks the right
/// result.
@Suite("Books: highlights are never lost")
struct HighlightSafetyTests {
    let library: TempLibrary
    let probe = FakeCloudProbe()
    let store: LibraryStore

    init() throws {
        library = try TempLibrary()
        store = library.store(location: LibraryLocation(kind: .iCloudDrive), probe: probe)
    }

    func highlightsFile(_ item: SavedItem) -> URL { item.folderURL.appendingPathComponent(TextFiles.highlights) }

    let three = [Highlight(text: "One."), Highlight(text: "Two."), Highlight(text: "Three.")]

    @Test("a highlights.md not on this Mac yet is never written over, by the book page or an import")
    func notOnThisMac() throws {
        let book = try store.createBook(BookFixtures.draft(), highlights: three, inSpace: "inspiration", now: Sample.date)
        let file = highlightsFile(book)
        let before = try Data(contentsOf: file)
        probe.set(.notDownloaded, for: file)

        #expect(store.highlightsState(book).availability == .notOnThisMac)
        #expect(probe.requests(for: file) >= 1, "the file is asked for")
        #expect(throws: LibraryError.notOnThisMac("Atomic Habits")) {
            try store.editHighlights(book, .add(Highlight(text: "New.")))
        }
        #expect(throws: LibraryError.notOnThisMac("Atomic Habits")) {
            try store.updateHighlights(book, [Highlight(text: "Only this.")])
        }
        // An import leaves the book for later and says so.
        let shelf = [store.libraryBook(book)]
        #expect(shelf[0].complete == false)
        let plan = HighlightImport.plan([ImportedBook(title: "Atomic Habits", authors: ["James Clear"], highlights: [Highlight(text: "Imported.")])], library: shelf)
        #expect(plan.entries.first?.waiting == true)
        #expect(plan.highlightCount == 0)
        let result = try store.apply(plan, inSpace: "inspiration", now: Sample.date)
        #expect(result.skipped == 1)
        #expect(result.added == 0)
        #expect(try Data(contentsOf: file) == before)
        #expect(store.load().items.filter { $0.kind == .book }.count == 1, "no second book is made for it")

        probe.set(.local, for: file)
        #expect(store.highlightsState(book).availability == .ready)
        let change = try store.editHighlights(book, .add(Highlight(text: "New.")))
        #expect(change.after.map(\.text) == ["One.", "Two.", "Three.", "New."])
    }

    @Test("a highlights.md larger than a book holds is never cut short")
    func tooLong() throws {
        let book = try store.createBook(BookFixtures.draft(), highlights: three, inSpace: "inspiration", now: Sample.date)
        let file = highlightsFile(book)
        let long = "# Atomic Habits\n\n" + String(repeating: "> A very long passage written in another app.\n\n", count: Save.Limits.highlightsText / 40)
        try Data(long.utf8).write(to: file)
        #expect(long.utf8.count > Save.Limits.highlightsText)

        #expect(store.highlightsState(book).availability == .tooLong)
        #expect(throws: LibraryError.self) { try store.editHighlights(book, .add(Highlight(text: "New."))) }
        // A new title changes save.json, and leaves the file whole.
        var info = try #require(book.save.book)
        info.readingStatus = .reading
        let renamed = try store.updateBook(book, title: "Atomic Habits, Revised", info: info)
        #expect(renamed.title == "Atomic Habits, Revised")
        #expect(try String(contentsOf: file, encoding: .utf8) == long)
    }

    @Test("every change starts from the file as it is now, not from a list read before")
    func freshList() throws {
        let book = try store.createBook(BookFixtures.draft(), highlights: [Highlight(text: "A.")], inSpace: "inspiration", now: Sample.date)
        // Another Mac adds B at the top and C at the end.
        try Data(HighlightsMarkdown.render(title: "Atomic Habits", authors: ["James Clear"], highlights: [Highlight(text: "B."), Highlight(text: "A."), Highlight(text: "C.")]).utf8).write(to: highlightsFile(book))

        let added = try store.editHighlights(book, .add(Highlight(text: "D.")))
        #expect(added.before.map(\.text) == ["B.", "A.", "C."])
        #expect(added.after.map(\.text) == ["B.", "A.", "C.", "D."])
        // Editing A replaces A, wherever it is now.
        let edited = try store.editHighlights(book, .replace(Highlight(text: "A."), with: Highlight(text: "A, edited.")))
        #expect(edited.after.map(\.text) == ["B.", "A, edited.", "C.", "D."])
        // A highlight deleted on the other Mac is not deleted again, and nothing else goes.
        let gone = try store.editHighlights(book, .delete(Highlight(text: "Z.")))
        #expect(gone.after == gone.before)
        // An edit of a highlight deleted elsewhere keeps the words that were typed.
        let kept = try store.editHighlights(book, .replace(Highlight(text: "Z."), with: Highlight(text: "Z, typed here.")))
        #expect(kept.after.map(\.text).last == "Z, typed here.")
        #expect(store.readHighlights(kept.item).count == 5)
    }

    @Test("each change has its undo, which puts the list back as it was")
    func undo() {
        let a = Highlight(text: "A.", page: "9"), b = Highlight(text: "B.", page: "2"), c = Highlight(text: "C.", page: "5")
        let list = [a, b, c]
        let edits: [HighlightEdit] = [
            .add(Highlight(text: "D.")), .delete(b), .replace(b, with: Highlight(text: "B2.")),
            .move(b, up: true), .move(b, up: false), .sortByPage, .arrange([c, a, b]), .insert(Highlight(text: "E."), at: 1),
        ]
        for edit in edits {
            let after = edit.apply(to: list)
            #expect(after != list, "\(edit) changes the list")
            let undo = edit.inverse(before: list, after: after)
            #expect(undo.apply(to: after) == list, "\(edit) undone")
        }
        #expect(HighlightEdit.sortByPage.apply(to: list) == [b, c, a])
        #expect(HighlightEdit.move(a, up: true).apply(to: list) == list, "the first one cannot move up")
    }

    @Test("details from the book page change only what the person changed")
    func threeWayDetails() throws {
        var start = try #require(try store.createBook(BookFixtures.draft(), inSpace: "inspiration", now: Sample.date).save.book)
        start.currentPage = 150
        let book = try store.updateBook(try #require(store.load().items.first { $0.kind == .book }), title: "Atomic Habits", info: start)
        let base = BookFields(book)

        // Another Mac moves to page 200.
        var theirs = start
        theirs.currentPage = 200
        _ = try store.updateBook(book, title: "Atomic Habits", info: theirs)

        // This Mac, still showing page 150, only sets the status.
        var mine = base
        mine.info.readingStatus = .reading
        let updated = try store.updateBook(book, from: base, to: mine)
        #expect(updated.save.book?.currentPage == 200, "the other Mac's page stays")
        #expect(updated.save.book?.readingStatus == .reading)

        // Closing the page with nothing changed writes nothing.
        let json = updated.folderURL.appendingPathComponent("save.json")
        let written = try Data(contentsOf: json)
        // Later than a millisecond, so a write would change editedAt.
        Thread.sleep(forTimeInterval: 0.01)
        _ = try store.updateBook(updated, from: BookFields(updated), to: BookFields(updated))
        #expect(try Data(contentsOf: json) == written, "save.json is not written again")

        let merged = BookFields.merged(
            base: BookFields(title: "A", info: Save.BookInfo(pages: 100, currentPage: 10)),
            mine: BookFields(title: "A, mine", info: Save.BookInfo(pages: 100, currentPage: 10)),
            theirs: BookFields(title: "A", info: Save.BookInfo(pages: 120, currentPage: 40))
        )
        #expect(merged == BookFields(title: "A, mine", info: Save.BookInfo(pages: 120, currentPage: 40)))
    }

    @Test("a status from a newer app does not stop highlights, details or a star")
    func newerStatus() throws {
        let book = try store.createBook(BookFixtures.draft(), inSpace: "inspiration", now: Sample.date)
        let json = book.folderURL.appendingPathComponent("save.json")
        let text = try String(contentsOf: json, encoding: .utf8).replacingOccurrences(of: "\"toRead\"", with: "\"abandoned\"")
        #expect(text.contains("abandoned"))
        try Data(text.utf8).write(to: json)
        let read = try #require(store.load().items.first { $0.id == book.id })
        #expect(read.save.book?.status == "abandoned")

        let change = try store.editHighlights(read, .add(Highlight(text: "Still works.")))
        #expect(change.item.save.book?.status == "abandoned", "kept as written")
        var starred = change.item.save
        starred.starred = true
        _ = try store.update(change.item, with: starred)
        #expect(store.load().items(in: .starred).contains { $0.id == book.id })

        func check(_ status: String) -> Bool {
            var save = Save(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", kind: .book, title: "Dune", source: .init(url: "file:book", domain: "This Mac"), space: "inspiration", createdAt: Sample.date)
            save.book = Save.BookInfo(status: status)
            return (try? save.validate()) != nil
        }
        #expect(check("abandoned"))
        #expect(!check("not read"))
        #expect(!check(""))
    }
}

@Suite("Books: two Macs at once")
struct HighlightConflictTests {
    let library: TempLibrary
    let probe = FakeCloudProbe()
    let versions = FakeConflictVersions()
    let store: LibraryStore

    init() throws {
        library = try TempLibrary()
        store = library.store(location: LibraryLocation(kind: .iCloudDrive), probe: probe)
    }

    func render(_ texts: [String]) -> Data {
        Data(HighlightsMarkdown.render(title: "Atomic Habits", authors: ["James Clear"], highlights: texts.map { Highlight(text: $0) }).utf8)
    }

    @Test("a conflict copy of highlights.md is merged: the highlights of both Macs stay")
    func conflictCopy() throws {
        let book = try store.createBook(BookFixtures.draft(), highlights: [Highlight(text: "A.")], inSpace: "inspiration", now: Sample.date)
        let file = book.folderURL.appendingPathComponent(TextFiles.highlights)
        try render(["A.", "From this Mac."]).write(to: file)
        let copy = book.folderURL.appendingPathComponent("highlights 2.md")
        try render(["A.", "From the other Mac."]).write(to: copy)
        try SyncSupport.setDate(copy, Date().addingTimeInterval(60))

        let report = SyncRepair(store: store, probe: probe, versions: versions).run(store.load())
        #expect(report.merged == 1)
        #expect(store.readHighlights(book).map(\.text) == ["A.", "From this Mac.", "From the other Mac."])
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(SyncSupport.trashNames(library).contains { $0.hasPrefix("highlights 2.md") }, "the copy goes to the Trash, never deleted")
    }

    @Test("iCloud's conflict versions of highlights.md are merged too")
    func conflictVersions() throws {
        let book = try store.createBook(BookFixtures.draft(), highlights: [Highlight(text: "A.")], inSpace: "inspiration", now: Sample.date)
        let file = book.folderURL.appendingPathComponent(TextFiles.highlights)
        let version = library.base.appendingPathComponent("version.md")
        try render(["A.", "Only in the version."]).write(to: version)
        versions.add(version, modified: Date().addingTimeInterval(-60), for: file)

        let report = SyncRepair(store: store, probe: probe, versions: versions).run(store.load())
        #expect(report.merged == 1)
        #expect(store.readHighlights(book).map(\.text) == ["A.", "Only in the version."])
        #expect(versions.resolved.contains { $0.file == FakeCloudProbe.key(file) && $0.chosen == nil })
    }

    @Test("a conflict copy of a book's cover follows the newest-wins rule")
    func coverCopy() throws {
        let cover = try #require(BookCover.jpeg(from: Sample.png))
        let book = try store.createBook(BookFixtures.draft(cover: cover), inSpace: "inspiration", now: Sample.date)
        let file = book.folderURL.appendingPathComponent(TextFiles.bookCover)
        try SyncSupport.setDate(file, Date().addingTimeInterval(-600))
        let copy = book.folderURL.appendingPathComponent("cover 2.jpg")
        try cover.write(to: copy)
        try SyncSupport.setDate(copy, Date())

        let report = SyncRepair(store: store, probe: probe, versions: versions).run(store.load())
        #expect(report.promoted == 1)
        #expect(!FileManager.default.fileExists(atPath: copy.path))
    }
}

@Suite("Books: imports that can be retried")
struct HighlightRetryTests {
    let library: TempLibrary
    let store: LibraryStore

    init() throws {
        library = try TempLibrary()
        store = library.store()
    }

    func books() -> [SavedItem] { store.load().items.filter { $0.kind == .book } }
    func shelf() -> [LibraryBook] { books().map(store.libraryBook) }

    @Test("the same plan applied twice, as a retry does, adds nothing twice")
    func retry() throws {
        let kindle = KindleClippings.parse(try BookFixtures.text("My Clippings.txt"))
        let plan = HighlightImport.plan(kindle, library: shelf())
        let first = try store.apply(plan, inSpace: "inspiration", now: Sample.date)
        #expect(first.added == 8)
        #expect(first.summary == "6 books, 8 highlights")
        let again = try store.apply(plan, inSpace: "inspiration", now: Sample.date)
        #expect(again.added == 0)
        #expect(again.alreadyThere == 8)
        #expect(books().count == 6)
        #expect(books().map { store.readHighlights($0).count }.reduce(0, +) == 8)
    }

    @Test("highlights that arrived while the sheet was open are not added again")
    func arrivedMeanwhile() throws {
        let book = try store.createBook(BookFixtures.draft(), inSpace: "inspiration", now: Sample.date)
        let incoming = [Highlight(text: "First."), Highlight(text: "Second.")]
        let plan = HighlightImport.plan([ImportedBook(title: "Atomic Habits", authors: ["James Clear"], highlights: incoming)], library: shelf())
        #expect(plan.highlightCount == 2)
        _ = try store.updateHighlights(book, [Highlight(text: "First.")])
        let result = try store.apply(plan, inSpace: "inspiration", now: Sample.date)
        #expect(result.added == 1)
        #expect(result.alreadyThere == 1)
        #expect(store.readHighlights(book).map(\.text) == ["First.", "Second."])
    }

    @Test("a book moved to the Trash since the plan gets a new book, and the import goes on")
    func goneMeanwhile() throws {
        let book = try store.createBook(BookFixtures.draft(), inSpace: "inspiration", now: Sample.date)
        let plan = HighlightImport.plan([
            ImportedBook(title: "Atomic Habits", authors: ["James Clear"], highlights: [Highlight(text: "One.")]),
            ImportedBook(title: "Dune", authors: ["Frank Herbert"], highlights: [Highlight(text: "Fear is the mind-killer.")]),
        ], library: shelf())
        _ = try store.trash(book)
        let result = try store.apply(plan, inSpace: "inspiration", now: Sample.date)
        #expect(result.added == 2)
        #expect(Set(books().map(\.title)) == ["Atomic Habits", "Dune"])
    }

    @Test("a note made later on the Kindle joins its highlight; a highlight made longer takes its place")
    func laterChanges() throws {
        let book = try store.createBook(BookFixtures.draft(), highlights: [Highlight(text: "Small changes add up over time.", location: "401", added: "2025-03-01")], inSpace: "inspiration", now: Sample.date)
        let later = [
            Highlight(text: "Small changes add up over time.", note: "For the team.", location: "401"),
            Highlight(text: "Small changes add up over time. Good tools make them easy to keep.", location: "401-403"),
        ]
        let plan = HighlightImport.plan([ImportedBook(title: "Atomic Habits", authors: ["James Clear"], highlights: later)], library: shelf())
        #expect(plan.highlightCount == 0)
        #expect(plan.updated == 1)
        #expect(plan.summary == "1 book, 0 highlights, 1 updated")
        let result = try store.apply(plan, inSpace: "inspiration", now: Sample.date)
        #expect(result.updated == 1)
        let now = store.readHighlights(book)
        #expect(now.count == 1)
        #expect(now[0].text == "Small changes add up over time. Good tools make them easy to keep.")
        #expect(now[0].note == "For the team.")
        #expect(now[0].added == "2025-03-01", "it keeps the day it was first added")
    }

    @Test("Kindle's clipping limit message is not a highlight")
    func clippingLimit() {
        let text = """
        Dune (Frank Herbert)
        - Your Highlight on Location 12-14 | Added on Monday, 3 March 2025 21:14:13

        <You have reached the clipping limit for this item>
        ==========
        Dune (Frank Herbert)
        - Your Highlight on Location 20-21 | Added on Monday, 3 March 2025 21:15:13

        Fear is the mind-killer.
        ==========
        """
        #expect(KindleClippings.parse(text).first?.highlights.map(\.text) == ["Fear is the mind-killer."])
    }
}

@Suite("Books: big imports and other languages")
struct HighlightScaleTests {
    @Test("a My Clippings.txt with 2,000 highlights of one book reads and plans in moments")
    func manyHighlights() {
        var text = ""
        for index in 0..<2000 {
            text += "Long Book (Some Author)\n- Your Highlight on Location \(index * 3)-\(index * 3 + 2) | Added on Monday, 3 March 2025 21:14:13\n\nPassage number \(index), with \u{201C}quotes\u{201D} and enough words to be a real highlight.\n==========\n"
        }
        let start = Date()
        let books = KindleClippings.parse(text)
        #expect(books.first?.highlights.count == 2000)
        let rows = (0..<2000).map { "\"Passage number \($0), with words\",\"Long Book\",\"Some Author\",,,,,," }.joined(separator: "\n")
        let readwise = ReadwiseCSV.parse("Highlight,Book Title,Book Author,Amazon Book ID,Note,Color,Tags,Location Type,Location,Highlighted at\n" + rows)
        #expect(readwise.first?.highlights.count == 2000)
        let shelf = [LibraryBook(item: SavedItem(save: Save(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", kind: .book, title: "Long Book", source: .init(url: "file:book", domain: "This Mac"), space: "inspiration", createdAt: Sample.date), folderURL: URL(fileURLWithPath: "/tmp/none"), spaceFolder: "inspiration", subfolder: nil), highlights: books[0].highlights)]
        let plan = HighlightImport.plan(books, library: shelf)
        #expect(plan.alreadyThere == 2000)
        // A loose limit: shared CI machines are slow, and a quadratic import would take minutes.
        #expect(Date().timeIntervalSince(start) < 15, "took \(Date().timeIntervalSince(start)) s")
    }

    @Test("a German or French Kindle's My Clippings.txt is read, with pages, locations and dates")
    func otherLanguages() throws {
        let german = """
        Der Prozess (Kafka, Franz)
        - Ihre Markierung auf Seite 12 | Position 180-182 | Hinzugefügt am Montag, 3. März 2025 21:14:13

        Jemand mußte Josef K. verleumdet haben.
        ==========
        Der Prozess (Kafka, Franz)
        - Ihre Notiz bei Position 182 | Hinzugefügt am Montag, 3. März 2025 21:15:00

        Der erste Satz.
        ==========
        """
        #expect(HighlightImport.source(fileName: "My Clippings.txt", text: german) == .kindle)
        let book = try #require(KindleClippings.parse(german).first)
        #expect(book.authors == ["Franz Kafka"])
        #expect(book.highlights == [Highlight(text: "Jemand mußte Josef K. verleumdet haben.", note: "Der erste Satz.", page: "12", location: "180-182", added: "2025-03-03")])

        let french = """
        L'Étranger (Camus, Albert)
        - Votre surlignement sur la page 9 | emplacement 120-121 | Ajouté le mardi 4 mars 2025 09:02:11

        Aujourd'hui, maman est morte.
        ==========
        """
        #expect(HighlightImport.source(fileName: "My Clippings.txt", text: french) == .kindle)
        #expect(KindleClippings.parse(french).first?.highlights == [Highlight(text: "Aujourd'hui, maman est morte.", page: "9", location: "120-121", added: "2025-03-04")])

        let spanish = """
        Cien años de soledad (García Márquez, Gabriel)
        - Tu subrayado en la página 7 | posición 99-100 | Añadido el miércoles, 5 de marzo de 2025 10:00:00

        Muchos años después.
        ==========
        """
        #expect(KindleClippings.parse(spanish).first?.highlights.first?.added == "2025-03-05")
    }
}

@Suite("Books: New Book")
struct NewBookTests {
    let dune = BookSearchResult(workID: "OL1W", title: "Dune", authors: ["Frank Herbert"], year: 1965)
    let messiah = BookSearchResult(workID: "OL2W", title: "Dune Messiah", authors: ["Frank Herbert"], year: 1969)

    @Test("results belong to what was typed; the arrow keys choose among them")
    func selection() {
        var results = BookResults()
        #expect(results.pick(for: "dune") == nil)
        results.show([dune, messiah], for: " dune ")
        #expect(results.pick(for: "dune") == dune, "the first is chosen")
        #expect(results.pick(for: "9780441013593") == nil, "a new query has no pick until its own results come")
        results.move(1)
        #expect(results.pick(for: "dune") == messiah)
        results.move(1)
        #expect(results.pick(for: "dune") == messiah, "the last stays the last")
        results.move(-5)
        #expect(results.pick(for: "dune") == dune)
        results.select(messiah)
        #expect(results.selected == messiah)
        results.show([], for: "dune")
        #expect(results.pick(for: "dune") == nil)
    }

    @Test("a slow download gives up at its deadline; a quick one comes back", .timeLimit(.minutes(1)))
    func deadline() async {
        // No wall clock: on a busy CI machine the deadline's own timer can start seconds late.
        // The slow download would take 10 minutes, so it ends early only when the deadline
        // cancels it; a deadline that let it run would pass the time limit and fail.
        let slow: Data? = await Deadline.value(within: 0.2) {
            do { try await Task.sleep(for: .seconds(600)) } catch { return nil }
            return Data([1])
        }
        #expect(slow == nil)
        let quick: Data? = await Deadline.value(within: 5) { Data([2]) }
        #expect(quick == Data([2]))
    }
}
