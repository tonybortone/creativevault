import CoreGraphics
import Foundation

/// Where a book is in its reading. `save.json` holds the raw value; a missing one reads as
/// `toRead`.
public enum BookStatus: String, CaseIterable, Sendable, Hashable, Identifiable {
    case toRead, reading, finished

    public var id: String { rawValue }

    /// "To read", "Reading", "Finished".
    public var title: String {
        switch self {
        case .toRead: "To read"
        case .reading: "Reading"
        case .finished: "Finished"
        }
    }
}

extension Save {
    /// A book's details (`schema/save.schema.json`, `book`). Every field is optional, so a book
    /// typed by hand with only a title is a valid book, and fields from a newer app are kept.
    public struct BookInfo: Codable, Hashable, Sendable {
        public var authors: [String]?
        /// The raw value: `toRead`, `reading` or `finished`, or one from a newer app, kept as it
        /// is. Read and set it through `readingStatus`.
        public var status: String?
        /// Calendar days, YYYY-MM-DD.
        public var startedOn: String?
        public var finishedOn: String?
        public var pages: Int?
        public var currentPage: Int?
        /// 0 to 100, for a book read by percent (an ebook with no pages).
        public var percent: Double?
        /// ISBN 10 or 13, digits only (an ISBN 10 may end with X).
        public var isbn: String?
        /// The Open Library work (`OL…W`) or edition (`OL…M`) it was found as.
        public var openLibrary: String?
        /// The year it was first published.
        public var year: Int?
        public var extras: [String: JSONValue] = [:]

        public init(
            authors: [String]? = nil,
            status: String? = nil,
            startedOn: String? = nil,
            finishedOn: String? = nil,
            pages: Int? = nil,
            currentPage: Int? = nil,
            percent: Double? = nil,
            isbn: String? = nil,
            openLibrary: String? = nil,
            year: Int? = nil
        ) {
            self.authors = authors
            self.status = status
            self.startedOn = startedOn
            self.finishedOn = finishedOn
            self.pages = pages
            self.currentPage = currentPage
            self.percent = percent
            self.isbn = isbn
            self.openLibrary = openLibrary
            self.year = year
        }

        /// The authors, an empty list when there are none.
        public var authorList: [String] { authors ?? [] }

        /// "James Clear", "Daniel Kahneman, Amos Tversky", or nil.
        public var authorLine: String? {
            let list = authorList
            return list.isEmpty ? nil : list.joined(separator: ", ")
        }

        /// The status this app knows; one from a newer app reads as To read and is written back
        /// unchanged until it is set here.
        public var readingStatus: BookStatus {
            get { status.flatMap(BookStatus.init(rawValue:)) ?? .toRead }
            set { status = newValue.rawValue }
        }

        /// How far the reading is, 0 to 1: the current page of the pages, else the percent.
        /// Nil when neither is known.
        public var progress: Double? {
            if let pages, pages > 0, let currentPage { return min(1, max(0, Double(currentPage) / Double(pages))) }
            if let percent { return min(1, max(0, percent / 100)) }
            return nil
        }

        /// "To read", "Reading 27%" (or "Reading" while how far is not known), "Finished".
        public var statusText: String {
            let status = readingStatus
            guard status == .reading, let progress else { return status.title }
            return "\(status.title) \(Int((progress * 100).rounded()))%"
        }

        /// The first two authors, then how many more: "David Thomas, Andrew Hunt",
        /// "A, B and 2 more". Nil when there are none.
        public var shortAuthorLine: String? {
            let list = authorList
            guard !list.isEmpty else { return nil }
            let shown = list.prefix(2).joined(separator: ", ")
            return list.count > 2 ? "\(shown) and \(list.count - 2) more" : shown
        }

        /// The first author, or "Unknown author": what a grid card names.
        public var firstAuthorText: String { authorList.first ?? "Unknown author" }

        /// The first two authors and how many more, or "Unknown author": what a List row names.
        public var authorsText: String { shortAuthorLine ?? "Unknown author" }

