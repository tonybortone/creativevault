import Foundation
import Testing
@testable import CreativeVaultCore

/// Books and reading: the kind, save.json and highlights.md, the store, Open Library (stubbed,
/// never the network), Kindle and Readwise imports, the daily review, search and Copy for AI.
enum BookFixtures {
    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/Books", isDirectory: true)

    static func data(_ name: String) throws -> Data { try Data(contentsOf: folder.appendingPathComponent(name)) }
    static func text(_ name: String) throws -> String { String(decoding: try data(name), as: UTF8.self) }

    static func draft(_ title: String = "Atomic Habits", authors: [String] = ["James Clear"], cover: Data? = nil) -> BookDraft {
        BookDraft(title: title, authors: authors, year: 2018, isbn: "9780735211292", openLibrary: "OL17930368W", pages: 320, cover: cover)
    }
}

@Suite("Books: the kind")
struct BookKindTests {
    @Test("book is a kind of its own in every list, made in the app, never sent by the extension")
    func kind() {
        #expect(SaveKind(rawValue: "book") == .book)
        #expect(SaveKind.book.rawValue == "book")
        #expect(SaveKind.book.displayName == "Book")
        #expect(SaveKind.allCases.last == .book)
        #expect(SaveKind.book.isMadeInApp)
        #expect(!SaveKind.hostWritable.contains(.book))
        #expect(!SaveKind.book.isContent)
        #expect(KindFilter.books.title == "Books")
        #expect(KindFilter.books.matches(.book))
        #expect(!KindFilter.notes.matches(.book))
        #expect(KindFilter.allCases.contains(.books))
        #expect(SaveSort.kindRank(.book) < SaveSort.kindRank(.link), "books sort with the kinds that have a chip")
        #expect(!CountedWrites.countsAsSave(.book))
        #expect(CardShape.of(.book) == .portrait)
        #expect(CardShape.portrait.aspectRatio == 2.0 / 3.0)
    }

