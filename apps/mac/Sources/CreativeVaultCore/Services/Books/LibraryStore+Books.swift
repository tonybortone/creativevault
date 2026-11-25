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

    /// Every highlight of a book, read from `highlights.md`. Empty when it has none, and while
    /// the file is not on this Mac yet (it is asked for).
    public func readHighlights(_ item: SavedItem) -> [Highlight] {
        readSaveText(item).map(HighlightsMarkdown.parse) ?? []
    }

    /// Writes a book's highlights whole, where the book is now, then its `save.json` with
    /// `editedAt`. A book no longer in the library throws `notFound`.
    @discardableResult
    public func updateHighlights(_ item: SavedItem, _ highlights: [Highlight], now: Date = Date()) throws -> SavedItem {
        guard item.kind == .book else { throw LibraryError.missingText }
        guard let item = locate(item) else { throw LibraryError.notFound(item.title) }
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

    /// Writes a book's title and details. The header of `highlights.md` follows the title and
    /// the authors; its highlights are kept as they are, and a file not on this Mac yet is
    /// never written over.
    @discardableResult
    public func updateBook(_ item: SavedItem, title: String, info: Save.BookInfo, now: Date = Date()) throws -> SavedItem {
        guard item.kind == .book else { throw LibraryError.missingText }
        guard let item = locate(item) else { throw LibraryError.notFound(item.title) }
        var save = item.save
        let oldTitle = save.displayTitle
        let oldAuthors = save.book?.authorList ?? []
        save.title = BookDraft.title(title)
        save.book = info
        save.editedAt = ISODate.parse(ISODate.format(now)) ?? now
        save.space = item.spaceFolder
        try save.validate()
        if save.displayTitle != oldTitle || info.authorList != oldAuthors, let text = readSaveText(item) {
            let markdown = HighlightsMarkdown.render(title: save.displayTitle, authors: info.authorList, highlights: HighlightsMarkdown.parse(text))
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
