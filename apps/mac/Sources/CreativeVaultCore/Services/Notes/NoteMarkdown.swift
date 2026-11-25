import Foundation

/// A stretch of a note's text with one set of inline styles.
public struct NoteRun: Equatable, Hashable, Sendable {
    public var text: String
    public var bold: Bool
    public var italic: Bool
    public var underline: Bool
    public var strikethrough: Bool
    /// A web address, when the text is a link.
    public var link: String?

    public init(_ text: String, bold: Bool = false, italic: Bool = false, underline: Bool = false, strikethrough: Bool = false, link: String? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.underline = underline
        self.strikethrough = strikethrough
        self.link = link
    }

    /// The same styles, whatever the text.
    func sameStyle(as other: NoteRun) -> Bool {
        bold == other.bold && italic == other.italic && underline == other.underline && strikethrough == other.strikethrough && link == other.link
    }

    var isPlain: Bool { !bold && !italic && !underline && !strikethrough && link == nil }
}

/// One paragraph of a note: one line in the editor and one line in `note.md`.
public struct NoteBlock: Equatable, Hashable, Sendable {
    public enum Style: String, CaseIterable, Sendable, Hashable {
        case title, heading, subheading, body, monospaced

        /// The name in the format bar and the Format menu.
        public var name: String {
            switch self {
            case .title: "Title"
            case .heading: "Heading"
            case .subheading: "Subheading"
            case .body: "Body"
            case .monospaced: "Monospaced"
            }
        }
    }

    public enum List: Equatable, Hashable, Sendable {
        case bulleted, dashed, numbered
        case checklist(checked: Bool)

        /// The same kind of list, checked or not.
        public func isSameKind(as other: List?) -> Bool {
            switch (self, other) {
            case (.bulleted, .bulleted?), (.dashed, .dashed?), (.numbered, .numbered?), (.checklist, .checklist?): true
            default: false
            }
        }
    }

    public var style: Style
    /// Only body paragraphs are in a list.
    public var list: List?
    /// How far a list item is indented, 0 to `NoteDocument.maxIndent`.
    public var indent: Int
    public var runs: [NoteRun]

    public init(_ style: Style = .body, list: List? = nil, indent: Int = 0, runs: [NoteRun] = []) {
        self.style = style
        self.list = style == .body ? list : nil
        self.indent = self.list == nil ? 0 : min(max(indent, 0), NoteDocument.maxIndent)
        self.runs = NoteBlock.tidy(runs, monospaced: style == .monospaced)
    }

    public init(_ style: Style = .body, list: List? = nil, indent: Int = 0, text: String) {
        self.init(style, list: list, indent: indent, runs: [NoteRun(text)])
    }

    public var text: String { runs.map(\.text).joined() }

    /// Runs joined when their styles match, with no empty ones. Monospaced text has no inline
    /// styles: the fence in `note.md` holds plain text.
    static func tidy(_ runs: [NoteRun], monospaced: Bool) -> [NoteRun] {
        var result: [NoteRun] = []
        for run in runs where !run.text.isEmpty {
            let run = monospaced ? NoteRun(run.text) : run
            if let last = result.last, last.sameStyle(as: run) {
                result[result.count - 1].text += run.text
            } else {
                result.append(run)
            }
        }
        return result
    }
}

/// A note as paragraphs, between the Markdown of `note.md` and the editor's text.
public struct NoteDocument: Equatable, Hashable, Sendable {
    public var blocks: [NoteBlock]

    /// The deepest a list item indents.
    public static let maxIndent = 4

    public init(blocks: [NoteBlock] = []) {
        self.blocks = blocks
    }

    /// The number of each numbered item, nil for the others. Numbers count up through the
    /// items in a row at one indent, start again after anything else at that indent or above,
    /// and go on after deeper items.
    public var numbers: [Int?] {
        NoteDocument.numbers(blocks.map { ($0.list, $0.indent) })
    }

    /// `numbers` for paragraphs given as their list and indent, for the editor.
    public static func numbers(_ items: [(list: NoteBlock.List?, indent: Int)]) -> [Int?] {
        var counters: [Int: Int] = [:]
        return items.map { item in
            guard let list = item.list else {
                counters = [:]
                return nil
            }
            counters = counters.filter { $0.key <= item.indent }
            guard list == .numbered else {
                counters[item.indent] = 0
                return nil
            }
            let next = (counters[item.indent] ?? 0) + 1
            counters[item.indent] = next
            return next
        }
    }
}

