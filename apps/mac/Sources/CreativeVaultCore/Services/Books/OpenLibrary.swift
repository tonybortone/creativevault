import Foundation

/// One book Open Library found.
public struct BookSearchResult: Hashable, Sendable, Identifiable {
    /// The work, `OL17930368W`.
    public var workID: String?
    public var title: String
    public var authors: [String]
    public var year: Int?
    /// The cover on covers.openlibrary.org.
    public var coverID: Int?
    /// An ISBN 13 when there is one, else an ISBN 10.
    public var isbn: String?
    public var pages: Int?

    public init(workID: String? = nil, title: String, authors: [String] = [], year: Int? = nil, coverID: Int? = nil, isbn: String? = nil, pages: Int? = nil) {
        self.workID = workID
        self.title = title
        self.authors = authors
        self.year = year
        self.coverID = coverID
        self.isbn = isbn
        self.pages = pages
    }

    public var id: String { workID ?? "\(title)#\(authors.joined(separator: ","))#\(year ?? 0)" }
}

public enum CoverSize: String, Sendable {
    case small = "S", medium = "M", large = "L"
}

public enum BookLookupError: Error, Equatable, Sendable {
    /// No connection: the person can add the book by hand.
    case offline
    /// Open Library answered with an error or something it never sends.
    case failed
    /// There is no cover at that address.
    case notFound
}

/// Where books are looked up when the person searches for one. Only `OpenLibrary` talks to the
/// network; tests and screenshot runs use a stub.
public protocol BookLookup: Sendable {
    func search(_ query: String) async throws -> [BookSearchResult]
    func cover(_ id: Int, size: CoverSize) async throws -> Data
}

/// Open Library's public API (openlibrary.org/developers/api): its search and its covers. It
/// is asked only when the person searches for a book, and it gets only what they typed. No
/// cookies, no cache on disk, and nothing about the person or the library.
public struct OpenLibrary: BookLookup {
    public static let userAgent = "CreativeVault for Mac"
    static let searchBase = URL(string: "https://openlibrary.org/search.json")!
    static let fields = "key,title,author_name,first_publish_year,cover_i,isbn,number_of_pages_median"

    let session: URLSession

    public init(session: URLSession = OpenLibrary.privateSession()) {
        self.session = session
    }

    /// A session that keeps nothing: no cookies, no cache, and a short wait.
    public static func privateSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        // The whole answer, however slowly it comes, waits at most this long.
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }

    /// The search for what was typed, trimmed: a title, an author or an ISBN. Nil when nothing
    /// was typed.
    public static func searchURL(for query: String, limit: Int = 12) -> URL? {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return nil }
        // Encoded by hand: `URLQueryItem` leaves + and & in a value, which Open Library would
        // read as a space and a new field.
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        guard let encoded = typed.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        var components = URLComponents(url: searchBase, resolvingAgainstBaseURL: false)
        components?.percentEncodedQuery = "q=\(encoded)&fields=\(fields)&limit=\(limit)"
        return components?.url
    }

    /// `https://covers.openlibrary.org/b/id/<id>-L.jpg?default=false`: a missing cover is a
    /// 404, never a blank picture.
    public static func coverURL(id: Int, size: CoverSize) -> URL {
        URL(string: "https://covers.openlibrary.org/b/id/\(id)-\(size.rawValue).jpg?default=false")!
    }

    /// An ISBN 10 or 13, with or without hyphens and spaces.
    public static func isISBN(_ query: String) -> Bool {
        let digits = BookDraft.isbnDigits(query)
        let rest = query.filter { !($0.isASCII && ($0.isNumber || $0 == "X" || $0 == "x" || $0 == "-" || $0 == " ")) }
        return rest.isEmpty && Save.BookInfo.isISBN(digits)
    }

    /// The results in a search answer.
    public static func parseSearch(_ data: Data) throws -> [BookSearchResult] {
        struct Answer: Decodable {
            struct Doc: Decodable {
                var key: String?
                var title: String?
                var author_name: [String]?
                var first_publish_year: Int?
                var cover_i: Int?
                var isbn: [String]?
                var number_of_pages_median: Int?
            }
            var docs: [Doc]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw BookLookupError.failed }
        return answer.docs.compactMap { doc in
            guard let title = doc.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
            let work = doc.key.map { $0.split(separator: "/").last.map(String.init) ?? $0 }.flatMap { Save.BookInfo.isOpenLibraryID($0) ? $0 : nil }
            let isbns = (doc.isbn ?? []).map(BookDraft.isbnDigits).filter(Save.BookInfo.isISBN)
            return BookSearchResult(
                workID: work,
                title: title,
                authors: doc.author_name ?? [],
                year: doc.first_publish_year,
                coverID: doc.cover_i.flatMap { $0 > 0 ? $0 : nil },
                isbn: isbns.first { $0.count == 13 } ?? isbns.first,
                pages: doc.number_of_pages_median.flatMap { $0 > 0 ? $0 : nil }
            )
        }
    }

    /// A new book filled from a result and its cover.
    public static func draft(from result: BookSearchResult, cover: Data?) -> BookDraft {
        BookDraft(title: result.title, authors: result.authors, year: result.year, isbn: result.isbn, openLibrary: result.workID, pages: result.pages, cover: cover)
    }

    public func search(_ query: String) async throws -> [BookSearchResult] {
        guard let url = Self.searchURL(for: query) else { return [] }
        return try Self.parseSearch(try await fetch(url, missing: .failed))
    }

    public func cover(_ id: Int, size: CoverSize) async throws -> Data {
        try await fetch(Self.coverURL(id: id, size: size), missing: .notFound)
    }

    private func fetch(_ url: URL, missing: BookLookupError) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw Self.offlineCodes.contains(error.code) ? BookLookupError.offline : BookLookupError.failed
        } catch {
            throw BookLookupError.failed
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw BookLookupError.failed }
        if status == 404 { throw BookLookupError.notFound }
        guard (200..<300).contains(status) else { throw missing }
        return data
    }

    static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
        .timedOut, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff,
    ]
}

/// Answers from a folder instead of the network: `search.json` (an Open Library answer) and
/// `covers/<id>.jpg`. Debug builds use it for screenshots with `CREATIVEVAULT_BOOKS_FIXTURE`;
/// a query with "offline" in it answers as if there were no connection.
public struct FixtureBookLookup: BookLookup {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    public func search(_ query: String) async throws -> [BookSearchResult] {
        if query.lowercased().contains("offline") { throw BookLookupError.offline }
        let all = try OpenLibrary.parseSearch(try Data(contentsOf: folder.appendingPathComponent("search.json")))
        let words = SearchText.words(query)
        let matching = all.filter { result in
            let text = SearchText.normalise("\(result.title) \(result.authors.joined(separator: " ")) \(result.isbn ?? "")")
            return words.allSatisfy { text.contains($0) }
        }
        return matching.isEmpty ? all : matching
    }

    public func cover(_ id: Int, size: CoverSize) async throws -> Data {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("covers/\(id).jpg")) else { throw BookLookupError.notFound }
        return data
    }
}
