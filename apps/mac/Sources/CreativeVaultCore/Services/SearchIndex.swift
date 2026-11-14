import Foundation

/// In memory search over title, domain, kind, space, note and the text found in code
/// (docs/spec.md, section 4). Built from a snapshot; rebuilt when the folder changes.
public struct SearchIndex: Sendable {
    public enum Field: String, Sendable { case title, domain, kind, space, note, code }

    struct Entry: Sendable {
        var item: SavedItem
        var title: String
        var domain: String
        var kind: String
        var space: String
        var note: String
        var code: String
    }

    private var entries: [Entry]
    private var websites: [Website]

    /// - Parameter codeText: loads the code of a save (HTML and CSS). Return nil to skip.
    public init(snapshot: LibrarySnapshot, codeText: (SavedItem) -> String? = { _ in nil }) {
        entries = snapshot.items.map { item in
            let spaceName = snapshot.space(item.spaceFolder)?.name ?? item.spaceFolder
            return Entry(
                item: item,
                title: SearchText.normalise(item.title),
                domain: SearchText.normalise(item.domain),
                kind: SearchText.normalise("\(item.kind.rawValue) \(item.kind.displayName)"),
                space: SearchText.normalise("\(spaceName) \(item.subfolder ?? "")"),
                note: SearchText.normalise(item.save.note ?? ""),
                code: SearchText.normalise(codeText(item) ?? "")
            )
        }
        websites = snapshot.websites
    }

    public var count: Int { entries.count }

    /// Saves matching every word of the query, best first.
    public func search(_ query: String, kind: KindFilter = .all, space: String? = nil, site: String? = nil, limit: Int = 50) -> [SearchHit] {
        let words = SearchText.words(query)
        guard !words.isEmpty else { return [] }
        var hits: [SearchHit] = []
        for entry in entries {
            guard kind.matches(entry.item.kind) else { continue }
            if let space, entry.item.spaceFolder != space { continue }
            if let site, entry.item.domain != site { continue }
            var total = 0
            var best: (Field, Int) = (.code, 0)
            var matchedAll = true
            for word in words {
                let score = Self.score(word, in: entry)
                if score.1 == 0 { matchedAll = false; break }
                total += score.1
                if score.1 > best.1 { best = score }
            }
            if matchedAll { hits.append(SearchHit(item: entry.item, score: total, field: best.0)) }
        }
        hits.sort { lhs, rhs in
            lhs.score != rhs.score ? lhs.score > rhs.score : lhs.item.createdAt > rhs.item.createdAt
        }
        return Array(hits.prefix(limit))
    }

    /// Websites whose domain contains the query.
    public func websites(matching query: String) -> [Website] {
        let words = SearchText.words(query)
        guard !words.isEmpty else { return [] }
        return websites.filter { site in
            let domain = SearchText.normalise(site.domain)
            return words.allSatisfy { domain.contains($0) }
        }
    }

    private static func score(_ word: String, in entry: Entry) -> (Field, Int) {
        if SearchText.hasWordPrefix(entry.title, word) { return (.title, 100) }
        if entry.title.contains(word) { return (.title, 60) }
        if entry.domain.hasPrefix(word) { return (.domain, 55) }
        if entry.domain.contains(word) { return (.domain, 45) }
        if entry.kind.contains(word) { return (.kind, 30) }
        if entry.space.contains(word) { return (.space, 30) }
        if entry.note.contains(word) { return (.note, 20) }
        if entry.code.contains(word) { return (.code, 10) }
        return (.code, 0)
    }
}

public struct SearchHit: Sendable, Identifiable, Hashable {
    public var item: SavedItem
    public var score: Int
    /// The field that matched best.
    public var field: SearchIndex.Field
    public var id: String { item.id }

    public init(item: SavedItem, score: Int, field: SearchIndex.Field) {
        self.item = item
        self.score = score
        self.field = field
    }
}

public enum SearchText {
    /// Lowercase, no accents.
    public static func normalise(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func words(_ query: String) -> [String] {
        normalise(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    static func hasWordPrefix(_ text: String, _ word: String) -> Bool {
        if text.hasPrefix(word) { return true }
        return text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0.hasPrefix(word) }
    }

    /// Ranges of `text` that match words of the query, for bold matched letters.
    public static func matchRanges(in text: String, query: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        for word in words(query) {
            var start = text.startIndex
            while start < text.endIndex,
                  let range = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex) {
                ranges.append(range)
                start = range.upperBound
            }
        }
        return ranges.sorted { $0.lowerBound < $1.lowerBound }
    }
}