/// A line of a note's card: its text and the mark in front of it.
public struct NoteExcerptLine: Equatable, Hashable, Sendable {
    public enum Marker: Equatable, Hashable, Sendable {
        case none, bullet, dash
        case number(Int)
        case checkbox(checked: Bool)
    }

    public var text: String
    public var marker: Marker
    public var indent: Int
    public var style: NoteBlock.Style
}

/// `note.md`, the single truth of a note's text: one paragraph per line, in the Markdown any
/// editor reads.
///
/// ```
/// # Title                  ## Heading                ### Subheading
/// * bulleted               - dashed                  1. numbered
/// - [ ] to do              - [x] done                a tab indents a list item
/// **bold** *italic* <u>underline</u> ~~strikethrough~~ [link](https://…)
/// ```
/// Monospaced lines sit in a fence. Characters that would read as Markdown are escaped with a
/// backslash, so text comes back exactly as typed.
public enum NoteMarkdown {
    /// The title of a note with no words yet.
    public static let untitled = "New note"

    // MARK: Writing

    public static func render(_ document: NoteDocument) -> String {
        guard !document.blocks.isEmpty else { return "" }
        var lines: [String] = []
        let numbers = document.numbers
        var index = 0
        let blocks = document.blocks
        while index < blocks.count {
            let block = blocks[index]
            if block.style == .monospaced {
                var code: [String] = []
                while index < blocks.count, blocks[index].style == .monospaced {
                    code.append(blocks[index].text)
                    index += 1
                }
                let fence = String(repeating: "`", count: fenceLength(code))
                lines.append(fence)
                lines.append(contentsOf: code)
                lines.append(fence)
                continue
            }
            lines.append(line(for: block, number: numbers[index]))
            index += 1
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// One block as one line.
    static func line(for block: NoteBlock, number: Int?) -> String {
        let inline = inlineMarkdown(block.runs)
        switch block.style {
        case .title: return inline.isEmpty ? "#" : "# \(inline)"
        case .heading: return inline.isEmpty ? "##" : "## \(inline)"
        case .subheading: return inline.isEmpty ? "###" : "### \(inline)"
        case .monospaced: return block.text
        case .body: break
        }
        guard let list = block.list else { return escapeLineStart(inline) }
        let marker: String = switch list {
        case .bulleted: "*"
        case .dashed: "-"
        case .numbered: "\(number ?? 1)."
        case .checklist(let checked): checked ? "- [x]" : "- [ ]"
        }
        let indent = String(repeating: "\t", count: block.indent)
        return inline.isEmpty ? indent + marker : "\(indent)\(marker) \(inline)"
    }

    /// Three backticks, or one more than the longest run of backticks that starts a line.
    static func fenceLength(_ lines: [String]) -> Int {
        let longest = lines.map { line in
            let indent = line.prefix { $0 == " " }
            return indent.count <= 3 ? line.dropFirst(indent.count).prefix { $0 == "`" }.count : 0
        }.max() ?? 0
        return max(3, longest + 1)
    }

    /// The inline styles in a fixed order (bold, italic, strikethrough, underline), so the
    /// asterisks between two runs always read back the same way. A link holds its own styles.
    static func inlineMarkdown(_ runs: [NoteRun]) -> String {
        var out = ""
        var index = 0
        while index < runs.count {
            if let link = runs[index].link {
                var group: [NoteRun] = []
                while index < runs.count, runs[index].link == link {
                    var run = runs[index]
                    run.link = nil
                    group.append(run)
                    index += 1
                }
                out += "[\(styled(group))](\(destination(link)))"
            } else {
                var group: [NoteRun] = []
                while index < runs.count, runs[index].link == nil {
                    group.append(runs[index])
                    index += 1
                }
                out += styled(group)
            }
        }
        return out
    }

    enum Mark: CaseIterable {
        case bold, italic, strikethrough, underline

        var open: String {
            switch self {
            case .bold: "**"
            case .italic: "*"
            case .strikethrough: "~~"
            case .underline: "<u>"
            }
        }

        var close: String { self == .underline ? "</u>" : open }

        func on(_ run: NoteRun) -> Bool {
            switch self {
            case .bold: run.bold
            case .italic: run.italic
            case .strikethrough: run.strikethrough
            case .underline: run.underline
            }
        }
    }

    /// Runs with their marks. The marks open in `Mark` order; at each change the ones that
    /// end, and every one opened after them, close, and those still wanted open again.
    static func styled(_ runs: [NoteRun]) -> String {
        var out = ""
        var open: [Mark] = []
        for run in edgeSpacesOutside(runs) {
            let wanted = Mark.allCases.filter { $0.on(run) }
            var keep = 0
            while keep < open.count, keep < wanted.count, open[keep] == wanted[keep] { keep += 1 }
            for mark in open[keep...].reversed() { out += mark.close }
            open.removeSubrange(keep...)
            for mark in wanted[keep...] {
                out += mark.open
                open.append(mark)
            }
            out += escape(run.text)
        }
        for mark in open.reversed() { out += mark.close }
        return out
    }

    /// Spaces at the edges of bold or italic text go outside its asterisks, where every
    /// Markdown reader expects them: `**bold** next`, never `**bold **next`.
    static func edgeSpacesOutside(_ runs: [NoteRun]) -> [NoteRun] {
        var out: [NoteRun] = []
        for run in runs {
            guard run.bold || run.italic else { out.append(run); continue }
            let characters = Array(run.text)
            let lead = characters.prefix { $0.isWhitespace }.count
            guard lead < characters.count else {
                out.append(NoteRun(run.text, underline: run.underline, strikethrough: run.strikethrough))
                continue
            }
            let trail = characters.reversed().prefix { $0.isWhitespace }.count
            var plain = run
            plain.bold = false
            plain.italic = false
            if lead > 0 { plain.text = String(characters[..<lead]); out.append(plain) }
            var middle = run
            middle.text = String(characters[lead..<(characters.count - trail)])
            out.append(middle)
            if trail > 0 { plain.text = String(characters[(characters.count - trail)...]); out.append(plain) }
        }
        return NoteBlock.tidy(out, monospaced: false)
    }

    /// A link's address, in angle brackets when it holds a space or a bracket.
    static func destination(_ url: String) -> String {
        url.contains(where: { $0 == " " || $0 == "(" || $0 == ")" || $0 == "<" || $0 == ">" })
            ? "<\(url.replacingOccurrences(of: ">", with: "%3E").replacingOccurrences(of: "<", with: "%3C"))>"
            : url
    }

    /// Backslashes before the characters that would read as Markdown. An underscore inside a
    /// word (`snake_case`) is left as it is: no Markdown reads it as emphasis.
    static func escape(_ text: String) -> String {
        let characters = Array(text)
        var out = ""
        for (index, character) in characters.enumerated() {
            switch character {
            case "\\", "*", "~", "[", "]", "<", "`":
                out.append("\\")
            case "_":
                let before = index > 0 ? characters[index - 1] : " "
                let after = index + 1 < characters.count ? characters[index + 1] : " "
                if !(before.isLetter || before.isNumber) || !(after.isLetter || after.isNumber) { out.append("\\") }
            default:
                break
            }
            out.append(character)
        }
        return out
    }

    /// A body line that would read as a heading, a list, a quote or a rule gets a backslash.
    static func escapeLineStart(_ line: String) -> String {
        let leading = line.prefix { $0 == " " || $0 == "\t" }
        let rest = line.dropFirst(leading.count)
        guard let first = rest.first else { return line }
        if "#>-+=".contains(first) { return leading + "\\" + rest }
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        if !digits.isEmpty, let next = rest.dropFirst(digits.count).first, next == "." || next == ")" {
            return leading + digits + "\\" + rest.dropFirst(digits.count)
        }
        return line
    }

    // MARK: Reading

    public static func parse(_ markdown: String) -> NoteDocument {
        let text = TextFiles.normaliseLineEnds(markdown)
        guard !text.isEmpty else { return NoteDocument() }
        var lines = text.components(separatedBy: "\n")
        if text.hasSuffix("\n") { lines.removeLast() }
        var blocks: [NoteBlock] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if let fence = fenceOpening(line) {
                index += 1
                while index < lines.count, !closes(fence, lines[index]) {
                    blocks.append(NoteBlock(.monospaced, text: lines[index]))
                    index += 1
                }
                index += 1
                continue
            }
            blocks.append(block(from: line))
            index += 1
        }
        return NoteDocument(blocks: blocks)
    }

    /// A line of three or more backticks or tildes, up to three spaces in.
    static func fenceOpening(_ line: String) -> (character: Character, count: Int)? {
        let indent = line.prefix { $0 == " " }
        guard indent.count <= 3 else { return nil }
        let rest = line.dropFirst(indent.count)
        guard let first = rest.first, first == "`" || first == "~" else { return nil }
        let run = rest.prefix { $0 == first }
        guard run.count >= 3 else { return nil }
        // A backtick fence's language word never holds a backtick.
        if first == "`", rest.dropFirst(run.count).contains("`") { return nil }
        return (first, run.count)
    }

    /// A closing fence: up to three spaces in, as an opening one, never a tab. A line that
    /// starts with a tab is monospaced text.
    static func closes(_ fence: (character: Character, count: Int), _ line: String) -> Bool {
        let indent = line.prefix { $0 == " " }
        guard indent.count <= 3 else { return false }
        let rest = line.dropFirst(indent.count)
        guard rest.first == fence.character else { return false }
        let marks = rest.trimmingCharacters(in: .whitespaces)
        return marks.count >= fence.count && marks.allSatisfy { $0 == fence.character }
    }

    static func block(from line: String) -> NoteBlock {
        // Headings: one to three marks, deeper ones read as a subheading.
        let hashes = line.prefix { $0 == "#" }
        if (1...6).contains(hashes.count) {
            let rest = line.dropFirst(hashes.count)
            if rest.isEmpty || rest.first == " " || rest.first == "\t" {
                let style: NoteBlock.Style = hashes.count == 1 ? .title : hashes.count == 2 ? .heading : .subheading
                // The one space after the marks is the separator; more spaces or tabs are words.
                return NoteBlock(style, runs: inlineRuns(String(rest.dropFirst())))
            }
        }
        if let item = listItem(line) { return item }
        return NoteBlock(.body, runs: inlineRuns(line))
    }

    /// A list item: tabs (one level each) or spaces (two a level), then its marker.
    static func listItem(_ line: String) -> NoteBlock? {
        var level = 0
        var spaces = 0
        var rest = Substring(line)
        while let first = rest.first, first == "\t" || first == " " {
            if first == "\t" { level += 1 } else { spaces += 1 }
            rest = rest.dropFirst()
        }
        level += spaces / 2
        func content(after marker: Int) -> Substring? {
            let after = rest.dropFirst(marker)
            if after.isEmpty { return after }
            guard after.first == " " || after.first == "\t" else { return nil }
            return after.dropFirst()
        }
        if let first = rest.first, first == "-" || first == "*" || first == "+", let after = content(after: 1) {
            // A checkbox right after the marker.
            for (box, checked) in [("[ ]", false), ("[x]", true), ("[X]", true)] where after.hasPrefix(box) {
                let tail = after.dropFirst(3)
                if tail.isEmpty || tail.first == " " || tail.first == "\t" {
                    return NoteBlock(.body, list: .checklist(checked: checked), indent: level, runs: inlineRuns(String(tail.dropFirst())))
                }
            }
            return NoteBlock(.body, list: first == "-" ? .dashed : .bulleted, indent: level, runs: inlineRuns(String(after)))
        }
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        if (1...9).contains(digits.count), let mark = rest.dropFirst(digits.count).first, mark == "." || mark == ")",
           let after = content(after: digits.count + 1) {
            return NoteBlock(.body, list: .numbered, indent: level, runs: inlineRuns(String(after)))
        }
        return nil
    }

    /// Inline Markdown as runs: emphasis with asterisks or underscores, `~~`, `<u>`, links,
    /// autolinks and backslash escapes. A mark with nothing to close it stays as typed.
    static func inlineRuns(_ text: String) -> [NoteRun] {
        var reader = InlineReader(Array(text))
        return NoteBlock.tidy(reader.read(), monospaced: false)
    }

    // MARK: Reading a note

    /// The first line with words in it, without its Markdown, at most 200 characters, else
    /// "New note".
    public static func title(of markdown: String) -> String {
        for block in parse(markdown).blocks {
            let words = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { continue }
            let collapsed = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return String(collapsed.prefix(200))
        }
        return untitled
    }

    /// The words of a note, one paragraph a line, for search.
    public static func plainText(_ markdown: String) -> String {
        parse(markdown).blocks.map(\.text).joined(separator: "\n")
    }

    /// The lines a card shows under the title: the paragraphs with words in them after the
    /// first, with their list marks.
    public static func excerpt(_ markdown: String, lines limit: Int) -> [NoteExcerptLine] {
        let document = parse(markdown)
        let numbers = document.numbers
        var lines: [NoteExcerptLine] = []
        var seenTitle = false
        for (index, block) in document.blocks.enumerated() {
            let words = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { continue }
            guard seenTitle else {
                seenTitle = true
                continue
            }
            guard lines.count < limit else { break }
            let marker: NoteExcerptLine.Marker = switch block.list {
            case .bulleted?: .bullet
            case .dashed?: .dash
            case .numbered?: .number(numbers[index] ?? 1)
            case .checklist(let checked)?: .checkbox(checked: checked)
            case nil: .none
            }
            lines.append(NoteExcerptLine(text: words, marker: marker, indent: block.indent, style: block.style))
        }
        return lines
    }
}

/// Reads one line of inline Markdown. Asterisks follow the writer's rule: the marks open in a
/// fixed order, and a run of asterisks first closes what is open from the inside out, then
/// opens. Underscores, written by other apps, follow CommonMark's rule for words.
private struct InlineReader {
    let chars: [Character]
    var position = 0
    var bold = false
    var italic = false
    var underline = false
    var strikethrough = false
    /// Open asterisk marks, innermost last.
    var stars: [NoteMarkdown.Mark] = []
    var underscoreBold = false
    var underscoreItalic = false
    var runs: [NoteRun] = []
    var current = ""
    let link: String?

