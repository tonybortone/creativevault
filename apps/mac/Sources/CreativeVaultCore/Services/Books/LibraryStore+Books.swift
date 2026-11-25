import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What a new book starts with: typed by hand, or filled from an Open Library result.
public struct BookDraft: Sendable, Hashable {
    public var title: String
    public var authors: [String]
    public var year: Int?
    public var isbn: String?
    public var openLibrary: String?
    public var pages: Int?
    public var status: BookStatus
    /// The cover as it was downloaded or dropped, any picture. It is kept as `cover.jpg`.
    public var cover: Data?

    public init(title: String, authors: [String] = [], year: Int? = nil, isbn: String? = nil, openLibrary: String? = nil, pages: Int? = nil, status: BookStatus = .toRead, cover: Data? = nil) {
        self.title = title
        self.authors = authors
        self.year = year
        self.isbn = isbn
        self.openLibrary = openLibrary
        self.pages = pages
        self.status = status
        self.cover = cover
    }

    /// The details as `save.json` holds them, with anything the schema refuses left out.
    var info: Save.BookInfo {
        let names = authors
            .map { HighlightsMarkdown.oneLine($0) }
            .filter { (1...200).contains($0.unicodeScalars.count) }
            .prefix(Save.Limits.bookAuthors)
        var info = Save.BookInfo(authors: names.isEmpty ? nil : Array(names), year: year)
        info.readingStatus = status
        info.isbn = isbn.map(Self.isbnDigits).flatMap { Save.BookInfo.isISBN($0) ? $0 : nil }
        info.openLibrary = openLibrary.flatMap { Save.BookInfo.isOpenLibraryID($0) ? $0 : nil }
        info.pages = pages.flatMap { $0 > 0 ? $0 : nil }
        return info
    }

    /// "978-0-7352-1129-2" is 9780735211292; an x at the end of an ISBN 10 is X.
    static func isbnDigits(_ value: String) -> String {
        value.uppercased().filter { $0.isASCII && ($0.isNumber || $0 == "X") }
    }

    /// The title cut to what `save.json` holds, never empty.
    public var cleanTitle: String { BookDraft.title(title) }

    static func title(_ value: String) -> String {
        let line = HighlightsMarkdown.oneLine(value)
        guard !line.isEmpty else { return "Untitled book" }
        return String(String.UnicodeScalarView(line.unicodeScalars.prefix(200)))
    }
}

/// A book's cover as a JPEG: kept as it is when it is one, else drawn again as one, at most
/// 1600 pixels on its long side. Nil for bytes that are no picture.
public enum BookCover {
    public static let maxPixels = 1600