    @Test("highlights.md is its text: the name for a write, and where a reader looks")
    func textFile() {
        let save = Save(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", kind: .book, title: "Dune", source: .init(url: "file:book", domain: "This Mac"), space: "inspiration", createdAt: Sample.date)
        #expect(TextFiles.path(for: save) == "highlights.md")
        #expect(TextFiles.locate(save: save, exists: { $0 == "highlights.md" }, codeFiles: { [] }) == "highlights.md")
        #expect(TextFiles.limit(for: .book) == Save.Limits.highlightsText)
    }

    @Test("the Reading place is a page of its own, with only books")
    func readingPlace() throws {
        #expect(SaveSort.pageKey(.reading) == "reading")
        #expect(LibraryFilter(pageKey: "reading") == .reading)
        let library = try TempLibrary()
        let store = library.store()
        let book = try store.createBook(BookFixtures.draft(), inSpace: "inspiration", now: Sample.date)
        let snapshot = store.load()
        #expect(snapshot.items(in: .reading).map(\.id) == [book.id])
        #expect(snapshot.items(in: .all).contains { $0.id == book.id })
        // Stack folds books into a pile of their own.
        let piles = SitePile.group(snapshot.items)
        let books = try #require(piles.first { $0.isBooks })
        #expect(books.title == "Books")
        #expect(books.items.map(\.id) == [book.id])
        #expect(SitePile.title(of: books.id) == "Books")
        #expect(SitePile.filter(snapshot.items, pile: books.id).map(\.id) == [book.id])
    }

    @Test("the host refuses a book and never lists it")
    func host() throws {
        let library = try TempLibrary()
        let host = library.host()
        let ping = try Sample.jsonObject(host.handle(Sample.request(["type": "ping"])))
        #expect((ping["kinds"] as? [String])?.contains("book") == false)
        var save = Sample.save(kind: .book, title: "Dune")
        save.source = .init(url: "file:book", domain: "This Mac")
        let reply = try Sample.jsonObject(host.handle(Sample.request(["type": "save", "save": Sample.saveObject(save), "files": ["text": "# Dune"]])))
        #expect(reply["ok"] as? Bool == false)
        let error = reply["error"] as? [String: Any]
        #expect(error?["code"] as? String == "bad_request")
        #expect(error?["message"] as? String == "Books are added in the CreativeVault app.")
    }
}

@Suite("Books: save.json")
struct BookSaveTests {
    func book(_ info: Save.BookInfo) -> Save {
        var save = Save(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", kind: .book, title: "Atomic Habits", source: .init(url: "file:book", domain: "This Mac"), space: "inspiration", createdAt: Sample.date)
        save.book = info
        return save
    }

    @Test("every field is read and written back, and a field it does not know is kept")
    func roundTrip() throws {
        let json = """
        {"schemaVersion":1,"id":"01JF3K8V2Q9M4T7B5N1R6C0D8E","kind":"book","title":"Atomic Habits","source":{"url":"file:book","domain":"This Mac"},"space":"inspiration","createdAt":"2026-11-13T10:00:00.000Z",
         "book":{"authors":["James Clear"],"status":"reading","startedOn":"2026-11-01","finishedOn":"2026-11-20","pages":320,"currentPage":120,"percent":37.5,"isbn":"9780735211292","openLibrary":"OL17930368W","year":2018,"shelf":"kitchen"}}
        """
        let save = try JSONDecoder().decode(Save.self, from: Data(json.utf8))
        let info = try #require(save.book)
        #expect(info.authorList == ["James Clear"])
        #expect(info.readingStatus == .reading)
        #expect(info.startedOn == "2026-11-01" && info.finishedOn == "2026-11-20")
        #expect(info.pages == 320 && info.currentPage == 120 && info.percent == 37.5)
        #expect(info.isbn == "9780735211292" && info.openLibrary == "OL17930368W" && info.year == 2018)
        let object = try Sample.jsonObject(try JSONEncoder().encode(save))
        let book = try #require(object["book"] as? [String: Any])
        #expect(book["shelf"] as? String == "kitchen")
        #expect(book["status"] as? String == "reading")
        try save.validate()
    }

    @Test("a status from a newer app is kept as it is, and reads as to read")
    func unknownStatus() throws {
        var info = Save.BookInfo(status: "abandoned")
        #expect(info.readingStatus == .toRead)
        #expect(info.status == "abandoned")
        info.readingStatus = .finished
        #expect(info.status == "finished")
        #expect(Save.BookInfo().readingStatus == .toRead)
    }

    @Test("progress comes from pages, else from percent")
    func progress() {
        #expect(Save.BookInfo(pages: 200, currentPage: 50).progress == 0.25)
        #expect(Save.BookInfo(pages: 200, currentPage: 500).progress == 1)
        #expect(Save.BookInfo(percent: 40).progress == 0.4)
        #expect(Save.BookInfo().progress == nil)
        #expect(Save.BookInfo(pages: 200).progress == nil)
    }

    @Test("details the schema refuses are refused")
    func validation() {
        #expect(throws: Never.self) { try book(Save.BookInfo(authors: ["A"], pages: 10, currentPage: 0, percent: 0)).validate() }
        for bad in [
            Save.BookInfo(pages: 0),
            Save.BookInfo(currentPage: -1),
            Save.BookInfo(percent: 101),
            Save.BookInfo(startedOn: "1 November"),
            Save.BookInfo(finishedOn: "2026-02-30"),
            Save.BookInfo(isbn: "978-0735211292"),
            Save.BookInfo(openLibrary: "/works/OL1W"),
            Save.BookInfo(authors: [""]),
            Save.BookInfo(authors: (0..<21).map { "A\($0)" }),
        ] {
            #expect(throws: SaveValidationError.self) { try book(bad).validate() }
        }
    }
}

@Suite("Books: highlights.md")
struct HighlightsMarkdownTests {
    struct Fixture: Decodable {
        struct Parse: Decodable { var name: String; var markdown: String; var highlights: [Highlight] }
        struct Render: Decodable { var name: String; var title: String; var authors: [String]; var highlights: [Highlight]; var markdown: String }
        var parse: [Parse]
        var render: [Render]
    }

    static func fixture() throws -> Fixture {
        try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: SharedFixtureTests.folder.appendingPathComponent("highlights-markdown.json")))
    }

    @Test("highlights-markdown.json: every parse case")
    func parse() throws {
        for c in try Self.fixture().parse {
            #expect(HighlightsMarkdown.parse(c.markdown) == c.highlights, "\(c.name)")
        }
    }

    @Test("highlights-markdown.json: every render case, and what it writes reads back")
    func render() throws {
        for c in try Self.fixture().render {
            let markdown = HighlightsMarkdown.render(title: c.title, authors: c.authors, highlights: c.highlights)
            #expect(markdown == c.markdown, "\(c.name)")
            #expect(HighlightsMarkdown.parse(markdown).map(\.text) == c.highlights.map(\.text), "\(c.name)")
        }
    }

