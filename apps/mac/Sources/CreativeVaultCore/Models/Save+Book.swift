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