    init(_ chars: [Character], link: String? = nil) {
        self.chars = chars
        self.link = link
    }

    mutating func read() -> [NoteRun] {
        while position < chars.count {
            let c = chars[position]
            switch c {
            case "\\" where position + 1 < chars.count && isPunctuation(chars[position + 1]):
                current.append(chars[position + 1])
                position += 2
            case "*":
                readStars()
            case "_":
                readUnderscores()
            case "~" where peek("~~"):
                if strikethrough || hasLater("~~", from: position + 2) {
                    flush()
                    strikethrough.toggle()
                    position += 2
                } else {
                    current.append("~~")
                    position += 2
                }
            case "<" where peek("<u>") && !underline && hasLater("</u>", from: position + 3):
                flush()
                underline = true
                position += 3
            case "<" where peek("</u>") && underline:
                flush()
                underline = false
                position += 4
            case "<" where link == nil:
                if let (url, end) = autolink() {
                    flush()
                    runs.append(NoteRun(url, bold: bold, italic: italic, underline: underline, strikethrough: strikethrough, link: url))
                    position = end
                } else {
                    current.append(c)
                    position += 1
                }
            case "[" where link == nil:
                if let (inner, url, end) = linkAhead() {
                    flush()
                    var reader = InlineReader(inner, link: url)
                    reader.bold = bold
                    reader.italic = italic
                    reader.underline = underline
                    reader.strikethrough = strikethrough
                    runs.append(contentsOf: reader.read())
                    position = end
                } else {
                    current.append(c)
                    position += 1
                }
            default:
                current.append(c)
                position += 1
            }
        }
        flush()
        return runs
    }