    @Test("a round trip keeps every highlight: unicode, lines, quote marks and details")
    func roundTrip() {
        let highlights = [
            Highlight(text: "> starts with a quote mark\nNote: and a line that looks like a note", note: "Page 3 · not a details line", page: "iv", location: "12-14", added: "2026-11-25"),
            Highlight(text: "Emoji 📚 and 日本語\n\n\twith a tab", added: "2026-01-02"),
            Highlight(text: "", note: "A note on its own"),
        ]
        let markdown = HighlightsMarkdown.render(title: "Title\nwith a break", authors: ["A", "B"], highlights: highlights)
        #expect(markdown.hasPrefix("# Title with a break\nA, B\n\n"))
        #expect(HighlightsMarkdown.parse(markdown) == highlights)
    }

    @Test("the body without its header, and the plain words for search")
    func bodyAndWords() {
        let markdown = "# Dune\nFrank Herbert\n\n> Fear is the mind killer.\nPage 8\nNote: Litany.\n"
        #expect(HighlightsMarkdown.body(markdown) == "> Fear is the mind killer.\nPage 8\nNote: Litany.")
        let words = HighlightsMarkdown.plainText(markdown)
        #expect(words.contains("Fear is the mind killer."))
        #expect(words.contains("Litany."))
        #expect(!words.contains("Frank Herbert"))
    }

    @Test("ordered by page, then location; highlights with neither keep their place at the end")
    func byPage() {
        let list = [
            Highlight(text: "c", page: "120"),
            Highlight(text: "none"),
            Highlight(text: "a", page: "9"),
            Highlight(text: "loc", location: "1500-1502"),
            Highlight(text: "b", page: "9", location: "88"),
            Highlight(text: "roman", page: "xii"),
        ]
        #expect(HighlightsMarkdown.sortedByPage(list).map(\.text) == ["a", "b", "c", "loc", "roman", "none"])
    }

    @Test("the same passage is the same highlight, whatever its spaces, case and quote marks")
    func sameHighlight() {
        let a = Highlight(text: "“Care about   your craft.”\n")
        let b = Highlight(text: "\"care about your craft.\"")
        #expect(a.dedupeKey == b.dedupeKey)
        #expect(Highlight(text: "", note: "x").dedupeKey != Highlight(text: "x").dedupeKey)
    }
}

@Suite("Books: in the library folder")
struct BookStoreTests {
    let library: TempLibrary
    let store: LibraryStore

    init() throws {
        library = try TempLibrary()
        store = library.store()
    }

    func file(_ item: SavedItem, _ name: String) -> URL { item.folderURL.appendingPathComponent(name) }

    @Test("a new book is save.json, highlights.md and cover.jpg, in the space or folder on screen")
    func create() throws {
        let jpeg = try #require(BookCover.jpeg(from: Sample.png))
        let book = try store.createBook(BookFixtures.draft(cover: jpeg), highlights: [Highlight(text: "Small habits.", page: "1", added: "2026-11-13")], inSpace: "inspiration", subfolder: "reading", now: Sample.date)
        #expect(book.kind == .book)
        #expect(book.title == "Atomic Habits")
        #expect(book.subfolder == "reading")
        #expect(book.save.files?.text == "highlights.md")
        #expect(book.save.files?.preview == "cover.jpg")
        #expect(book.save.source.url == "file:book")
        #expect(book.save.source.domain == "This Mac")
        #expect(book.save.book?.authorList == ["James Clear"])
        #expect(book.save.book?.readingStatus == .toRead)
        #expect(book.save.book?.pages == 320)
        #expect(book.save.book?.openLibrary == "OL17930368W")
        let markdown = try String(contentsOf: file(book, "highlights.md"), encoding: .utf8)
        #expect(markdown == "# Atomic Habits\nJames Clear\n\n> Small habits.\nPage 1 \u{00B7} Added 2026-11-13\n")
        let cover = try Data(contentsOf: file(book, "cover.jpg"))
        #expect(cover.starts(with: [0xFF, 0xD8, 0xFF]))
        #expect(book.previewURL?.lastPathComponent == "cover.jpg")
        #expect(store.load().items.contains { $0.id == book.id && $0.kind == .book })
    }

