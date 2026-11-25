import AppKit
import CreativeVaultCore
import SwiftUI
import UniformTypeIdentifiers

/// An import of highlights, from reading the file to how it went.
struct HighlightImportReview {
    enum Phase: Equatable {
        /// Reading the files and the books they go to, off the main thread.
        case reading
        case review
        /// Looking up `looked` of `toLookUp` new books on Open Library. Cancel stops it, and
        /// nothing is written.
        case working(looked: Int, toLookUp: Int)
        /// Writing the books and highlights.
        case writing
        /// `skipped` books were left as they were: their highlights are not on this Mac yet.
        case done(summary: String, failed: Int, skipped: Int)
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

    /// The book's highlights, read from `highlights.md`, and whether they can be changed here:
    /// not while the file is still downloading, or larger than a book holds.
    func bookHighlights(of item: SavedItem) -> (highlights: [Highlight], availability: HighlightsAvailability) {
        store?.highlightsState(snapshot.item(id: item.id) ?? item) ?? ([], .ready)
    }

    /// One change to the highlights, made to the file as it is now (another Mac may have
    /// changed it). Returns the highlights after it, or nil when it could not be written.
    /// `undoName` lets ⌘Z make the opposite change, again to the file as it is then.
    @discardableResult
    func editHighlights(_ item: SavedItem, _ edit: HighlightEdit, undoName: String? = nil) -> [Highlight]? {
        guard let store else { return nil }
        let current = snapshot.item(id: item.id) ?? item
        do {
            let change = try store.editHighlights(current, edit)
            replace(change.item)
            highlightsVersion += 1
            if let undoName, change.after != change.before {
                let undo = edit.inverse(before: change.before, after: change.after)
                registerUndo(undoName) { model in
                    if let book = model.item(id: item.id) { model.editHighlights(book, undo, undoName: undoName) }
                }
            }
            return change.after
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save the highlights of \u{201C}\(current.title)\u{201D}. Try again."))
            return nil
        }
    }