        /// A grid card's line under the title, like "linear.app · Link" for a link: the first
        /// author, then the status. "James Clear · Reading 27%". The card draws the two parts
        /// apart, so a long name gives way before the status does.
        public var cardLine: String {
            "\(firstAuthorText) \u{00B7} \(statusText)"
        }

        /// A List row's subtitle: the authors, then the status. "James Clear · Reading 27%".
        public var rowLine: String {
            "\(authorsText) \u{00B7} \(statusText)"
        }

        /// What search says after the title: "by David Thomas, Andrew Hunt". Nil with no author.
        public var byLine: String? {
            shortAuthorLine.map { "by \($0)" }
        }

        /// Where the book is on Open Library, for its Open Library id.
        public var openLibraryURL: URL? {
            openLibrary.flatMap { id in URL(string: "https://openlibrary.org/\(id.hasSuffix("M") ? "books" : "works")/\(id)") }
        }

        /// The rules of `schema/save.schema.json`, as `packages/core/src/save.ts` checks them.
        func validate() throws {
            if let authors {
                guard authors.count <= Save.Limits.bookAuthors,
                      authors.allSatisfy({ (1...200).contains($0.unicodeScalars.count) }) else {
                    throw SaveValidationError.badBook("authors must be at most \(Save.Limits.bookAuthors) names of 1 to 200 characters")
                }
            }
            // Another value is a newer app's, kept as written: only its shape is checked.
            if let status, !Self.isStatus(status) {
                throw SaveValidationError.badBook("status must be a word of 1 to 32 letters, such as toRead, reading or finished")
            }
            for (name, day) in [("started date", startedOn), ("finished date", finishedOn)] {
                if let day, !Self.isDay(day) { throw SaveValidationError.badBook("\(name) must be a date, YYYY-MM-DD") }
            }
            if let pages, pages < 1 { throw SaveValidationError.badBook("pages must be 1 or more") }
            if let currentPage, currentPage < 0 { throw SaveValidationError.badBook("current page must be 0 or more") }
            if let percent, !(0...100).contains(percent) { throw SaveValidationError.badBook("percent must be 0 to 100") }
            if let isbn, !Self.isISBN(isbn) { throw SaveValidationError.badBook("ISBN must be 10 or 13 digits") }
            if let openLibrary, !Self.isOpenLibraryID(openLibrary) { throw SaveValidationError.badBook("Open Library id must look like OL1W") }
        }