    @Test("a cover that is not a JPEG becomes one, and bytes that are no picture are left out")
    func cover() throws {
        let png = try #require(BookCover.jpeg(from: Sample.png))
        #expect(png.starts(with: [0xFF, 0xD8, 0xFF]))
        #expect(BookCover.jpeg(from: Data("not a picture".utf8)) == nil)
        let book = try store.createBook(BookFixtures.draft(cover: Data("not a picture".utf8)), inSpace: "inspiration", now: Sample.date)
        #expect(book.save.files?.preview == nil)
        #expect(!FileManager.default.fileExists(atPath: file(book, "cover.jpg").path))
        let covered = try store.setBookCover(book, data: Sample.png)
        #expect(covered.save.files?.preview == "cover.jpg")
        #expect(FileManager.default.fileExists(atPath: file(covered, "cover.jpg").path))
    }

    @Test("highlights are read, changed and written back whole, and the book says when")
    func highlights() throws {
        let book = try store.createBook(BookFixtures.draft(), inSpace: "inspiration", now: Sample.date)
        #expect(store.readHighlights(book).isEmpty)
        let later = Sample.date.addingTimeInterval(3600)
        let list = [Highlight(text: "One.", page: "2"), Highlight(text: "Two.", note: "Mine.")]
        let updated = try store.updateHighlights(book, list, now: later)
        #expect(store.readHighlights(updated) == list)
        #expect(updated.save.editedAt == later)
        #expect(updated.lastChanged == later)
        // Another app's edit to the file is what the next read finds.
        try Data("# Atomic Habits\n\n> Edited in another app.\n".utf8).write(to: file(updated, "highlights.md"))
        #expect(store.readHighlights(updated).map(\.text) == ["Edited in another app."])
    }

    @Test("a book moved to another space is still found and written where it is now")
    func moved() throws {
        let book = try store.createBook(BookFixtures.draft(), inSpace: "inspiration", now: Sample.date)
        let moved = try store.move(book, toSpace: "motion")
        _ = moved
        let updated = try store.updateHighlights(book, [Highlight(text: "Still here.")])
        #expect(updated.spaceFolder == "motion")
        #expect(store.readHighlights(updated).map(\.text) == ["Still here."])
    }

    @Test("details are changed through save.json, the header of highlights.md follows the title")
    func details() throws {
        let book = try store.createBook(BookFixtures.draft(), highlights: [Highlight(text: "Kept.")], inSpace: "inspiration", now: Sample.date)
        var info = try #require(book.save.book)
        info.readingStatus = .reading
        info.currentPage = 50
        info.startedOn = "2026-11-20"
        info.authors = ["James Clear", "A Friend"]
        let updated = try store.updateBook(book, title: "Atomic Habits (2nd edition)", info: info)
        #expect(updated.title == "Atomic Habits (2nd edition)")
        #expect(updated.save.book?.readingStatus == .reading)
        #expect(updated.save.book?.progress == 50.0 / 320.0)
        let markdown = try String(contentsOf: file(updated, "highlights.md"), encoding: .utf8)
        #expect(markdown.hasPrefix("# Atomic Habits (2nd edition)\nJames Clear, A Friend\n\n> Kept.\n"))
        info.pages = 0
        #expect(throws: SaveValidationError.self) { try store.updateBook(updated, title: "X", info: info) }
        // Nothing was written: the book is as it was.
        #expect(store.load().item(id: book.id)?.save.book?.pages == 320)
    }

    @Test("a book is never counted as a save, also once the trial ended")
    func licence() throws {
        let licence = library.licence
        _ = try licence.mutate { $0.savesMade = Licence.freeSaves }
        let writes = CountedWrites(store: store, licence: licence)
        let book = try writes.createBook(BookFixtures.draft(), inSpace: "inspiration")
        #expect(book.kind == .book)
        _ = try writes.duplicate(book)
        #expect(licence.load().savesMade == Licence.freeSaves)
    }
}

@Suite("Books: Open Library, from recorded answers")
struct OpenLibraryTests {
    @Test("a search answer becomes results: title, authors, year, cover, ISBN 13 first, pages")
    func parse() throws {
        let results = try OpenLibrary.parseSearch(try BookFixtures.data("open-library-search.json"))
        #expect(results.count == 3)
        let first = results[0]
        #expect(first.workID == "OL17930368W")
        #expect(first.title == "Atomic Habits")
        #expect(first.authors == ["James Clear"])
        #expect(first.year == 2016)
        #expect(first.coverID == 12539702)
        #expect(first.isbn == "9780735211292")
        #expect(first.pages == 320)
        #expect(results[1].authors == ["James Clear", "Someone Else"])
        #expect(results[1].coverID == nil)
        #expect(results[1].isbn == "1234567890")
        #expect(results[2].authors.isEmpty && results[2].year == nil && results[2].isbn == nil)
        #expect(try OpenLibrary.parseSearch(try BookFixtures.data("open-library-empty.json")).isEmpty)
        #expect(throws: BookLookupError.self) { try OpenLibrary.parseSearch(Data("<html>".utf8)) }
    }