    func isPunctuation(_ c: Character) -> Bool {
        c.isASCII && (c.isPunctuation || c.isSymbol)
    }

    func peek(_ string: String) -> Bool {
        let s = Array(string)
        guard position + s.count <= chars.count else { return false }
        return Array(chars[position..<(position + s.count)]) == s
    }

    func hasLater(_ string: String, from start: Int) -> Bool {
        let s = Array(string)
        var i = start
        while i + s.count <= chars.count {
            if chars[i] == "\\" { i += 2; continue }
            if Array(chars[i..<(i + s.count)]) == s { return true }
            i += 1
        }
        return false
    }

    mutating func flush() {
        guard !current.isEmpty else { return }
        runs.append(NoteRun(current, bold: bold || underscoreBold, italic: italic || underscoreItalic, underline: underline, strikethrough: strikethrough, link: link))
        current = ""
    }

    /// A run of asterisks: closes from the inside out while the innermost open asterisk mark
    /// fits, then opens bold (two) and italic (one) when something later can close them.
    mutating func readStars() {
        var count = 0
        while position + count < chars.count, chars[position + count] == "*" { count += 1 }
        position += count
        let after = position < chars.count ? chars[position] : " "
        var left = count
        var changed = false
        while left > 0, let top = stars.last {
            let size = top == .bold ? 2 : 1
            guard left >= size else { break }
            flushIfNeeded(&changed)
            stars.removeLast()
            if top == .bold { bold = false } else { italic = false }
            left -= size
        }
        guard left > 0 else { return }
        // Opening needs words after it and a closer later on the line.
        if !after.isWhitespace, hasLater("*", from: position) {
            if left >= 2, !bold {
                flushIfNeeded(&changed)
                bold = true
                stars.append(.bold)
                left -= 2
            }
            if left >= 1, !italic {
                flushIfNeeded(&changed)
                italic = true
                stars.append(.italic)
                left -= 1
            }
        }
        current += String(repeating: "*", count: left)
    }