    public static func jpeg(from data: Data) -> Data? {
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        let isJPEG = data.starts(with: [0xFF, 0xD8, 0xFF])
        if isJPEG, data.count <= 4_000_000, CGImageSourceCreateImageAtIndex(source, 0, nil) != nil { return data }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

/// Books in the library folder: a save folder with `save.json`, `highlights.md` (the single
/// truth of the highlights) and `cover.jpg` when there is one. Written through the same staged,
/// coordinated paths as every save, the file first and `save.json` last.
extension LibraryStore {
    /// The address a book names as its source. Books come from no website.
    public static let bookSourceURL = "file:book"

    /// A new book in a space, or in one of its folders, with its highlights.
    @discardableResult
    public func createBook(_ draft: BookDraft, highlights: [Highlight] = [], inSpace space: String, subfolder: String? = nil, now: Date = Date()) throws -> SavedItem {
        let info = draft.info
        let save = Save(
            id: ULID.make(date: now),
            kind: .book,
            title: draft.cleanTitle,
            source: Save.Source(url: Self.bookSourceURL, domain: Self.localDomain),
            space: space,
            createdAt: now,
            book: info,
            editedAt: ISODate.parse(ISODate.format(now)) ?? now
        )
        let markdown = HighlightsMarkdown.render(title: save.title, authors: info.authorList, highlights: highlights)
        return try write(save, files: SaveFilesPayload(text: markdown, bookCover: draft.cover), subfolder: subfolder)
    }

    /// Every highlight of a book, read from `highlights.md`, for showing. Empty when it has none,
    /// and while the file is not on this Mac yet (it is asked for). Never the start of a change:
    /// changes read through `highlightsForChange`, which refuses a file it cannot read whole.
    public func readHighlights(_ item: SavedItem) -> [Highlight] {
        readSaveText(item).map(HighlightsMarkdown.parse) ?? []
    }

    /// Where a book's highlights are, or would be: `files.text`, else `highlights.md`.
    public func highlightsURL(_ item: SavedItem) -> URL {
        item.textURL ?? item.folderURL.appendingPathComponent(item.save.files?.text ?? TextFiles.highlights)
    }

    /// Whether the highlights can be changed now: on this Mac, and whole.
    public func highlightsAvailability(_ item: SavedItem) -> HighlightsAvailability {
        highlightsState(item).availability
    }

    /// The highlights for the book page, read once, and whether they can be changed. A file
    /// too long to change still shows what a read finds; one not on this Mac shows none.
    public func highlightsState(_ item: SavedItem) -> (highlights: [Highlight], availability: HighlightsAvailability) {
        do {
            return (try highlightsForChange(item), .ready)
        } catch LibraryError.notOnThisMac {
            return ([], .notOnThisMac)
        } catch {
            return (readHighlights(item), .tooLong)
        }
    }

    /// Every highlight, read whole from the file as it is now, to change. Throws `notOnThisMac`
    /// while the file is in iCloud or Dropbox only (it is asked for), and `textTooLong` for a
    /// file over 5 MB, which a read would cut short. No file is no highlights.
    func highlightsForChange(_ item: SavedItem) throws -> [Highlight] {
        let url = highlightsURL(item)
        switch probe.state(of: url) {
        case .missing:
            return []
        case .notDownloaded, .downloading:
            probe.requestDownload(url)
            throw LibraryError.notOnThisMac(item.title)
        case .local:
            break
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > TextFiles.limit(for: .book) {
            throw LibraryError.textTooLong(name: item.title, limitMB: TextFiles.limit(for: .book) / 1_000_000)
        }
        var data = Data()
        try FileCoordination.read(url) { source in data = try Data(contentsOf: source) }
        guard data.count <= TextFiles.limit(for: .book) else {
            throw LibraryError.textTooLong(name: item.title, limitMB: TextFiles.limit(for: .book) / 1_000_000)
        }
        return HighlightsMarkdown.parse(Self.withoutByteOrderMark(String(decoding: data, as: UTF8.self)))
    }

    /// A book of the library with its highlights, for an import plan. `complete` is false when
    /// they cannot be read whole now; such a book waits.
    public func libraryBook(_ item: SavedItem) -> LibraryBook {
        do {
            return LibraryBook(item: item, highlights: try highlightsForChange(item))
        } catch {
            return LibraryBook(item: item, highlights: readHighlights(item), complete: false)
        }
    }

    /// One change to a book's highlights, made to the file as it is now, where the book is now.
    /// Nothing is written when it changes nothing. A book no longer in the library throws
    /// `notFound`; a file not on this Mac, or too long, is never written over.
    @discardableResult
    public func editHighlights(_ item: SavedItem, _ edit: HighlightEdit, now: Date = Date()) throws -> HighlightChange {
        guard item.kind == .book else { throw LibraryError.missingText }
        guard let item = locate(item) else { throw LibraryError.notFound(item.title) }
        let before = try highlightsForChange(item)
        let after = edit.apply(to: before)
        guard after != before else { return HighlightChange(item: item, before: before, after: after) }
        return HighlightChange(item: try writeHighlights(item, after, now: now), before: before, after: after)
    }

    /// Writes a book's highlights whole, where the book is now, then its `save.json` with
    /// `editedAt`. Only when the file there can be read whole: one not on this Mac yet, or too
    /// long, throws and stays as it is. A book no longer in the library throws `notFound`.
    @discardableResult
    public func updateHighlights(_ item: SavedItem, _ highlights: [Highlight], now: Date = Date()) throws -> SavedItem {
        guard item.kind == .book else { throw LibraryError.missingText }
        guard let item = locate(item) else { throw LibraryError.notFound(item.title) }
        _ = try highlightsForChange(item)
        return try writeHighlights(item, highlights, now: now)
    }

    /// Writes `highlights.md` and then `save.json`, for a book just located.
    func writeHighlights(_ item: SavedItem, _ highlights: [Highlight], now: Date) throws -> SavedItem {
        var save = item.save
        let markdown = HighlightsMarkdown.render(title: save.displayTitle, authors: save.book?.authorList ?? [], highlights: highlights)
        if TextFiles.tooLong(markdown, for: .book) {
            throw LibraryError.textTooLong(name: item.title, limitMB: TextFiles.limit(for: .book) / 1_000_000)
        }
        save.editedAt = ISODate.parse(ISODate.format(now)) ?? now
        var files = save.files ?? Save.Files()
        files.text = TextFiles.highlights
        save.files = files
        save.space = item.spaceFolder
        try save.validate()
        try place(text: markdown, at: item.folderURL.appendingPathComponent(TextFiles.highlights))
        return try rewrite(item, save)
    }

    /// Writes a book's title and details as given. The header of `highlights.md` follows the
    /// title and the authors; its highlights are kept as they are, and a file not on this Mac
    /// yet, or too long, is never written over: only `save.json` changes then.
    @discardableResult
    public func updateBook(_ item: SavedItem, title: String, info: Save.BookInfo, now: Date = Date()) throws -> SavedItem {
        guard item.kind == .book else { throw LibraryError.missingText }
        guard let item = locate(item) else { throw LibraryError.notFound(item.title) }
        return try writeBook(item, BookFields(title: title, info: info), now: now)
    }

    /// The book page's change: each field the person changed since `base`, every other field as
    /// the book is now, so a change made on another Mac in the meantime stays. Nothing is
    /// written when nothing changed.
    @discardableResult
    public func updateBook(_ item: SavedItem, from base: BookFields, to mine: BookFields, now: Date = Date()) throws -> SavedItem {
        guard item.kind == .book else { throw LibraryError.missingText }
        guard let item = locate(item) else { throw LibraryError.notFound(item.title) }
        let theirs = BookFields(item)
        var merged = BookFields.merged(base: base, mine: mine, theirs: theirs)
        merged.title = BookDraft.title(merged.title)
        guard merged != theirs else { return item }
        return try writeBook(item, merged, now: now)
    }

    private func writeBook(_ item: SavedItem, _ fields: BookFields, now: Date) throws -> SavedItem {
        var save = item.save
        let oldTitle = save.displayTitle
        let oldAuthors = save.book?.authorList ?? []
        save.title = BookDraft.title(fields.title)
        save.book = fields.info
        save.editedAt = ISODate.parse(ISODate.format(now)) ?? now
        save.space = item.spaceFolder
        try save.validate()
        if save.displayTitle != oldTitle || fields.info.authorList != oldAuthors,
           let highlights = try? highlightsForChange(item),
           probe.state(of: highlightsURL(item)) == .local {
            let markdown = HighlightsMarkdown.render(title: save.displayTitle, authors: fields.info.authorList, highlights: highlights)
            try place(text: markdown, at: item.folderURL.appendingPathComponent(TextFiles.highlights))
            var files = save.files ?? Save.Files()
            files.text = TextFiles.highlights
            save.files = files
        }
        return try rewrite(item, save)
    }

    /// Puts a cover on a book, as `cover.jpg`, in place of any it had.
    @discardableResult
    public func setBookCover(_ item: SavedItem, data: Data) throws -> SavedItem {
        guard item.kind == .book, let jpeg = BookCover.jpeg(from: data) else { throw LibraryError.writeFailed(TextFiles.bookCover) }
        guard let item = locate(item) else { throw LibraryError.notFound(item.title) }
        try place(at: item.folderURL.appendingPathComponent(TextFiles.bookCover)) { staged in try jpeg.write(to: staged) }
        var save = item.save
        var files = save.files ?? Save.Files()
        files.preview = TextFiles.bookCover
        save.files = files
        return try rewrite(item, save)
    }
}