    @Test("the search sends only what was typed, to openlibrary.org; covers come from covers.openlibrary.org")
    func addresses() throws {
        let url = try #require(OpenLibrary.searchURL(for: "  Thinking, Fast & Slow  "))
        #expect(url.host() == "openlibrary.org")
        #expect(url.path() == "/search.json")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "q" }?.value == "Thinking, Fast & Slow")
        #expect(url.absoluteString.contains("q=Thinking,%20Fast%20%26%20Slow"))
        #expect(OpenLibrary.searchURL(for: "   ") == nil)
        #expect(OpenLibrary.coverURL(id: 12539702, size: .large).absoluteString == "https://covers.openlibrary.org/b/id/12539702-L.jpg?default=false")
        #expect(OpenLibrary.isISBN("978-0-7352-1129-2"))
        #expect(OpenLibrary.isISBN("073521129X"))
        #expect(!OpenLibrary.isISBN("atomic habits"))
    }

    @Test("the client reads a stubbed answer and a cover, and says offline calmly")
    func client() async throws {
        let search = try BookFixtures.data("open-library-search.json")
        let (session, log) = StubURLProtocol.session { request in
            let url = try #require(request.url)
            if url.host() == "covers.openlibrary.org" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/jpeg"])!, Sample.png)
            }
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, search)
        }
        let client = OpenLibrary(session: session)
        let results = try await client.search("atomic habits")
        #expect(results.first?.title == "Atomic Habits")
        let cover = try await client.cover(12539702, size: .medium)
        #expect(cover == Sample.png)
        #expect(log.requests.map { $0.url?.host() ?? "" } == ["openlibrary.org", "covers.openlibrary.org"])
        #expect(log.requests.first?.url?.query()?.contains("q=atomic%20habits") == true)
        // No cookies and nothing about the person: only the app's name.
        #expect(log.requests.allSatisfy { $0.value(forHTTPHeaderField: "Cookie") == nil })
        #expect(log.requests.first?.value(forHTTPHeaderField: "User-Agent") == OpenLibrary.userAgent)

        let (offline, _) = StubURLProtocol.session { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: BookLookupError.offline) { try await OpenLibrary(session: offline).search("dune") }
        let (broken, _) = StubURLProtocol.session { request in (HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!, Data()) }
        await #expect(throws: BookLookupError.failed) { try await OpenLibrary(session: broken).search("dune") }
        await #expect(throws: BookLookupError.notFound) { try await OpenLibrary(session: broken).cover(1, size: .small) }
    }

    @Test("a result fills a new book")
    func draft() throws {
        let result = try OpenLibrary.parseSearch(try BookFixtures.data("open-library-search.json"))[0]
        let draft = OpenLibrary.draft(from: result, cover: Sample.png)
        #expect(draft.title == "Atomic Habits")
        #expect(draft.authors == ["James Clear"])
        #expect(draft.year == 2016)
        #expect(draft.isbn == "9780735211292")
        #expect(draft.openLibrary == "OL17930368W")
        #expect(draft.pages == 320)
        #expect(draft.cover == Sample.png)
    }
}

@Suite("Books: Kindle and Readwise")
struct HighlightImportTests {
    func check(kindle books: [ImportedBook]) throws {
        #expect(books.map(\.title) == ["Atomic Habits", "Sapiens (A Brief History of Humankind)", "The Pragmatic Programmer", "Der Prozess", "三体", "Some Personal Document"])
        let atomic = books[0]
        #expect(atomic.authors == ["James Clear"])
        // The shorter highlight was made longer on the Kindle: only the longer one stays,
        // with the note made next to it. The bookmark is skipped.
        #expect(atomic.highlights == [Highlight(text: "You do not rise to the level of your goals. You fall to the level of your systems.", note: "Remember this for the team.", page: "27", location: "401-403", added: "2025-03-03")])
        // Brackets in the title, the author as Last, First, the same highlight twice, a US date.
        #expect(books[1].authors == ["Yuval Noah Harari"])
        #expect(books[1].highlights == [Highlight(text: "Culture tends to argue that it forbids only that which is unnatural.", location: "1203-1206", added: "2025-03-04")])
        // Several authors; a note with no highlight near it stays a note; a clip is a highlight.
        #expect(books[2].authors == ["David Thomas", "Andrew Hunt"])
        #expect(books[2].highlights.map(\.text) == ["Care about your craft.", "", "Don't live with broken windows."])
        #expect(books[2].highlights[1].note == "A note with no highlight near it.")
        #expect(books[2].highlights[1].location == "500")
        #expect(books[3].authors == ["Franz Kafka"])
        #expect(books[3].highlights.first?.text.contains("mußte Josef K.") == true)
        #expect(books[4].authors == ["刘慈欣"])
        #expect(books[4].highlights.first?.text == "弱小和无知不是生存的障碍，傲慢才是。")
        #expect(books[5].authors.isEmpty)
        #expect(books[5].highlights.first?.text == "A line from a document with no author,\non two lines.")
    }