    mutating func flushIfNeeded(_ changed: inout Bool) {
        if !changed {
            flush()
            changed = true
        }
    }

    /// `_italic_` and `__bold__`, only at the edges of words, as CommonMark reads them.
    mutating func readUnderscores() {
        var count = 0
        while position + count < chars.count, chars[position + count] == "_" { count += 1 }
        let before = position > 0 ? chars[position - 1] : " "
        let after = position + count < chars.count ? chars[position + count] : " "
        let wordBefore = before.isLetter || before.isNumber
        let wordAfter = after.isLetter || after.isNumber
        let size = count >= 2 ? 2 : 1
        let isOpen = size == 2 ? underscoreBold : underscoreItalic
        if isOpen, !before.isWhitespace, !wordAfter, count == size {
            flush()
            if size == 2 { underscoreBold = false } else { underscoreItalic = false }
            position += size
            return
        }
        let closer = String(repeating: "_", count: size)
        if !isOpen, !wordBefore, !after.isWhitespace, count == size, hasLater(closer, from: position + size) {
            flush()
            if size == 2 { underscoreBold = true } else { underscoreItalic = true }
            position += size
            return
        }
        current += String(repeating: "_", count: count)
        position += count
    }

    /// `<https://…>`: an address with no space, between angle brackets.
    func autolink() -> (String, Int)? {
        var i = position + 1
        var url = ""
        while i < chars.count, chars[i] != ">" {
            if chars[i] == " " || chars[i] == "<" { return nil }
            url.append(chars[i])
            i += 1
        }
        guard i < chars.count, url.contains(":"), let scheme = url.split(separator: ":").first,
              scheme.allSatisfy({ $0.isLetter }) else { return nil }
        return (url, i + 1)
    }

