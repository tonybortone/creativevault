import AppKit
import CreativeVaultCore
import SwiftUI
import UniformTypeIdentifiers

/// An import of highlights, from reading the file to how it went.
struct HighlightImportReview {
    enum Phase: Equatable {
        case review
        /// Writing, and looking up `looked` of `toLookUp` new books on Open Library.
        case working(looked: Int, toLookUp: Int)
        case done(summary: String, failed: Int)
    }

    var files: [String]
    var source: HighlightSource?
    var plan: ImportPlan
    /// The space or folder on screen when the import began; nil asks in the dialog.
    var space: Space?
    var folder: String?
    var phase: Phase = .review
}

/// Books: New Book, the book page's edits, highlights, Import Highlights and the Reading place.
extension AppModel {
    /// Open Library, or in debug builds the answers in `CREATIVEVAULT_BOOKS_FIXTURE`, for
    /// screenshots with no network.
    nonisolated static func makeBookLookup() -> any BookLookup {
        #if DEBUG
        if let folder = ProcessInfo.processInfo.environment["CREATIVEVAULT_BOOKS_FIXTURE"], !folder.isEmpty {
            return FixtureBookLookup(folder: URL(fileURLWithPath: folder, isDirectory: true))
        }
        #endif
        return OpenLibrary()
    }

    // MARK: New Book

    /// File › New Book (⌃⌘N), the toolbar, an empty space, the page menu and ⌘K.
    func newBook() {
        guard !snapshot.spaces.isEmpty else { _ = defaultSpace(); return }
        withCVAnimation { dialog = .newBook }
    }

    /// Where a new book goes: the space or folder on screen, the open save's place, or nil
    /// when the dialog should ask.
    var bookPlace: (space: Space, folder: String?)? {
        if case .library(.folder(let folder, let name)) = route, let space = space(folder) { return (space, name) }
        if let space = currentSpace { return (space, nil) }
        if let open = openItem, let space = space(open.spaceFolder) { return (space, open.subfolder) }
        if snapshot.spaces.count == 1 { return (snapshot.spaces[0], nil) }
        return nil
    }

    /// Makes the book and opens its page. Books are not counted as saves.
    @discardableResult
    func addBook(_ draft: BookDraft, in space: Space, folder: String?) -> SavedItem? {
        guard let store else { return nil }
        do {
            let book = try countedWrites(store).createBook(draft, inSpace: space.folder, subfolder: folder)
            showMade(book)
            open(book)
            reload()
            return book
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t add \u{201C}\(draft.title)\u{201D} to \(space.name). Try again."))
            return nil
        }
    }

    // MARK: The book page

    /// The book's highlights, read from `highlights.md`.
    func highlights(of item: SavedItem) -> [Highlight] {
        store?.readHighlights(snapshot.item(id: item.id) ?? item) ?? []
    }

    /// Writes the highlights whole. `undoName` lets ⌘Z put the old list back.
    @discardableResult
    func setHighlights(_ item: SavedItem, _ highlights: [Highlight], undoName: String? = nil) -> Bool {
        guard let store else { return false }
        let current = snapshot.item(id: item.id) ?? item
        let before = store.readHighlights(current)
        do {
            let updated = try store.updateHighlights(current, highlights)
            replace(updated)
            highlightsVersion += 1
            if let undoName {
                registerUndo(undoName) { model in
                    if let book = model.item(id: item.id) { model.setHighlights(book, before, undoName: undoName) }
                }
            }
            return true
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save the highlights of \u{201C}\(current.title)\u{201D}. Try again."))
            return false
        }
    }

    /// Writes the title and details from the book page.
    func updateBook(_ item: SavedItem, title: String, info: Save.BookInfo) {
        guard let store else { return }
        let current = snapshot.item(id: item.id) ?? item
        guard current.title != BookDraft(title: title).cleanTitle || current.save.book != info else { return }
        do {
            replace(try store.updateBook(current, title: title, info: info))
            highlightsVersion += 1
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save the details of \u{201C}\(current.title)\u{201D}. Try again."))
        }
    }

    /// Change Cover: a picture from this Mac becomes the book's `cover.jpg`.
    func chooseBookCover(_ item: SavedItem) {
        guard let store else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "Use as Cover"
        panel.message = "Choose a picture for \u{201C}\(item.title)\u{201D}"
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        do {
            replace(try store.setBookCover(snapshot.item(id: item.id) ?? item, data: data))
            ImageCache.shared.forget(item.folderURL.appendingPathComponent(TextFiles.bookCover))
            reload()
        } catch {
            showError("That picture couldn\u{2019}t be used as a cover. Try a JPEG or PNG.")
        }
    }

    /// Copy on one highlight: the passage in quotes, then the book and where it is.
    func copyHighlight(_ highlight: Highlight, of item: SavedItem) {
        copyText(Self.highlightText(highlight, of: item), confirmation: "Highlight copied")
    }

