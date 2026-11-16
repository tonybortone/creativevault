import Foundation

/// A variable in a prompt: `{subject}` or `{{subject}}`.
public struct PromptVariable: Hashable, Sendable {
    /// The lower case name with inner spaces collapsed: `{Subject}` and `{subject}` are one.
    public var key: String
    /// The first spelling in the text, trimmed, inner spaces collapsed.
    public var name: String
    /// How many times it appears, in both brace styles.
    public var count: Int
}

/// The rules for a prompt's text, the twin of `promptVariables`, `fillPrompt`,
/// `readFrontMatter` and `promptTitle` in `packages/core/src/prompt.ts`. Both read the cases
/// in `schema/fixtures/prompt-variables.json`, `front-matter.json` and `text-titles.json`.
public enum PromptText {
    public static let maxVariables = 40
    public static let titleLength = 60
    public static let untitled = "Untitled prompt"

    // MARK: Variables

    /// The variables of a prompt, in the order they first appear, at most 40. Braces that
    /// hold a comma, colon, quote, `|`, `#`, `/` or `=` stay as written (Midjourney
    /// permutations, JSON, Handlebars), as do unmatched braces and, in Markdown, anything in a
    /// fenced block or an inline code span.
    public static func variables(in text: String, format: TextFormat) -> [PromptVariable] {
        var found: [PromptVariable] = []
        var positions: [String: Int] = [:]
        for candidate in candidates(in: text, format: format) {
            if let index = positions[candidate.key] {
                found[index].count += 1
            } else if found.count < maxVariables {
                positions[candidate.key] = found.count
                found.append(PromptVariable(key: candidate.key, name: candidate.name, count: 1))
            }
        }
        return found
    }

    /// The text with every occurrence of each variable, in both brace styles, replaced by its
    /// value. `values` is keyed by variable key or name. An empty or missing value leaves that
    /// occurrence as written, braces and all.
    public static func fill(_ text: String, format: TextFormat, values: [String: String]) -> String {
        var byKey: [String: String] = [:]
        for (name, value) in values { byKey[key(for: name)] = value }
        let allowed = Set(variables(in: text, format: format).map(\.key))
        var result = ""
        var cursor = text.startIndex
        for candidate in candidates(in: text, format: format) {
            guard allowed.contains(candidate.key), let value = byKey[candidate.key], !value.isEmpty else { continue }
            result += text[cursor..<candidate.range.lowerBound]
            result += value
            cursor = candidate.range.upperBound
        }
        result += text[cursor...]
        return result
    }

    /// The key of a name: lower case, trimmed, inner spaces collapsed.
    public static func key(for name: String) -> String {
        collapse(name).lowercased()
    }

    private struct Candidate {
        var range: Range<String.Index>
        var key: String
        var name: String
    }