        /// `^[A-Za-z]{1,32}$`: toRead, reading, finished, or a newer app's word.
        public static func isStatus(_ value: String) -> Bool {
            let scalars = value.unicodeScalars
            return (1...32).contains(scalars.count) && scalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) }
        }

        /// `^\d{4}-\d{2}-\d{2}$` and a real day.
        public static func isDay(_ value: String) -> Bool {
            let parts = value.split(separator: "-", omittingEmptySubsequences: false)
            guard value.count == 10, parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
                  parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
                  let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return false }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            guard let date = DateComponents(calendar: calendar, year: year, month: month, day: day).date else { return false }
            let back = calendar.dateComponents([.year, .month, .day], from: date)
            return back.year == year && back.month == month && back.day == day
        }

        /// `^([0-9]{9}[0-9X]|[0-9]{13})$`
        public static func isISBN(_ value: String) -> Bool {
            let scalars = Array(value.unicodeScalars)
            let digit: (Unicode.Scalar) -> Bool = { ("0"..."9").contains($0) }
            if scalars.count == 13 { return scalars.allSatisfy(digit) }
            if scalars.count == 10 { return scalars.prefix(9).allSatisfy(digit) && (digit(scalars[9]) || scalars[9] == "X") }
            return false
        }

        /// `^OL[0-9]+[A-Z]$`
        public static func isOpenLibraryID(_ value: String) -> Bool {
            let scalars = Array(value.unicodeScalars)
            guard scalars.count >= 4, value.hasPrefix("OL"), let last = scalars.last, ("A"..."Z").contains(last) else { return false }
            return scalars.dropFirst(2).dropLast().allSatisfy { ("0"..."9").contains($0) }
        }

        enum CodingKeys: String, CodingKey, CaseIterable {
            case authors, status, startedOn, finishedOn, pages, currentPage, percent, isbn, openLibrary, year
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            authors = try c.decodeIfPresent([String].self, forKey: .authors)
            status = try c.decodeIfPresent(String.self, forKey: .status)
            startedOn = try c.decodeIfPresent(String.self, forKey: .startedOn)
            finishedOn = try c.decodeIfPresent(String.self, forKey: .finishedOn)
            pages = try c.decodeIfPresent(Int.self, forKey: .pages)
            currentPage = try c.decodeIfPresent(Int.self, forKey: .currentPage)
            percent = try c.decodeIfPresent(Double.self, forKey: .percent)
            isbn = try c.decodeIfPresent(String.self, forKey: .isbn)
            openLibrary = try c.decodeIfPresent(String.self, forKey: .openLibrary)
            year = try c.decodeIfPresent(Int.self, forKey: .year)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(authors, forKey: .authors)
            try c.encodeIfPresent(status, forKey: .status)
            try c.encodeIfPresent(startedOn, forKey: .startedOn)
            try c.encodeIfPresent(finishedOn, forKey: .finishedOn)
            try c.encodeIfPresent(pages, forKey: .pages)
            try c.encodeIfPresent(currentPage, forKey: .currentPage)
            try c.encodeIfPresent(percent, forKey: .percent)
            try c.encodeIfPresent(isbn, forKey: .isbn)
            try c.encodeIfPresent(openLibrary, forKey: .openLibrary)
            try c.encodeIfPresent(year, forKey: .year)
        }
    }
}

/// Where a book's cover stands inside a card's picture: its true 2 by 3 shape, centred, as tall
/// as the picture less a calm margin, so a book card is the same size as every other card.
public enum BookCoverFit {
    /// The margin above and below the cover, by the picture's height.
    public static func margin(forHeight height: CGFloat) -> CGFloat {
        max(10, (height * 0.1).rounded())
    }

    /// The cover's size in a picture of `size`. A picture too narrow for the height fits the
    /// width instead; the shape stays 2 by 3.
    public static func size(in size: CGSize) -> CGSize {
        let margin = margin(forHeight: size.height)
        let height = max(0, size.height - 2 * margin)
        let width = max(0, size.width - 2 * margin)
        guard height > 0, width > 0 else { return .zero }
        if height * 2 / 3 <= width { return CGSize(width: height * 2 / 3, height: height) }
        return CGSize(width: width, height: width * 3 / 2)
    }
}

/// The lines of a small typeset cover: whole words only, so a title never breaks inside a
/// word. A word wider than a line is cut with an ellipsis; words left over after the last line
/// end it with an ellipsis. Chinese, Japanese and Korean, written without spaces, break between
/// characters, never before closing punctuation. `measure` gives a string's width in the
/// cover's font.
public enum CoverText {
    /// What a small cover sets: the title's lines, then the author's (none when there is no
    /// room for them).
    public struct Layout: Equatable, Sendable {
        public var title: [String]
        public var author: [String]
    }

    public static func lines(_ text: String, maxLines: Int, width: CGFloat, measure: (String) -> CGFloat) -> [String] {
        let pieces = self.pieces(of: text)
        guard !pieces.isEmpty, maxLines > 0 else { return [] }
        var lines: [String] = []
        var current = ""
        for piece in pieces {
            let candidate = current.isEmpty ? piece.text : current + (piece.spaced ? " " : "") + piece.text
            if current.isEmpty || measure(candidate) <= width {
                current = candidate
            } else {
                lines.append(current)
                current = piece.text
            }
        }
        lines.append(current)
        let overflow = lines.count > maxLines
        lines = Array(lines.prefix(maxLines))
        return lines.indices.map { index in
            fit(lines[index], ellipsis: overflow && index == lines.count - 1, width: width, measure: measure)
        }
    }

