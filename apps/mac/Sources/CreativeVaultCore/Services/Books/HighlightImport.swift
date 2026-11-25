import Foundation

/// A book read from an export, with its highlights in the file's order.
public struct ImportedBook: Hashable, Sendable {
    public var title: String
    public var authors: [String]
    public var highlights: [Highlight]

    public init(title: String, authors: [String], highlights: [Highlight]) {
        self.title = title
        self.authors = authors
        self.highlights = highlights
    }
}

/// Where a file of highlights comes from.
public enum HighlightSource: String, Sendable, Hashable {
    /// `My Clippings.txt`, written by Kindle e readers.
    case kindle
    /// The CSV export of readwise.io.
    case readwise

    public var name: String {
        switch self {
        case .kindle: "Kindle"
        case .readwise: "Readwise"
        }
    }
}

// MARK: Kindle

/// Kindle's `My Clippings.txt`: entries between lines of ten equals signs, each with the title
/// and authors, a line saying what it is (highlight, note, bookmark or clip), where it is and
/// when it was added, a blank line and the text. Bookmarks are skipped; a note goes with the
/// highlight at its location, or stays a note of its own.
public enum KindleClippings {
    enum EntryKind { case highlight, note, bookmark }

    struct Entry {
        var title: String
        var authors: [String]
        var kind: EntryKind
        var page: String?
        var location: String?
        var added: String?
        var text: String
    }

    public static func parse(_ text: String) -> [ImportedBook] {
        let normal = TextFiles.normaliseLineEnds(text).replacingOccurrences(of: "\u{FEFF}", with: "")
        var entries: [Entry] = []
        for chunk in normal.components(separatedBy: "==========") {
            var lines = chunk.components(separatedBy: "\n")
            while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
            guard lines.count >= 2 else { continue }
            let meta = lines[1].trimmingCharacters(in: .whitespaces)
            guard meta.hasPrefix("-") else { continue }
            let (title, authors) = titleAndAuthors(lines[0])
            guard !title.isEmpty else { continue }
            let body = lines.dropFirst(2).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let kind = entryKind(meta)
            guard kind != .bookmark, !body.isEmpty, !isClippingLimit(body) else { continue }
            entries.append(Entry(title: title, authors: authors, kind: kind, page: match(meta, pagePattern),
                                 location: match(meta, locationPattern), added: day(meta), text: body))
        }
        return group(entries)
    }

    /// "page 27", "Seite 27", "página 27", "pagina 27".
    static let pagePattern = #"(?i)(?<![\p{L}])(?:page|seite|página|pagina)\s+([^\s|]+)"#
    /// "Location 401-403", "Position 401", "emplacement 401", "posición 401", "posizione 401", "posição 401".
    static let locationPattern = #"(?i)(?<![\p{L}])(?:location|loc\.|position|emplacement|posición|posizione|posição)\s+([^\s|]+)"#

    /// Kindle's "<You have reached the clipping limit for this item>", which is no passage.
    static func isClippingLimit(_ body: String) -> Bool {
        guard body.hasPrefix("<"), body.hasSuffix(">"), !body.contains("\n") else { return false }
        let lower = body.lowercased()
        return lower.contains("clipping limit") || lower.contains("limit") || lower.contains("límite") || lower.contains("limite")
    }

    static func entryKind(_ meta: String) -> EntryKind {
        let lower = meta.lowercased()
        if lower.contains("bookmark") || lower.contains("lesezeichen") || lower.contains("marque-page") || lower.contains("segnalibro") { return .bookmark }
        if ["your note", "ihre notiz", "votre note", "la tua nota", "tu nota", "sua nota"].contains(where: lower.contains) { return .note }
        return .highlight
    }

    /// Books in the order they first appear, each with its highlights and notes.
    static func group(_ entries: [Entry]) -> [ImportedBook] {
        var order: [String] = []
        var byBook: [String: [Entry]] = [:]
        for entry in entries {
            let key = HighlightImport.titleKey(entry.title) + "|" + entry.authors.map(HighlightImport.titleKey).joined(separator: ";")
            if byBook[key] == nil { order.append(key) }
            byBook[key, default: []].append(entry)
        }
        return order.compactMap { key in
            guard let entries = byBook[key], let first = entries.first else { return nil }
            return ImportedBook(title: first.title, authors: first.authors, highlights: highlights(of: entries))
        }
    }