    @Test("My Clippings.txt: titles, authors, pages, locations, dates, notes; bookmarks skipped")
    func kindle() throws {
        try check(kindle: KindleClippings.parse(try BookFixtures.text("My Clippings.txt")))
    }

    @Test("My Clippings.txt with Windows line ends reads the same")
    func kindleWindows() throws {
        let text = try BookFixtures.text("My Clippings (Windows).txt")
        #expect(text.contains("\r\n"))
        try check(kindle: KindleClippings.parse(text))
    }

    @Test("titles and authors from the first line of an entry")
    func titleLine() {
        #expect(KindleClippings.titleAndAuthors("Dune (Frank Herbert)") == ("Dune", ["Frank Herbert"]))
        #expect(KindleClippings.titleAndAuthors("Thinking, Fast and Slow (Kahneman, Daniel)") == ("Thinking, Fast and Slow", ["Daniel Kahneman"]))
        #expect(KindleClippings.titleAndAuthors("Book (Part 2) (A; B; C)") == ("Book (Part 2)", ["A", "B", "C"]))
        #expect(KindleClippings.titleAndAuthors("Notes from 2024 (2024)") == ("Notes from 2024 (2024)", []))
        #expect(KindleClippings.titleAndAuthors("Odd (title (nested) here) (Author)") == ("Odd (title (nested) here)", ["Author"]))
        #expect(KindleClippings.titleAndAuthors("\u{FEFF}  Plain  ") == ("Plain", []))
    }

    @Test("a Readwise export: quoted commas, quotes, line breaks, several authors, the same row twice")
    func readwise() throws {
        let books = ReadwiseCSV.parse(try BookFixtures.text("readwise-export.csv"))
        #expect(books.map(\.title) == ["Atomic Habits", "Thinking, Fast and Slow", "Freakonomics", "Der Prozess"])
        #expect(books[0].authors == ["James Clear"])
        #expect(books[0].highlights == [Highlight(text: "You do not rise to the level of your goals. You fall to the level of your systems.", note: "Remember this, for the team.", location: "401", added: "2025-03-03")])
        #expect(books[1].highlights == [Highlight(text: "He said \"hello\" and left.\nThen he came back.", page: "402", added: "2025-03-04")])
        #expect(books[2].authors == ["Steven D. Levitt", "Stephen J. Dubner"])
        #expect(books[2].highlights == [Highlight(text: "Short one")])
        #expect(books[3].highlights.first?.text == "Ünïcödé ✨ passage")
    }

    @Test("the file says what it is: Kindle, Readwise, or neither")
    func detect() throws {
        #expect(HighlightImport.source(fileName: "My Clippings.txt", text: try BookFixtures.text("My Clippings.txt")) == .kindle)
        #expect(HighlightImport.source(fileName: "clippings copy.txt", text: try BookFixtures.text("My Clippings (Windows).txt")) == .kindle)
        #expect(HighlightImport.source(fileName: "readwise-export.csv", text: try BookFixtures.text("readwise-export.csv")) == .readwise)
        #expect(HighlightImport.source(fileName: "notes.txt", text: "Just some text\n==========\n") == nil)
        #expect(HighlightImport.source(fileName: "data.csv", text: "a,b,c\n1,2,3\n") == nil)
        #expect(HighlightImport.source(of: BookFixtures.folder.appendingPathComponent("My Clippings.txt")) == .kindle)
        #expect(HighlightImport.source(of: BookFixtures.folder.appendingPathComponent("open-library-search.json")) == nil)
    }