    /// Writes what the book page changed since `base`; every other field stays as the book is
    /// now. Returns the book as written, or nil when nothing was or it failed.
    @discardableResult
    func updateBook(_ item: SavedItem, from base: BookFields, to mine: BookFields) -> SavedItem? {
        guard let store, base != mine else { return nil }
        let current = snapshot.item(id: item.id) ?? item
        do {
            let updated = try store.updateBook(current, from: base, to: mine)
            replace(updated)
            highlightsVersion += 1
            return updated
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save the details of \u{201C}\(current.title)\u{201D}. Try again."))
            return nil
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

    /// Reads the files and shows what they hold, off the main thread, however large. Nothing
    /// is written until Import.
    func importHighlights(_ urls: [URL], into space: Space? = nil) {
        guard let store else { return }
        importTask?.cancel()
        let place = space.map { ($0, nil as String?) } ?? bookPlace
        highlightImport = HighlightImportReview(
            files: urls.map(\.lastPathComponent),
            source: nil,
            plan: ImportPlan(source: nil, entries: []),
            space: place?.space ?? snapshot.spaces.first,
            folder: place?.folder,
            phase: .reading
        )
        withCVAnimation { dialog = .importHighlights }
        let books = snapshot.items.filter { $0.kind == .book }
        importTask = Task { @MainActor in
            let read = await Self.readImport(urls, books: books, store: store)
            guard !Task.isCancelled, highlightImport?.phase == .reading else { return }
            if !read.unreadable.isEmpty {
                let names = read.unreadable
                showError("\(names.joined(separator: ", ")) \(names.count == 1 ? "isn\u{2019}t" : "aren\u{2019}t") a Kindle My Clippings.txt or a Readwise CSV export, so nothing was imported from \(names.count == 1 ? "it" : "them").")
            }
            guard let plan = read.plan, !plan.isEmpty else {
                if read.unreadable.isEmpty { show(Toast(style: .info, message: "No highlights were found in that file.")) }
                closeImport()
                return
            }
            highlightImport?.files = urls.map(\.lastPathComponent).filter { !read.unreadable.contains($0) }
            highlightImport?.source = read.sources.count == 1 ? read.sources.first : nil
            highlightImport?.plan = plan
            highlightImport?.phase = .review
            if launchImportConfirm {
                launchImportConfirm = false
                performImport(lookUp: false)
            }
        }
    }

    /// The files read, and the plan against the books as they are: away from the main thread,
    /// stopping between files and books when cancelled.
    nonisolated static func readImport(_ urls: [URL], books: [SavedItem], store: LibraryStore) async -> (plan: ImportPlan?, sources: Set<HighlightSource>, unreadable: [String]) {
        var imported: [ImportedBook] = []
        var sources: Set<HighlightSource> = []
        var unreadable: [String] = []
        for url in urls {
            if Task.isCancelled { return (nil, sources, unreadable) }
            do {
                let read = try HighlightImport.read(url)
                imported += read.books
                sources.insert(read.source)
            } catch {
                unreadable.append(url.lastPathComponent)
            }
        }
        guard !imported.isEmpty else { return (nil, sources, unreadable) }
        var shelf: [LibraryBook] = []
        for book in books {
            if Task.isCancelled { return (nil, sources, unreadable) }
            shelf.append(store.libraryBook(book))
        }
        return (HighlightImport.plan(imported, library: shelf, source: sources.first), sources, unreadable)
    }

    /// Writes the import, once: a second Import while it runs does nothing. With `lookUp`, the
    /// new books are searched on Open Library first, four at a time, each taking the details
    /// and cover of a result with the same title; Cancel stops the lookups and writes nothing.
    /// The writing runs off the main thread and merges with every book as it is then, so a
    /// retry after a failure never adds anything twice.
    func performImport(lookUp: Bool) {
        guard let store, let review = highlightImport, review.phase == .review, let space = review.space else { return }
        let newEntries = review.plan.entries.filter { $0.existing == nil }
        let toLookUp = lookUp ? newEntries : []
        highlightImport?.phase = toLookUp.isEmpty ? .writing : .working(looked: 0, toLookUp: toLookUp.count)
        importTask = Task { @MainActor in
            var details: [String: BookDraft] = [:]
            var failed = 0
            if !toLookUp.isEmpty {
                (details, failed) = await lookUpAll(toLookUp)
                guard !Task.isCancelled, highlightImport != nil else { return }
            }
            highlightImport?.phase = .writing
            let plan = review.plan
            let folder = review.folder
            let outcome = await Task.detached(priority: .userInitiated) {
                Result { try store.apply(plan, inSpace: space.folder, subfolder: folder, details: details) }
            }.value
            highlightsVersion += 1
            reload()
            switch outcome {
            case .success(let result):
                highlightImport?.phase = .done(summary: result.summary, failed: failed, skipped: result.skipped)
            case .failure(let error):
                highlightImport?.phase = .review
                showError(Self.message(for: error, otherwise: "Couldn\u{2019}t import every highlight. Try again: nothing already imported is added twice."))
            }
        }
    }

    /// Cancel, Esc or Done: stops reading or looking up, and closes the dialog. Writing that
    /// has begun finishes, safely, on its own.
    func closeImport() {
        if highlightImport?.phase != .writing { importTask?.cancel() }
        importTask = nil
        if case .importHighlights? = dialog { withCVAnimation { dialog = nil } }
        highlightImport = nil
    }

    /// The Open Library details of each new book, four searches at a time.
    private func lookUpAll(_ entries: [ImportPlan.Entry]) async -> ([String: BookDraft], Int) {
        let lookup = bookLookup
        var details: [String: BookDraft] = [:]
        var failed = 0
        var looked = 0
        await withTaskGroup(of: (String, BookDraft?).self) { group in
            var next = 0
            while next < min(4, entries.count) {
                let entry = entries[next]
                group.addTask { (entry.id, await Self.lookUpDetails(entry.book, lookup: lookup)) }
                next += 1
            }
            while let (id, draft) = await group.next() {
                if Task.isCancelled { group.cancelAll(); break }
                if let draft { details[id] = draft } else { failed += 1 }
                looked += 1
                highlightImport?.phase = .working(looked: looked, toLookUp: entries.count)
                if next < entries.count {
                    let entry = entries[next]
                    group.addTask { (entry.id, await Self.lookUpDetails(entry.book, lookup: lookup)) }
                    next += 1
                }
            }
        }
        return (details, failed)
    }

    /// The first Open Library result with the same title, and its cover within 10 seconds.
    /// Nil when there is none, offline, or Open Library did not answer.
    nonisolated private static func lookUpDetails(_ book: ImportedBook, lookup: any BookLookup) async -> BookDraft? {
        let query = ([book.title] + book.authors.prefix(1)).joined(separator: " ")
        guard let results = try? await lookup.search(query),
              let match = results.first(where: { HighlightImport.isSameTitle($0.title, book.title) }) else { return nil }
        var cover: Data?
        if let id = match.coverID {
            cover = await Deadline.value(within: 10) { try? await lookup.cover(id, size: .large) }
        }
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