    /// A book's highlights: the same passage once; a passage made longer on the Kindle (the
    /// same start, more words) keeps only the longer one, where the first one was; each note
    /// with the highlight at its location, or on its own where it was made.
    static func highlights(of entries: [Entry]) -> [Highlight] {
        // Each highlight with the place in the file where it first appeared, its words once
        // normalised, and indexes by key and by first location, so thousands stay quick.
        var list: [(highlight: Highlight, position: Int)] = []
        var words: [String] = []
        var byKey: [String: Int] = [:]
        var byStart: [Int: [Int]] = [:]
        for (position, entry) in entries.enumerated() where entry.kind == .highlight {
            let new = Highlight(text: entry.text, page: entry.page, location: entry.location, added: entry.added)
            let key = new.dedupeKey
            if byKey[key] != nil { continue }
            let normal = Highlight.normalised(new.text)
            let start = Highlight.leadingNumber(new.location)
            if let start, let index = byStart[start]?.first(where: { normal.contains(words[$0]) || words[$0].contains(normal) }) {
                if normal.count > words[index].count {
                    byKey[list[index].highlight.dedupeKey] = nil
                    list[index].highlight = new
                    words[index] = normal
                    byKey[key] = index
                }
                continue
            }
            list.append((new, position))
            words.append(normal)
            byKey[key] = list.count - 1
            if let start { byStart[start, default: []].append(list.count - 1) }
        }
        // For each location, the last highlight whose range holds it.
        var cover: [Int: Int] = [:]
        for (index, item) in list.enumerated() where !item.highlight.text.isEmpty {
            guard let location = item.highlight.location, let range = bounds(location), range.count <= 2000 else { continue }
            for point in range { cover[point] = index }
        }
        var noteKeys: Set<String> = []
        for (position, entry) in entries.enumerated() where entry.kind == .note {
            if let point = Highlight.leadingNumber(entry.location), let index = cover[point] {
                let old = list[index].highlight.note
                if old?.contains(entry.text) != true { list[index].highlight.note = old.map { $0 + "\n" + entry.text } ?? entry.text }
                continue
            }
            let alone = Highlight(text: "", note: entry.text, page: entry.page, location: entry.location, added: entry.added)
            if noteKeys.insert(alone.dedupeKey).inserted { list.append((alone, position)) }
        }
        return list.sorted { $0.position < $1.position }.map(\.highlight)
    }

    /// Whether a location range ("401-403") holds a location ("403").
    static func contains(_ range: String?, _ location: String?) -> Bool {
        guard let range, let location, let point = Highlight.leadingNumber(location), let bounds = bounds(range) else { return false }
        return bounds.contains(point)
    }

    /// "401-403" is 401...403; "1234-56" is 1234...1256, as Kindle shortens it.
    static func bounds(_ range: String) -> ClosedRange<Int>? {
        let parts = range.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = parts.first, let start = Int(first) else { return nil }
        guard parts.count == 2, var end = Int(parts[1]) else { return start...start }
        if end < start, parts[1].count < first.count, let full = Int(first.prefix(first.count - parts[1].count) + parts[1]) { end = full }
        return start...max(start, end)
    }

