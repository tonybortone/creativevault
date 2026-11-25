import Foundation

/// One passage of a book worth keeping, with where it is and when it was added. A highlight
/// with no passage and a note is a note on its own (a Kindle note made away from a highlight).
public struct Highlight: Codable, Hashable, Sendable {
    /// The passage. Empty for a note on its own.
    public var text: String
    /// The reader's own words on it.
    public var note: String?
    /// A page number as the book prints it: "27", "xii".
    public var page: String?
    /// A Kindle location, or a range of them: "401-403".
    public var location: String?
    /// The day it was added, YYYY-MM-DD.
    public var added: String?

    public init(text: String, note: String? = nil, page: String? = nil, location: String? = nil, added: String? = nil) {
        self.text = text
        self.note = note
        self.page = page
        self.location = location
        self.added = added
    }

    /// Two highlights with the same key are the same passage, whatever their spaces, case and
    /// quote marks: an import never adds one that is already there.
    public var dedupeKey: String {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? "n:" + Self.normalised(note ?? "") : "t:" + Self.normalised(words)
    }

    static func normalised(_ text: String) -> String {
        var folded = text.precomposedStringWithCanonicalMapping.lowercased()
        for (from, to) in [("\u{201C}", "\""), ("\u{201D}", "\""), ("\u{201E}", "\""), ("\u{00AB}", "\""), ("\u{00BB}", "\""),
                           ("\u{2018}", "'"), ("\u{2019}", "'"), ("\u{201A}", "'")] {
            folded = folded.replacingOccurrences(of: from, with: to)
        }
        return folded.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// "Page 27", "Location 401-403", "Page 27, location 401", or nil.
    public var place: String? {
        switch (page, location) {
        case (let page?, let location?): "Page \(page), location \(location)"
        case (let page?, nil): "Page \(page)"
        case (nil, let location?): "Location \(location)"
        case (nil, nil): nil
        }
    }

    /// The first number in a page or location: "401-403" is 401.
    static func leadingNumber(_ value: String?) -> Int? {
        guard let value else { return nil }
        let digits = value.trimmingCharacters(in: .whitespaces).prefix { $0.isASCII && $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }
}

/// `highlights.md`, the single truth of a book's highlights, in a stable format that any
/// editor, search tool or agent reads (docs/spec.md, section 1):
///
/// ```
/// # Atomic Habits
/// James Clear
///
/// > You do not rise to the level of your goals.
/// > You fall to the level of your systems.
/// Page 27 · Location 401-403 · Added 2026-11-25
/// Note: Remember this for the team.
///
/// > Habits are the compound interest of self improvement.
/// Added 2026-11-24
/// ```
///
/// `packages/core/src/highlights.ts` reads and writes the same text, and
/// `schema/fixtures/highlights-markdown.json` holds the cases both agree on.
public enum HighlightsMarkdown {
    /// Between the parts of a details line.
    public static let separator = " \u{00B7} "

    // MARK: Reading

    /// Every highlight in a `highlights.md`, in order. Never throws: a line it does not know
    /// is kept, as the passage while no line had a quote mark, else as the note.
    public static func parse(_ markdown: String) -> [Highlight] {
        var text = TextFiles.normaliseLineEnds(markdown)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var blocks: [[String]] = []
        var block: [String] = []
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !block.isEmpty { blocks.append(block) }
                block = []
            } else {
                block.append(line)
            }
        }
        if !block.isEmpty { blocks.append(block) }
        if blocks.first?.first?.hasPrefix("# ") == true { blocks.removeFirst() }

        var result: [Highlight] = []
        for lines in blocks {
            var passage: [String] = []
            var note: [String] = []
            var details: Details?
            // 0: the passage, 1: after the details, 2: in the note.
            var phase = 0
            var quoted = false
            func flush() {
                let words = passage.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                let own = note.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !words.isEmpty || !own.isEmpty {
                    result.append(Highlight(text: words, note: own.isEmpty ? nil : own, page: details?.page, location: details?.location, added: details?.added))
                }
                passage = []
                note = []
                details = nil
                phase = 0
                quoted = false
            }
            for line in lines {
                if line.hasPrefix(">") {
                    // A quote after the details or the note starts the next highlight.
                    if phase > 0 { flush() }
                    let rest = line.dropFirst()
                    passage.append(String(rest.hasPrefix(" ") ? rest.dropFirst() : rest))
                    quoted = true
                } else if phase < 2, details == nil, let found = parseDetails(line) {
                    details = found
                    phase = 1
                } else if line.hasPrefix("Note:") {
                    let rest = line.dropFirst(5)
                    note.append(String(rest.hasPrefix(" ") ? rest.dropFirst() : rest))
                    phase = 2
                } else if phase == 0, !quoted {
                    passage.append(line)
                } else {
                    note.append(line)
                    phase = 2
                }
            }
            flush()
        }
        return result
    }