    /// `[text](address)` or `[text](<address>)`: the text, the address and where it ends.
    func linkAhead() -> ([Character], String, Int)? {
        var depth = 0
        var i = position
        var close = -1
        while i < chars.count {
            let c = chars[i]
            if c == "\\" { i += 2; continue }
            if c == "[" { depth += 1 }
            if c == "]" {
                depth -= 1
                if depth == 0 { close = i; break }
            }
            i += 1
        }
        guard close > position, close + 1 < chars.count, chars[close + 1] == "(" else { return nil }
        var j = close + 2
        var url = ""
        if j < chars.count, chars[j] == "<" {
            j += 1
            while j < chars.count, chars[j] != ">" { url.append(chars[j]); j += 1 }
            guard j + 1 < chars.count, chars[j + 1] == ")" else { return nil }
            j += 2
        } else {
            var parens = 0
            while j < chars.count {
                let c = chars[j]
                if c == " " { return nil }
                if c == "(" { parens += 1 }
                if c == ")" {
                    if parens == 0 { break }
                    parens -= 1
                }
                url.append(c)
                j += 1
            }
            guard j < chars.count else { return nil }
            j += 1
        }
        guard !url.isEmpty else { return nil }
        return (Array(chars[(position + 1)..<close]), url, j)
    }
}