    @Test("an import adds the books not there yet, only new highlights, and says how many")
    func dedupe() throws {
        let library = try TempLibrary()
        let store = library.store()
        let kindle = KindleClippings.parse(try BookFixtures.text("My Clippings.txt"))
        let first = HighlightImport.plan(kindle, library: [])
        #expect(first.newBooks == 6)
        #expect(first.highlightCount == 8)
        #expect(first.alreadyThere == 0)
        #expect(first.summary == "6 books, 8 highlights")
        let result = try store.apply(first, inSpace: "inspiration", now: Sample.date)
        #expect(result.books.count == 6)
        #expect(store.load().items.filter { $0.kind == .book }.count == 6)

        // The same file again: nothing new.
        let shelf = store.load().items.filter { $0.kind == .book }.map { LibraryBook(item: $0, highlights: store.readHighlights($0)) }
        let second = HighlightImport.plan(kindle, library: shelf)
        #expect(second.newBooks == 0)
        #expect(second.highlightCount == 0)
        #expect(second.alreadyThere == 8)
        #expect(second.summary == "Nothing new: all 8 highlights are already there")
        _ = try store.apply(second, inSpace: "inspiration", now: Sample.date)
        #expect(store.load().items.filter { $0.kind == .book }.count == 6)

        // Readwise after Kindle: Atomic Habits is the same book, its passage already there.
        let readwise = HighlightImport.plan(ReadwiseCSV.parse(try BookFixtures.text("readwise-export.csv")), library: shelf)
        #expect(readwise.newBooks == 2)
        #expect(readwise.highlightCount == 3)
        #expect(readwise.alreadyThere == 1)
        #expect(readwise.summary == "4 books, 3 highlights, 1 already there")
        let atomic = try #require(readwise.entries.first { $0.book.title == "Atomic Habits" })
        #expect(atomic.existing != nil && atomic.added.isEmpty)
        _ = try store.apply(readwise, inSpace: "inspiration", now: Sample.date)
        #expect(store.load().items.filter { $0.kind == .book }.count == 8)
        let prozess = try #require(store.load().items.first { $0.title == "Der Prozess" })
        #expect(store.readHighlights(prozess).count == 2)
    }

    @Test("details looked up on Open Library fill a new book, only when given")
    func details() throws {
        let library = try TempLibrary()
        let store = library.store()
        let plan = HighlightImport.plan([ImportedBook(title: "Atomic Habits", authors: ["James Clear"], highlights: [Highlight(text: "x")])], library: [])
        let entry = try #require(plan.entries.first)
        var details = BookFixtures.draft(cover: Sample.png)
        details.title = "Atomic Habits: An Easy and Proven Way"
        let made = try store.apply(plan, inSpace: "inspiration", details: [entry.id: details], now: Sample.date)
        let book = try #require(made.books.first)
        // The title stays the one in the file; the rest comes from Open Library.
        #expect(book.title == "Atomic Habits")
        #expect(book.save.book?.isbn == "9780735211292")
        #expect(book.save.files?.preview == "cover.jpg")
    }
}

@Suite("Books: the daily review")
struct DailyReviewTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome")!
        return calendar
    }()

    func shelf(books: Int, each: Int) -> [DailyReview.Book] {
        (0..<books).map { b in DailyReview.Book(id: "book-\(b)", highlights: (0..<each).map { Highlight(text: "Passage \($0) of book \(b)") }) }
    }

    func day(_ string: String) -> Date { ISODate.parse(string)! }

    @Test("three highlights, from three books when there are, the same all day")
    func stable() {
        let books = shelf(books: 5, each: 6)
        let morning = DailyReview.picks(from: books, on: day("2026-11-25T06:00:00.000Z"), calendar: calendar)
        let evening = DailyReview.picks(from: books, on: day("2026-11-25T22:30:00.000Z"), calendar: calendar)
        #expect(morning.count == 3)
        #expect(Set(morning.map(\.bookID)).count == 3)
        #expect(morning == evening)
        // A new highlight in another book does not move today's three unless it wins.
        var more = books
        more.append(DailyReview.Book(id: "book-new", highlights: [Highlight(text: "Fresh")]))
        let after = DailyReview.picks(from: more, on: day("2026-11-25T12:00:00.000Z"), calendar: calendar)
        #expect(after.filter { morning.contains($0) }.count >= 2)
    }

    @Test("a new day brings new ones")
    func tomorrow() {
        let books = shelf(books: 6, each: 10)
        let today = DailyReview.picks(from: books, on: day("2026-11-25T10:00:00.000Z"), calendar: calendar)
        let tomorrow = DailyReview.picks(from: books, on: day("2026-11-26T10:00:00.000Z"), calendar: calendar)
        #expect(today != tomorrow)
        #expect(DailyReview.dayKey(day("2026-11-25T23:30:00.000Z"), calendar: calendar) == "2026-11-26", "the day is the person's own, not UTC's")
    }

    @Test("fewer than three is all of them; no highlights is none")
    func few() {
        #expect(DailyReview.picks(from: shelf(books: 1, each: 2), on: Sample.date, calendar: calendar).count == 2)
        #expect(DailyReview.picks(from: shelf(books: 1, each: 5), on: Sample.date, calendar: calendar).count == 3)
        #expect(DailyReview.picks(from: [], on: Sample.date, calendar: calendar).isEmpty)
        #expect(DailyReview.picks(from: [DailyReview.Book(id: "x", highlights: [Highlight(text: "", note: "n")])], on: Sample.date, calendar: calendar).count == 1)
    }
}

