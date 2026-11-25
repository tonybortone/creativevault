import Foundation

/// A few highlights to read again each day, as Readwise does: picked at random for the day,
/// the same all day and new ones tomorrow. Each highlight gets a number from the day, its book
/// and its words, and the lowest win, so a highlight added or removed elsewhere changes the
/// day's picks only when it is one of them. Nothing is stored.
public enum DailyReview {
    public struct Book: Sendable {
        public var id: String
        public var highlights: [Highlight]

        public init(id: String, highlights: [Highlight]) {
            self.id = id
            self.highlights = highlights
        }
    }

    public struct Pick: Hashable, Sendable, Identifiable {
        public var bookID: String
        public var highlight: Highlight

        public var id: String { "\(bookID)#\(highlight.dedupeKey)" }
    }

    /// YYYY-MM-DD on the person's own calendar.
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        HighlightsMarkdown.day(date, calendar: calendar)
    }

    /// Up to `count` highlights for the day, each from another book while there are enough.
    public static func picks(from books: [Book], on date: Date, calendar: Calendar = .current, count: Int = 3) -> [Pick] {
        let day = dayKey(date, calendar: calendar)
        var scored: [(score: UInt64, pick: Pick)] = []
        for book in books {
            for highlight in book.highlights where !highlight.text.isEmpty || !(highlight.note ?? "").isEmpty {
                let pick = Pick(bookID: book.id, highlight: highlight)
                scored.append((score(day + "|" + pick.id), pick))
            }
        }
        scored.sort { $0.score != $1.score ? $0.score < $1.score : $0.pick.id < $1.pick.id }
        var chosen: [Pick] = []
        var books = Set<String>()
        for entry in scored where chosen.count < count && !books.contains(entry.pick.bookID) {
            chosen.append(entry.pick)
            books.insert(entry.pick.bookID)
        }
        for entry in scored where chosen.count < count && !chosen.contains(entry.pick) {
            chosen.append(entry.pick)
        }
        return chosen
    }

    /// FNV 1a over the UTF 8 bytes, then mixed (SplitMix64's last step), so near keys spread.
    static func score(_ key: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        hash = (hash ^ (hash >> 30)) &* 0xBF58_476D_1CE4_E5B9
        hash = (hash ^ (hash >> 27)) &* 0x94D0_49BB_1331_11EB
        return hash ^ (hash >> 31)
    }
}