    private static let bracePattern = TextPattern(#"(?<!\{)\{\{([^{}\n]*)\}\}(?!\})|(?<!\{)\{([^{}\n]*)\}(?!\})"#)
    private static let namePattern = TextPattern(#"^\p{L}[\p{L}\p{N} _-]{0,39}$"#)

    private static func candidates(in text: String, format: TextFormat) -> [Candidate] {
        let skipped = format == .markdown ? codeRanges(in: text) : []
        var result: [Candidate] = []
        for match in bracePattern.allMatches(in: text) {
            guard let range = match.range else { continue }
            if skipped.contains(where: { $0.overlaps(range) }) { continue }
            guard let inner = match.group(1) ?? match.group(2) else { continue }
            let trimmed = inner.trimmingCharacters(in: .whitespaces)
            guard namePattern.matches(trimmed) else { continue }
            let name = collapse(trimmed)
            result.append(Candidate(range: range, key: name.lowercased(), name: name))
        }
        return result
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
    }

    private static let inlineCode = TextPattern(#"(?<!`)(`+)(?!`)[\s\S]*?(?<!`)\1(?!`)"#)

    /// Fenced blocks (``` or ~~~, to their closing fence or the end) and inline code spans.
    static func codeRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var open: (start: String.Index, fence: Character, length: Int)?
        var lineStart = text.startIndex
        var outside: [Range<String.Index>] = []
        var outsideStart = text.startIndex
        while lineStart < text.endIndex {
            let lineEnd = text[lineStart...].firstIndex(of: "\n") ?? text.endIndex
            let next = lineEnd < text.endIndex ? text.index(after: lineEnd) : text.endIndex
            let line = text[lineStart..<lineEnd]
            let indent = line.prefix(while: { $0 == " " })
            let rest = line.dropFirst(indent.count)
            if indent.count <= 3, let first = rest.first, first == "`" || first == "~" {
                let run = rest.prefix(while: { $0 == first }).count
                if let current = open {
                    if first == current.fence, run >= current.length, rest.dropFirst(run).allSatisfy(\.isWhitespace) {
                        ranges.append(current.start..<next)
                        open = nil
                        outsideStart = next
                    }
                } else if run >= 3 {
                    outside.append(outsideStart..<lineStart)
                    open = (lineStart, first, run)
                }
            }
            lineStart = next
        }
        if let current = open {
            ranges.append(current.start..<text.endIndex)
        } else {
            outside.append(outsideStart..<text.endIndex)
        }
        for part in outside where !part.isEmpty {
            ranges.append(contentsOf: inlineCode.allMatches(in: text, within: part).compactMap(\.range))
        }
        return ranges
    }

    // MARK: Front matter

    /// The keys of the front matter at the start of a text, between a first line `---` and
    /// the next `---` line. Nil when there is none (no first `---`, or no closing one).
    /// `key: value` gives the value with its quotes removed; `key: >`, `>-`, `|` and `|-` give
    /// the lines indented under it, folded with spaces (`>`) or kept as lines (`|`). Any other
    /// YAML (lists, nested maps) is skipped key by key.
    public static func readFrontMatter(_ text: String) -> [String: String]? {
        let lines = TextFiles.normaliseLineEnds(text).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        guard let close = lines.indices.dropFirst().first(where: { lines[$0].trimmingCharacters(in: .whitespaces) == "---" }) else { return nil }
        let body = Array(lines[1..<close])
        var values: [String: String] = [:]
        var index = 0
        while index < body.count {
            let line = body[index]
            index += 1
            let indent = indentation(line)
            guard let match = keyLine.firstMatch(in: line), let key = match.group(1) else { continue }
            let value = (match.group(2) ?? "").trimmingCharacters(in: .whitespaces)
            // The lines indented under this key.
            var block: [String] = []
            while index < body.count {
                let next = body[index]
                if next.trimmingCharacters(in: .whitespaces).isEmpty || indentation(next) > indent {
                    block.append(next)
                    index += 1
                } else {
                    break
                }
            }
            while let last = block.last, last.trimmingCharacters(in: .whitespaces).isEmpty { block.removeLast() }
            switch value {
            case ">", ">-", "|", "|-":
                values[key] = scalarBlock(block, folded: value.hasPrefix(">"))
            case "":
                // A list or a nested map: skipped.
                continue
            default:
                // Anchors, aliases and flow lists or maps are skipped.
                guard !value.hasPrefix("&"), !value.hasPrefix("*"), !value.hasPrefix("["), !value.hasPrefix("{") else { continue }
                values[key] = unquote(value)
            }
        }
        return values
    }

    /// The skill a text's front matter describes: a `name` and a `description`, both not
    /// empty, cut to 100 and 1024 code points. Nil when the text is not a skill.
    public static func skill(in text: String) -> Save.PromptInfo.Skill? {
        guard let values = readFrontMatter(text),
              let name = values["name"]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
              let description = values["description"]?.trimmingCharacters(in: .whitespacesAndNewlines), !description.isEmpty
        else { return nil }
        return Save.PromptInfo.Skill(name: cut(name, to: 100), description: cut(description, to: 1024))
    }

    /// The format after an edit, one way only: plain text that now starts with skill front
    /// matter becomes Markdown. Markdown never turns into plain text by itself.
    public static func formatAfterEdit(current: TextFormat, text: String) -> TextFormat {
        current == .text && skill(in: text) != nil ? .markdown : current
    }

    private static let keyLine = TextPattern(#"^\s*([A-Za-z0-9_][A-Za-z0-9_.-]*)\s*:(?:\s+(.*))?\s*$"#)

    private static func indentation(_ line: String) -> Int {
        line.prefix(while: { $0 == " " || $0 == "\t" }).count
    }

    private static func scalarBlock(_ lines: [String], folded: Bool) -> String {
        let shared = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(indentation).min() ?? 0
        let stripped = lines.map { line in
            line.trimmingCharacters(in: .whitespaces).isEmpty ? "" : String(line.dropFirst(shared))
        }
        guard folded else { return stripped.joined(separator: "\n") }
        var result = ""
        var pendingSpace = false
        for line in stripped {
            if line.isEmpty {
                result += "\n"
                pendingSpace = false
            } else {
                if pendingSpace { result += " " }
                result += line
                pendingSpace = true
            }
        }
        return result
    }

    private static func unquote(_ value: String) -> String {
        guard value.count >= 2, let first = value.first, let last = value.last, first == last, first == "\"" || first == "'" else { return value }
        return String(value.dropFirst().dropLast())
    }

    /// The text after the front matter, or the whole text when there is none.
    static func bodyAfterFrontMatter(_ text: String) -> Substring {
        let normal = TextFiles.normaliseLineEnds(text)
        guard readFrontMatter(normal) != nil else { return Substring(normal) }
        var lines = normal.split(separator: "\n", omittingEmptySubsequences: false)
        lines.removeFirst()
        guard let close = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) else { return Substring(normal) }
        return Substring(lines[(close + 1)...].joined(separator: "\n"))
    }

    // MARK: Titles

    /// The title of a prompt: the skill name; else, in Markdown, the first `# ` heading; else
    /// the first line that is not empty, without a leading `/imagine prompt:` or Markdown
    /// markers, white space collapsed. Cut at 60 code points. Never empty.
    public static func promptTitle(_ text: String, format: TextFormat, skill: Save.PromptInfo.Skill? = nil) -> String {
        if let name = skill?.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return cutTitle(collapseWhite(name))
        }
        let body = String(bodyAfterFrontMatter(text))
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
        if format == .markdown {
            // Lines share their indices with `body`, so they compare with its code ranges.
            let code = codeRanges(in: body)
            for line in lines {
                let trimmed = line.drop(while: { $0 == " " })
                guard trimmed.hasPrefix("# "), !code.contains(where: { $0.contains(line.startIndex) }) else { continue }
                let heading = cleanLine(String(trimmed.dropFirst(2)))
                if !heading.isEmpty { return cutTitle(heading) }
            }
        }
        for line in lines {
            var cleaned = line.trimmingCharacters(in: .whitespaces)
            if cleaned.lowercased().hasPrefix("/imagine prompt:") {
                cleaned = String(cleaned.dropFirst("/imagine prompt:".count))
            }
            cleaned = cleanLine(cleaned)
            if !cleaned.isEmpty { return cutTitle(cleaned) }
        }
        return untitled
    }

    private static let leadingMarkers = TextPattern(#"^(?:#{1,6}\s+|>\s*|[-*+]\s+|\d+[.)]\s+)+"#)
    private static let inlineMarkers = TextPattern(#"\*\*|__|~~|`|\*"#)

    /// A line without Markdown markers, white space collapsed.
    private static func cleanLine(_ line: String) -> String {
        let withoutLeading = leadingMarkers.replacing(in: line.trimmingCharacters(in: .whitespaces), with: "")
        return collapseWhite(inlineMarkers.replacing(in: withoutLeading, with: ""))
    }

    private static func collapseWhite(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Cut at 60 code points: on the last space at or before 60, with `…`; with no space, at
    /// 60 code points moved back so a character made of several (an emoji with a joiner) is
    /// never split, also with `…`.
    static func cutTitle(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        guard scalars.count > titleLength else { return text }
        if let space = scalars[...titleLength].lastIndex(of: " "), space > 0 {
            var kept = String(String.UnicodeScalarView(scalars[..<space]))
            kept = kept.trimmingCharacters(in: .whitespaces)
            if !kept.isEmpty { return kept + "…" }
        }
        return cut(text, to: titleLength) + "…"
    }

    /// At most `limit` code points, moved back to the start of a character.
    static func cut(_ text: String, to limit: Int) -> String {
        guard text.unicodeScalars.count > limit else { return text }
        var result = ""
        var count = 0
        for character in text {
            let size = character.unicodeScalars.count
            if count + size > limit { break }
            result.append(character)
            count += size
        }
        return result
    }
}