    static func highlightText(_ highlight: Highlight, of item: SavedItem) -> String {
        var lines: [String] = []
        if !highlight.text.isEmpty { lines.append("\u{201C}\(highlight.text)\u{201D}") }
        if let note = highlight.note { lines.append(lines.isEmpty ? note : "Note: \(note)") }
        var source = item.title
        if let authors = item.save.book?.authorLine { source += " by \(authors)" }
        if let place = highlight.place { source += ", \(place.prefix(1).lowercased() + place.dropFirst())" }
        lines.append(source)
        return lines.joined(separator: "\n\n")
    }

    // MARK: Import Highlights

    /// File › Import Highlights…: Kindle's My Clippings.txt or a Readwise CSV export.
    func importHighlightsWithPanel(into space: Space? = nil) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText, .commaSeparatedText, .utf8PlainText]
        panel.prompt = "Import"
        panel.message = "Choose My Clippings.txt from your Kindle, or a CSV export from Readwise"
        guard panel.runModal() == .OK else { return }
        importHighlights(panel.urls, into: space)
    }

    /// Reads the files and shows what they hold. Nothing is written until Import.
    func importHighlights(_ urls: [URL], into space: Space? = nil) {
        guard let store else { return }
        var books: [ImportedBook] = []
        var sources: Set<HighlightSource> = []
        var unreadable: [String] = []
        for url in urls {
            do {
                let read = try HighlightImport.read(url)
                books += read.books
                sources.insert(read.source)
            } catch {
                unreadable.append(url.lastPathComponent)
            }
        }
        if !unreadable.isEmpty {
            showError("\(unreadable.joined(separator: ", ")) \(unreadable.count == 1 ? "isn\u{2019}t" : "aren\u{2019}t") a Kindle My Clippings.txt or a Readwise CSV export, so nothing was imported from \(unreadable.count == 1 ? "it" : "them").")
        }
        guard !books.isEmpty else {
            if unreadable.isEmpty { show(Toast(style: .info, message: "No highlights were found in that file.")) }
            return
        }
        let shelf = snapshot.items.filter { $0.kind == .book }.map { LibraryBook(item: $0, highlights: store.readHighlights($0)) }
        let place = space.map { ($0, nil as String?) } ?? bookPlace
        highlightImport = HighlightImportReview(
            files: urls.map(\.lastPathComponent).filter { !unreadable.contains($0) },
            source: sources.count == 1 ? sources.first : nil,
            plan: HighlightImport.plan(books, library: shelf, source: sources.first),
            space: place?.space ?? snapshot.spaces.first,
            folder: place?.folder
        )
        withCVAnimation { dialog = .importHighlights }
        if launchImportConfirm {
            launchImportConfirm = false
            Task { @MainActor in await performImport(lookUp: false) }
        }
    }

    /// Writes the import. With `lookUp`, each new book is searched on Open Library by its
    /// title and author first, and takes the details and cover of a result with the same title.
    func performImport(lookUp: Bool) async {
        guard let store, var review = highlightImport, let space = review.space else { return }
        let newEntries = review.plan.entries.filter { $0.existing == nil }
        review.phase = .working(looked: 0, toLookUp: lookUp ? newEntries.count : 0)
        highlightImport = review
        var details: [String: BookDraft] = [:]
        var failed = 0
        if lookUp {
            for (index, entry) in newEntries.enumerated() {
                if let draft = await lookUpDetails(entry.book) { details[entry.id] = draft } else { failed += 1 }
                highlightImport?.phase = .working(looked: index + 1, toLookUp: newEntries.count)
            }
        }
        do {
            try store.apply(review.plan, inSpace: space.folder, subfolder: review.folder, details: details)
            highlightsVersion += 1
            reload()
            highlightImport?.phase = .done(summary: review.plan.summary, failed: failed)
        } catch {
            highlightImport?.phase = .review
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t import the highlights. Nothing was changed; try again."))
        }
    }

    /// The first Open Library result with the same title, and its cover. Nil when there is
    /// none, offline, or Open Library did not answer.
    private func lookUpDetails(_ book: ImportedBook) async -> BookDraft? {
        let query = ([book.title] + book.authors.prefix(1)).joined(separator: " ")
        guard let results = try? await bookLookup.search(query),
              let match = results.first(where: { HighlightImport.isSameTitle($0.title, book.title) }) else { return nil }
        var cover: Data?
        if let id = match.coverID { cover = try? await bookLookup.cover(id, size: .large) }
        return OpenLibrary.draft(from: match, cover: cover)
    }

    // MARK: Reading

    /// Every book with its highlights, read off the main thread, for the Reading place.
    func readingShelf() async -> [LibraryBook] {
        guard let store else { return [] }
        let books = snapshot.items.filter { $0.kind == .book }
        return await Task.detached(priority: .userInitiated) {
            books.map { LibraryBook(item: $0, highlights: store.readHighlights($0)) }
        }.value
    }
}