    /// The title and authors of an entry: `Sapiens (A Brief History) (Harari, Yuval Noah)` is
    /// "Sapiens (A Brief History)" by Yuval Noah Harari. Several authors are split by `;`, and
    /// "Last, First" becomes "First Last". Brackets that hold only a number are part of the title.
    public static func titleAndAuthors(_ line: String) -> (title: String, authors: [String]) {
        let trimmed = line.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")") else { return (trimmed, []) }
        var depth = 0
        var open: String.Index?
        var index = trimmed.endIndex
        while index > trimmed.startIndex {
            index = trimmed.index(before: index)
            if trimmed[index] == ")" { depth += 1 }
            if trimmed[index] == "(" {
                depth -= 1
                if depth == 0 { open = index; break }
            }
        }
        guard let open else { return (trimmed, []) }
        let inner = trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)].trimmingCharacters(in: .whitespaces)
        let title = trimmed[..<open].trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, !inner.isEmpty, !inner.allSatisfy({ $0.isNumber || $0.isWhitespace }) else { return (trimmed, []) }
        let authors = inner.split(separator: ";").map { flip(String($0).trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
        return (title, authors)
    }

    /// "Harari, Yuval Noah" is "Yuval Noah Harari".
    static func flip(_ name: String) -> String {
        let parts = name.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return name }
        return "\(parts[1]) \(parts[0])"
    }

    static func match(_ text: String, _ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let found = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(found.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static let months: [String: Int] = {
        var table: [String: Int] = [:]
        let names: [[String]] = [
            ["january", "jan", "januar", "janvier", "enero", "gennaio", "janeiro"],
            ["february", "feb", "februar", "février", "fevrier", "febrero", "febbraio", "fevereiro"],
            ["march", "mar", "märz", "maerz", "mars", "marzo", "março", "marco"],
            ["april", "apr", "avril", "abril", "aprile"],
            ["may", "mai", "mayo", "maggio", "maio"],
            ["june", "jun", "juni", "juin", "junio", "giugno", "junho"],
            ["july", "jul", "juli", "juillet", "julio", "luglio", "julho"],
            ["august", "aug", "août", "aout", "agosto"],
            ["september", "sep", "sept", "septembre", "septiembre", "setiembre", "settembre", "setembro"],
            ["october", "oct", "oktober", "octobre", "octubre", "ottobre", "outubro"],
            ["november", "nov", "novembre", "noviembre", "novembro"],
            ["december", "dec", "dezember", "décembre", "decembre", "diciembre", "dicembre", "dezembro"],
        ]
        for (index, words) in names.enumerated() { for word in words { table[word] = index + 1 } }
        return table
    }()

    /// The words before the date, in the languages a Kindle writes.
    static let addedMarkers = ["added on", "hinzugefügt am", "ajouté le", "añadido el", "agregado el", "aggiunto in data", "aggiunto il", "adicionado em", "adicionado:", "adicionado"]

    /// The day in "Added on Monday, 3 March 2025 21:14:13", "Added on Tuesday, March 4, 2025
    /// 9:02:11 PM", "Hinzugefügt am Montag, 3. März 2025" or "Añadido el miércoles, 5 de marzo
    /// de 2025", as YYYY-MM-DD. Nil when there is none.
    static func day(_ meta: String) -> String? {
        guard let added = addedMarkers.lazy.compactMap({ meta.range(of: $0, options: .caseInsensitive) }).first.map({ String(meta[$0.upperBound...]) }) else { return nil }
        if let iso = match(added, #"(\d{4}-\d{2}-\d{2})"#) { return iso }
        let tokens = added.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let monthIndex = tokens.firstIndex(where: { months[$0] != nil }), let month = months[tokens[monthIndex]],
              let year = tokens.compactMap({ $0.count == 4 ? Int($0) : nil }).first else { return nil }
        func dayNumber(_ index: Int) -> Int? {
            guard tokens.indices.contains(index), tokens[index].count <= 2, let value = Int(tokens[index]), (1...31).contains(value) else { return nil }
            return value
        }
        guard let day = dayNumber(monthIndex + 1) ?? dayNumber(monthIndex - 1) ?? dayNumber(monthIndex - 2) else { return nil }
        let text = String(format: "%04d-%02d-%02d", year, month, day)
        return Save.BookInfo.isDay(text) ? text : nil
    }
}

// MARK: Readwise

/// The CSV export of readwise.io: one row per highlight with its book, author, note, where it
/// is and when it was made. Rows are grouped by book, the same passage once.
public enum ReadwiseCSV {
    public static func parse(_ text: String) -> [ImportedBook] {
        var all = rows(text)
        guard !all.isEmpty else { return [] }
        let header = all.removeFirst().map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        func column(_ name: String) -> Int? { header.firstIndex(of: name) }
        guard let textColumn = column("highlight"), let titleColumn = column("book title") else { return [] }
        let authorColumn = column("book author"), noteColumn = column("note")
        let typeColumn = column("location type"), locationColumn = column("location"), dateColumn = column("highlighted at")

        var order: [String] = []
        var books: [String: ImportedBook] = [:]
        var seen: [String: Set<String>] = [:]
        for row in all {
            func field(_ index: Int?) -> String {
                guard let index, row.indices.contains(index) else { return "" }
                return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let title = field(titleColumn)
            let passage = field(textColumn)
            let note = field(noteColumn)
            guard !title.isEmpty, !passage.isEmpty || !note.isEmpty else { continue }
            let authors = splitAuthors(field(authorColumn))
            var highlight = Highlight(text: passage, note: note.isEmpty ? nil : note)
            let location = field(locationColumn)
            if !location.isEmpty {
                switch field(typeColumn).lowercased() {
                case "page": highlight.page = location
                case "location": highlight.location = location
                default: break
                }
            }
            let date = String(field(dateColumn).prefix(10))
            if Save.BookInfo.isDay(date) { highlight.added = date }
            let key = HighlightImport.titleKey(title) + "|" + authors.map(HighlightImport.titleKey).joined(separator: ";")
            if books[key] == nil {
                order.append(key)
                books[key] = ImportedBook(title: title, authors: authors, highlights: [])
            }
            if seen[key, default: []].insert(highlight.dedupeKey).inserted {
                books[key]?.highlights.append(highlight)
            }
        }
        return order.compactMap { books[$0] }
    }

    /// "Steven D. Levitt, Stephen J. Dubner", "A and B", "A & B", "A; B".
    static func splitAuthors(_ field: String) -> [String] {
        field.replacingOccurrences(of: " and ", with: ",").replacingOccurrences(of: " & ", with: ",").replacingOccurrences(of: ";", with: ",")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// RFC 4180 rows: fields in quotes may hold commas, line breaks and doubled quotes. CR LF,
    /// LF and a byte order mark are all read.
    static func rows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var quoted = false
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }
        var index = 0
        func endField() { row.append(String(field)); field = String.UnicodeScalarView() }
        func endRow() {
            endField()
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
            row = []
        }
        while index < scalars.count {
            let scalar = scalars[index]
            if quoted {
                if scalar == "\"" {
                    if index + 1 < scalars.count, scalars[index + 1] == "\"" { field.append("\""); index += 1 } else { quoted = false }
                } else if scalar == "\r", index + 1 < scalars.count, scalars[index + 1] == "\n" {
                    field.append("\n"); index += 1
                } else {
                    field.append(scalar)
                }
            } else {
                switch scalar {
                case "\"" where field.isEmpty: quoted = true
                case ",": endField()
                case "\r":
                    if index + 1 < scalars.count, scalars[index + 1] == "\n" { index += 1 }
                    endRow()
                case "\n": endRow()
                default: field.append(scalar)
                }
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}

// MARK: Plan

/// A book already in the library, with its highlights.
public struct LibraryBook: Sendable {
    public var item: SavedItem
    public var highlights: [Highlight]
    /// False when its `highlights.md` is not on this Mac yet, or too long to read whole: an
    /// import leaves such a book as it is and says so.
    public var complete: Bool

    public init(item: SavedItem, highlights: [Highlight], complete: Bool = true) {
        self.item = item
        self.highlights = highlights
        self.complete = complete
    }
}

/// "12 books, 340 highlights, 2 updated, 3 already there", or "Nothing new: all 8 highlights
/// are already there".
public enum ImportSummary {
    public static func text(books: Int, added: Int, updated: Int, alreadyThere: Int) -> String {
        if added == 0, updated == 0, alreadyThere > 0 {
            return "Nothing new: all \(plural(alreadyThere, "highlight")) \(alreadyThere == 1 ? "is" : "are") already there"
        }
        var text = "\(plural(books, "book")), \(plural(added, "highlight"))"
        if updated > 0 { text += ", \(updated) updated" }
        if alreadyThere > 0 { text += ", \(alreadyThere) already there" }
        return text
    }

    static func plural(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }
}

/// What an import will do, before anything is written: for each book in the file, the book in
/// the library it goes to (or none: a new book) and the highlights it adds. Writing it merges
/// again with each book as it is then, so a retry, or highlights that came in the meantime,
/// never add anything twice.
public struct ImportPlan: Sendable {
    public struct Entry: Sendable, Identifiable {
        public var id: String
        public var book: ImportedBook
        /// The book in the library it goes to; nil makes a new one.
        public var existing: SavedItem?
        /// The highlights not there yet.
        public var added: [Highlight]
        /// Highlights there that take a note made later, or a longer passage.
        public var updated: Int
        /// How many were there already.
        public var alreadyThere: Int
        /// The book's highlights are not on this Mac yet: it is left as it is.
        public var waiting: Bool
    }

    public var source: HighlightSource?
    public var entries: [Entry]

    public init(source: HighlightSource?, entries: [Entry]) {
        self.source = source
        self.entries = entries
    }

    /// The books in the file.
    public var bookCount: Int { entries.count }
    public var newBooks: Int { entries.filter { $0.existing == nil }.count }
    /// The highlights it adds.
    public var highlightCount: Int { entries.reduce(0) { $0 + $1.added.count } }
    public var updated: Int { entries.reduce(0) { $0 + $1.updated } }
    public var alreadyThere: Int { entries.reduce(0) { $0 + $1.alreadyThere } }
    public var waiting: Int { entries.filter(\.waiting).count }
    public var isEmpty: Bool { entries.isEmpty }
    /// Whether Import has anything to write.
    public var hasChanges: Bool { highlightCount > 0 || updated > 0 || newBooks > 0 }

    /// "12 books, 340 highlights, 3 already there".
    public var summary: String {
        ImportSummary.text(books: bookCount, added: highlightCount, updated: updated, alreadyThere: alreadyThere)
    }
}

/// What an import wrote.
public struct ImportResult: Sendable {
    /// The books made or changed.
    public var books: [SavedItem] = []
    /// The books in the file.
    public var bookCount = 0
    public var added = 0
    public var updated = 0
    public var alreadyThere = 0
    /// Books left as they were: their highlights are not on this Mac yet, or too long.
    public var skipped = 0

    public var summary: String {
        ImportSummary.text(books: bookCount, added: added, updated: updated, alreadyThere: alreadyThere)
    }
}

public enum HighlightImport {
    /// The largest file read: 50 MB.
    public static let maxBytes = 50_000_000

    /// What a file is, from its name and its first part.
    public static func source(fileName: String, text: String) -> HighlightSource? {
        let head = String(text.prefix(200_000)).replacingOccurrences(of: "\u{FEFF}", with: "")
        if fileName.lowercased().hasSuffix(".csv") {
            let first = head.split(whereSeparator: \.isNewline).first.map { $0.lowercased() } ?? ""
            return first.contains("highlight") && first.contains("book title") ? .readwise : nil
        }
        let lines = TextFiles.normaliseLineEnds(head).components(separatedBy: "\n")
        let hasSeparator = lines.contains { $0.trimmingCharacters(in: .whitespaces) == "==========" }
        // The line under a title: "- Your Highlight on page 27 | Location 401 | Added on …", in
        // any language the Kindle is set to, always a dash, then parts between bars.
        let hasEntry = lines.contains { line in
            let lower = line.lowercased()
            guard lower.hasPrefix("- ") else { return false }
            return lower.contains(" | ") || KindleClippings.addedMarkers.contains(where: lower.contains)
                || ["your highlight", "your note", "your bookmark", "your clip"].contains(where: lower.contains)
        }
        return hasSeparator && hasEntry ? .kindle : nil
    }

    /// What a file on disk is, from its first 256 KB. Nil for anything else, or a folder.
    public static func source(of url: URL) -> HighlightSource? {
        let name = url.lastPathComponent.lowercased()
        guard name.hasSuffix(".txt") || name.hasSuffix(".csv"),
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 256 * 1024) else { return nil }
        return source(fileName: name, text: String(decoding: data, as: UTF8.self))
    }

    /// The books in a file of highlights.
    public static func read(_ url: URL) throws -> (source: HighlightSource, books: [ImportedBook]) {
        guard let source = source(of: url) else { throw LibraryError.invalidName(url.lastPathComponent) }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxBytes else { throw LibraryError.fileTooBig(url.lastPathComponent) }
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        switch source {
        case .kindle: return (source, KindleClippings.parse(text))
        case .readwise: return (source, ReadwiseCSV.parse(text))
        }
    }

    /// Matches each book of the file to one in the library, and keeps only the highlights not
    /// there yet. Nothing is written.
    public static func plan(_ books: [ImportedBook], library: [LibraryBook], source: HighlightSource? = nil) -> ImportPlan {
        var current: [String: [Highlight]] = [:]
        for book in library where book.complete { current[book.item.id] = book.highlights }
        var entries: [ImportPlan.Entry] = []
        for (index, book) in books.enumerated() {
            let match = library.first { sameBook(book.title, book.authors, $0.item.title, $0.item.save.book?.authorList ?? []) }
            let id = "entry-\(index)"
            if let match, !match.complete {
                entries.append(ImportPlan.Entry(id: id, book: book, existing: match.item, added: [], updated: 0, alreadyThere: 0, waiting: true))
                continue
            }
            let merge = HighlightMerge.merge(book.highlights, into: match.flatMap { current[$0.item.id] } ?? [])
            if let match { current[match.item.id] = merge.highlights }
            entries.append(ImportPlan.Entry(id: id, book: book, existing: match?.item, added: merge.added, updated: merge.updated, alreadyThere: merge.alreadyThere, waiting: false))
        }
        return ImportPlan(source: source, entries: entries)
    }

    /// Lowercase letters and numbers, single spaces, no accents.
    static func titleKey(_ text: String) -> String {
        SearchText.normalise(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    /// The same title, or the same title before a colon ("Atomic Habits: An Easy Way").
    public static func isSameTitle(_ title: String, _ other: String) -> Bool {
        func short(_ value: String) -> String { titleKey(String(value.split(separator: ":").first ?? Substring(value))) }
        return titleKey(title) == titleKey(other) || short(title) == short(other)
    }

    /// The same title (or the same title before a colon), and authors that agree: one side has
    /// none, or both share a surname.
    static func sameBook(_ title: String, _ authors: [String], _ otherTitle: String, _ otherAuthors: [String]) -> Bool {
        guard isSameTitle(title, otherTitle) else { return false }
        guard !authors.isEmpty, !otherAuthors.isEmpty else { return true }
        func surnames(_ list: [String]) -> Set<String> { Set(list.compactMap { titleKey($0).split(separator: " ").last.map(String.init) }) }
        return !surnames(authors).isDisjoint(with: surnames(otherAuthors))
    }
}

extension LibraryStore {
    /// Writes an import: new books with their highlights, and the new highlights of books
    /// already there. Each book is merged with its `highlights.md` as it is when written, and a
    /// book the plan would make is first looked for in the library as it is then, so applying
    /// the same plan again (a retry after a failure halfway) adds nothing twice. A book whose
    /// highlights are not on this Mac is left as it is and counted in `skipped`.
    ///
    /// `details` holds what Open Library found for a new book, by entry id, when the person
    /// asked for it; the title stays the one in the file.
    @discardableResult
    public func apply(_ plan: ImportPlan, inSpace space: String, subfolder: String? = nil, details: [String: BookDraft] = [:], now: Date = Date()) throws -> ImportResult {
        var result = ImportResult(bookCount: plan.bookCount)
        var shelf = load().items.filter { $0.kind == .book }
        for entry in plan.entries {
            let target = entry.existing.flatMap { locate($0) } ?? shelf.first {
                HighlightImport.sameBook(entry.book.title, entry.book.authors, $0.title, $0.save.book?.authorList ?? [])
            }
            if let target {
                let before: [Highlight]
                do {
                    before = try highlightsForChange(target)
                } catch LibraryError.notOnThisMac, LibraryError.textTooLong {
                    result.skipped += 1
                    continue
                }
                let merge = HighlightMerge.merge(entry.book.highlights, into: before)
                result.added += merge.added.count
                result.updated += merge.updated
                result.alreadyThere += merge.alreadyThere
                guard merge.changed else { continue }
                let updated = try writeHighlights(target, merge.highlights, now: now)
                result.books.removeAll { $0.id == updated.id }
                result.books.append(updated)
                shelf.removeAll { $0.id == updated.id }
                shelf.append(updated)
            } else {
                var draft = details[entry.id] ?? BookDraft(title: entry.book.title, authors: entry.book.authors)
                draft.title = entry.book.title
                if draft.authors.isEmpty { draft.authors = entry.book.authors }
                let merge = HighlightMerge.merge(entry.book.highlights, into: [])
                let made = try createBook(draft, highlights: merge.highlights, inSpace: space, subfolder: subfolder, now: now)
                result.added += merge.added.count
                result.alreadyThere += merge.alreadyThere
                result.books.append(made)
                shelf.append(made)
            }
        }
        return result
    }
}