    /// The title and the author within `height`: the title on up to `titleLines` lines, then,
    /// `gap` below it, the author on up to `authorLines`. Short of room the title gives up
    /// lines (never fewer than two) so the author still shows; shorter still, the author is
    /// left out. What is set never runs past `height`.
    public static func layout(
        title: String, author: String?, width: CGFloat, height: CGFloat,
        titleLines: Int, authorLines: Int, titleLineHeight: CGFloat, authorLineHeight: CGFloat, gap: CGFloat,
        measureTitle: (String) -> CGFloat, measureAuthor: (String) -> CGFloat
    ) -> Layout {
        let fitting = titleLineHeight > 0 ? Int((height / titleLineHeight).rounded(.down)) : 0
        var titleCount = max(0, min(titleLines, fitting))
        var titleSet = lines(title, maxLines: titleCount, width: width, measure: measureTitle)
        let hasAuthor = !(author ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && authorLines > 0
        guard hasAuthor, let author else { return Layout(title: titleSet, author: []) }
        func room(_ titleUsed: Int) -> Int {
            let left = height - CGFloat(titleUsed) * titleLineHeight - gap
            return authorLineHeight > 0 && left > 0 ? Int((left / authorLineHeight).rounded(.down)) : 0
        }
        let fullTitle = titleSet
        while room(titleSet.count) < 1, titleCount > 2 {
            titleCount = min(titleCount, titleSet.count) - 1
            titleSet = lines(title, maxLines: titleCount, width: width, measure: measureTitle)
        }
        // No room for the author even so: the title keeps every line it had.
        if room(titleSet.count) < 1 { return Layout(title: fullTitle, author: []) }
        let authorCount = min(authorLines, room(titleSet.count))
        return Layout(title: titleSet, author: lines(author, maxLines: authorCount, width: width, measure: measureAuthor))
    }

    /// The pieces a line may break between: each word, and each character of a run of
    /// Chinese, Japanese or Korean, closing punctuation kept with the character before it.
    private static func pieces(of text: String) -> [(text: String, spaced: Bool)] {
        var pieces: [(text: String, spaced: Bool)] = []
        for word in text.split(whereSeparator: { $0.isWhitespace }) {
            var first = true
            var latin = ""
            func flushLatin() {
                guard !latin.isEmpty else { return }
                pieces.append((latin, first))
                first = false
                latin = ""
            }
            for character in word {
                if isClosing(character), latin.isEmpty, !first, let last = pieces.indices.last {
                    pieces[last].text.append(character)
                } else if isCJK(character) {
                    flushLatin()
                    pieces.append((String(character), first))
                    first = false
                } else {
                    latin.append(character)
                }
            }
            flushLatin()
        }
        return pieces
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        if scalar.properties.isIdeographic { return true }
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3000...0x303F, 0xFF00...0xFFEF: return true
        default: return false
        }
    }

    /// Punctuation a line never starts with.
    private static func isClosing(_ character: Character) -> Bool {
        "、。，．：；！？）」』】〉》〕ー・ゃゅょっャュョッ".contains(character)
    }

    /// The line as it is when it fits, else cut to fit with an ellipsis: after its last whole
    /// word that fits, or, for a single word, after as many letters as fit.
    private static func fit(_ line: String, ellipsis: Bool, width: CGFloat, measure: (String) -> CGFloat) -> String {
        if !ellipsis, measure(line) <= width { return line }
        var words = line.split(separator: " ").map(String.init)
        while words.count > 1, measure(words.joined(separator: " ") + "\u{2026}") > width { words.removeLast() }
        var characters = Array(words.joined(separator: " "))
        while !characters.isEmpty, measure(String(characters) + "\u{2026}") > width { characters.removeLast() }
        while let last = characters.last, last.isWhitespace || last == "," { characters.removeLast() }
        return String(characters) + "\u{2026}"
    }
}