@Suite("Books: search, Recent, Starred and Copy for AI")
struct BookFindingTests {
    @Test("search finds a book by title, author and the words of its highlights, with the reason")
    func search() throws {
        let library = try TempLibrary()
        let store = library.store()
        let book = try store.createBook(BookFixtures.draft(), highlights: [Highlight(text: "You fall to the level of your systems.", note: "Remember the compound interest")], inSpace: "inspiration", now: Sample.date)
        let cache = BodyTextCache()
        let index = SearchIndex(snapshot: store.load(), bodyText: { cache.body(for: $0, store: store) })
        #expect(index.search("atomic").first?.item.id == book.id)
        let author = try #require(index.search("clear").first)
        #expect(author.item.id == book.id)
        #expect(author.reason == .author)
        #expect(SearchReason.author.label == "by author")
        let words = try #require(index.search("systems").first)
        #expect(words.item.id == book.id)
        #expect(words.reason == .inHighlights)
        #expect(SearchReason.inHighlights.label == "in highlights")
        #expect(index.search("compound").first?.item.id == book.id)
        #expect(index.search("book", kind: .books).first?.item.id == book.id)
    }

    @Test("Recent counts a book by its last change, Starred includes it")
    func places() throws {
        let library = try TempLibrary()
        let store = library.store()
        let old = Date().addingTimeInterval(-30 * 86_400)
        let book = try store.createBook(BookFixtures.draft(), inSpace: "inspiration", now: old)
        #expect(!store.load().items(in: .recent).contains { $0.id == book.id })
        let touched = try store.updateHighlights(book, [Highlight(text: "New today.")], now: Date())
        #expect(store.load().items(in: .recent).contains { $0.id == touched.id })
        var starred = touched.save
        starred.starred = true
        _ = try store.update(touched, with: starred)
        #expect(store.load().items(in: .starred).contains { $0.id == book.id })
    }

    struct CopyCase: Decodable { var name: String; var title: String; var book: Save.BookInfo; var text: String; var markdown: String }

    @Test("book-copy-for-ai.json: the details, then every highlight, secrets masked")
    func copyForAI() throws {
        let cases = try SharedFixtureTests.cases("book-copy-for-ai.json", as: CopyCase.self)
        for c in cases {
            var save = Save(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", kind: .book, title: c.title, source: .init(url: "file:book", domain: "This Mac"), space: "inspiration", createdAt: Sample.date)
            save.book = c.book
            let input = CopyForAI.Input(save: save, text: c.text)
            #expect(CopyForAI.markdown(input, settings: CopyForAISettings()) + "\n" == c.markdown, "\(c.name)")
        }
        var save = Save(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", kind: .book, title: "Dune", source: .init(url: "file:book", domain: "This Mac"), space: "inspiration", createdAt: Sample.date)
        save.book = Save.BookInfo(authors: ["Frank Herbert"])
        let input = CopyForAI.Input(save: save, text: "# Dune\n\n> Fear is the mind killer.\n")
        #expect(CopyForAI.summary(input, settings: CopyForAISettings(), attached: false) == "Copied for AI: the book and 1 highlight")
        let json = try Sample.jsonObject(Data(CopyForAI.json(input, settings: CopyForAISettings()).utf8))
        #expect(json["kind"] as? String == "book")
        #expect((json["authors"] as? [String]) == ["Frank Herbert"])
        #expect(((json["highlights"] as? [[String: Any]])?.first?["text"] as? String) == "Fear is the mind killer.")
    }
}