    struct Details {
        var page: String?
        var location: String?
        var added: String?
    }

    /// `Page 27 · Location 401-403 · Added 2026-11-25`, any of the three, or nil when the line
    /// is not a details line.
    static func parseDetails(_ line: String) -> Details? {
        var found = Details()
        for part in line.components(separatedBy: separator) {
            func value(_ prefix: String) -> String? {
                guard part.hasPrefix(prefix) else { return nil }
                let rest = part.dropFirst(prefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
                return rest.isEmpty ? nil : rest
            }
            if let page = value("Page "), found.page == nil {
                found.page = page
            } else if let location = value("Location "), found.location == nil {
                found.location = location
            } else if let added = value("Added "), Save.BookInfo.isDayShape(added), found.added == nil {
                found.added = added
            } else {
                return nil
            }
        }
        return found
    }

    /// The highlights part of the file: everything after its header, trimmed.
    public static func body(_ markdown: String) -> String {
        var text = TextFiles.normaliseLineEnds(markdown)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let lines = text.components(separatedBy: "\n")
        var start = 0
        while start < lines.count, lines[start].trimmingCharacters(in: .whitespaces).isEmpty { start += 1 }
        if start < lines.count, lines[start].hasPrefix("# ") {
            while start < lines.count, !lines[start].trimmingCharacters(in: .whitespaces).isEmpty { start += 1 }
        }
        return lines[min(start, lines.count)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The passages and notes, one after the other, for search.
    public static func plainText(_ markdown: String) -> String {
        parse(markdown).flatMap { [$0.text, $0.note ?? ""] }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: Writing

    /// The whole file for a book: the header (`# Title`, then the authors), then each
    /// highlight, LF line ends, ending with one.
    public static func render(title: String, authors: [String], highlights: [Highlight]) -> String {
        var blocks: [[String]] = []
        var header = ["# " + oneLine(title)]
        if !authors.isEmpty { header.append(authors.map(oneLine).joined(separator: ", ")) }
        blocks.append(header)
        for highlight in highlights {
            var lines: [String] = []
            let text = TextFiles.normaliseLineEnds(highlight.text).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                for line in text.components(separatedBy: "\n") { lines.append(line.isEmpty ? ">" : "> " + line) }
            }
            var parts: [String] = []
            if let page = highlight.page.map(detail), !page.isEmpty { parts.append("Page " + page) }
            if let location = highlight.location.map(detail), !location.isEmpty { parts.append("Location " + location) }
            if let added = highlight.added, Save.BookInfo.isDayShape(added) { parts.append("Added " + added) }
            if !parts.isEmpty { lines.append(parts.joined(separator: separator)) }
            let note = TextFiles.normaliseLineEnds(highlight.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty {
                for line in note.components(separatedBy: "\n") {
                    lines.append(("Note: " + line).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression))
                }
            }
            if !lines.isEmpty { blocks.append(lines) }
        }
        return blocks.map { $0.joined(separator: "\n") }.joined(separator: "\n\n") + "\n"
    }

    /// One line: breaks become spaces.
    static func oneLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s*[\\r\\n]+\\s*", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// A page or location fit for the details line: no separator dot, no break, single spaces.
    static func detail(_ value: String) -> String {
        value.replacingOccurrences(of: "[\u{00B7}\\r\\n]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: Order

    /// By page, then location: numbered pages first, then highlights with only a location,
    /// then pages that are not numbers (xii), then those with neither, each group keeping its
    /// order otherwise.
    public static func sortedByPage(_ highlights: [Highlight]) -> [Highlight] {
        func key(_ highlight: Highlight) -> (Int, Int, Int) {
            let page = Highlight.leadingNumber(highlight.page)
            let location = Highlight.leadingNumber(highlight.location)
            if let page { return (0, page, location ?? -1) }
            if highlight.page == nil, let location { return (1, location, 0) }
            if highlight.page != nil || highlight.location != nil { return (2, 0, 0) }
            return (3, 0, 0)
        }
        return highlights.enumerated().sorted { lhs, rhs in
            let a = key(lhs.element), b = key(rhs.element)
            if a != b { return a < b }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// YYYY-MM-DD of a moment, on the person's own calendar.
    public static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

extension Save.BookInfo {
    /// `^\d{4}-\d{2}-\d{2}$`, the shape alone, as a details line reads its date.
    static func isDayShape(_ value: String) -> Bool {
        let scalars = Array(value.unicodeScalars)
        guard scalars.count == 10 else { return false }
        return scalars.enumerated().allSatisfy { index, scalar in
            index == 4 || index == 7 ? scalar == "-" : ("0"..."9").contains(scalar)
        }
    }
}
