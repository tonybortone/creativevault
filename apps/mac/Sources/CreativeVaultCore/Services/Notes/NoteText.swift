import AppKit

/// A note as the editor's attributed text, and back. Each paragraph carries its style, its list,
/// whether it is checked and its indent as attributes on every character, its line break
/// included; bold and italic are attributes too, so the font can always be worked out again.
/// List marks are not characters: the editor draws them in the margin, so the text is exactly
/// the words typed.
public enum NoteText {
    /// Sizes in points, from the app's type scale (SF Pro, SF Mono for monospaced).
    public struct Typography: Sendable, Equatable {
        public var title: CGFloat
        public var heading: CGFloat
        public var subheading: CGFloat
        public var body: CGFloat
        public var monospaced: CGFloat
        /// The margin a list item's mark sits in.
        public var listIndent: CGFloat
        /// How much further each indent level goes.
        public var indentStep: CGFloat

        public init(title: CGFloat = 28, heading: CGFloat = 22, subheading: CGFloat = 17, body: CGFloat = 15, monospaced: CGFloat = 14, listIndent: CGFloat = 28, indentStep: CGFloat = 24) {
            self.title = title
            self.heading = heading
            self.subheading = subheading
            self.body = body
            self.monospaced = monospaced
            self.listIndent = listIndent
            self.indentStep = indentStep
        }

        public static let standard = Typography()

        public func size(for style: NoteBlock.Style) -> CGFloat {
            switch style {
            case .title: title
            case .heading: heading
            case .subheading: subheading
            case .body: body
            case .monospaced: monospaced
            }
        }

        func weight(for style: NoteBlock.Style) -> NSFont.Weight {
            switch style {
            case .title, .heading: .bold
            case .subheading: .semibold
            case .body, .monospaced: .regular
            }
        }

        /// Where a list item's text starts.
        public func textIndent(list: NoteBlock.List?, indent: Int) -> CGFloat {
            guard list != nil else { return 0 }
            return listIndent + CGFloat(indent) * indentStep
        }
    }

    /// Text colours, from the app's tokens.
    public struct Palette: @unchecked Sendable {
        public var text: NSColor
        /// Checked items.
        public var done: NSColor

        public init(text: NSColor, done: NSColor) {
            self.text = text
            self.done = done
        }

        public static let standard = Palette(text: .textColor, done: .secondaryLabelColor)
    }

    public enum Inline: Sendable { case bold, italic, underline, strikethrough }

    public static let styleKey = NSAttributedString.Key("CVNoteStyle")
    public static let listKey = NSAttributedString.Key("CVNoteList")
    public static let checkedKey = NSAttributedString.Key("CVNoteChecked")
    public static let indentKey = NSAttributedString.Key("CVNoteIndent")
    public static let boldKey = NSAttributedString.Key("CVNoteBold")
    public static let italicKey = NSAttributedString.Key("CVNoteItalic")

    // MARK: Converting

    public static func attributed(_ document: NoteDocument, typography: Typography = .standard, palette: Palette = .standard) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for (index, block) in document.blocks.enumerated() {
            let paragraph = blockAttributes(block.style, list: block.list, indent: block.indent)
            for run in block.runs {
                var attributes = paragraph
                if run.bold { attributes[boldKey] = true }
                if run.italic { attributes[italicKey] = true }
                if run.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                if run.strikethrough { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                if let link = run.link { attributes[.link] = URL(string: link) ?? link }
                text.append(NSAttributedString(string: run.text, attributes: attributes))
            }
            if index < document.blocks.count - 1 {
                text.append(NSAttributedString(string: "\n", attributes: paragraph))
            }
        }
        normalise(text, range: NSRange(location: 0, length: text.length), typography: typography, palette: palette)
        return text
    }

    /// The paragraphs of the text. `trailing` gives the attributes of a last paragraph that has
    /// no characters yet (the caret after a final line break): the editor's typing attributes.
    public static func document(from text: NSAttributedString, trailing: [NSAttributedString.Key: Any]? = nil) -> NoteDocument {
        let string = text.string as NSString
        var blocks: [NoteBlock] = []
        var location = 0
        while true {
            let lineEnd = string.range(of: "\n", options: [], range: NSRange(location: location, length: string.length - location))
            let end = lineEnd.location == NSNotFound ? string.length : lineEnd.location
            let range = NSRange(location: location, length: end - location)
            let format: (style: NoteBlock.Style, list: NoteBlock.List?, indent: Int)
            if location < string.length {
                format = blockFormat(text.attributes(at: location, effectiveRange: nil))
            } else {
                format = blockFormat(trailing ?? [:])
            }
            var runs: [NoteRun] = []
            text.enumerateAttributes(in: range, options: []) { attributes, runRange, _ in
                runs.append(NoteRun(
                    string.substring(with: runRange),
                    bold: attributes[boldKey] as? Bool == true,
                    italic: attributes[italicKey] as? Bool == true,
                    underline: (attributes[.underlineStyle] as? Int ?? 0) != 0,
                    strikethrough: (attributes[.strikethroughStyle] as? Int ?? 0) != 0,
                    link: linkString(attributes[.link])
                ))
            }
            blocks.append(NoteBlock(format.style, list: format.list, indent: format.indent, runs: runs))
            guard lineEnd.location != NSNotFound else { break }
            location = end + 1
        }
        // An empty text is an empty note, not one empty paragraph.
        if blocks.count == 1, blocks[0].runs.isEmpty, trailing == nil { return NoteDocument() }
        return NoteDocument(blocks: blocks)
    }

    static func linkString(_ value: Any?) -> String? {
        switch value {
        case let url as URL: url.absoluteString
        case let string as String: string.isEmpty ? nil : string
        default: nil
        }
    }

    /// The paragraph attributes of a block: style, list, checked and indent.
    public static func blockAttributes(_ style: NoteBlock.Style, list: NoteBlock.List?, indent: Int) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [styleKey: style.rawValue]
        guard style == .body, let list else { return attributes }
        switch list {
        case .bulleted: attributes[listKey] = "bulleted"
        case .dashed: attributes[listKey] = "dashed"
        case .numbered: attributes[listKey] = "numbered"
        case .checklist(let checked):
            attributes[listKey] = "checklist"
            attributes[checkedKey] = checked
        }
        attributes[indentKey] = min(max(indent, 0), NoteDocument.maxIndent)
        return attributes
    }

    /// Style, list and indent from a character's attributes; body when there are none.
    public static func blockFormat(_ attributes: [NSAttributedString.Key: Any]) -> (style: NoteBlock.Style, list: NoteBlock.List?, indent: Int) {
        let style = (attributes[styleKey] as? String).flatMap(NoteBlock.Style.init(rawValue:)) ?? .body
        guard style == .body else { return (style, nil, 0) }
        let list: NoteBlock.List? = switch attributes[listKey] as? String {
        case "bulleted": .bulleted
        case "dashed": .dashed
        case "numbered": .numbered
        case "checklist": .checklist(checked: attributes[checkedKey] as? Bool == true)
        default: nil
        }
        return (style, list, list == nil ? 0 : min(max(attributes[indentKey] as? Int ?? 0, 0), NoteDocument.maxIndent))
    }

    // MARK: Looks

    public static func font(_ style: NoteBlock.Style, bold: Bool, italic: Bool, typography: Typography = .standard) -> NSFont {
        let size = typography.size(for: style)
        if style == .monospaced { return .monospacedSystemFont(ofSize: size, weight: .regular) }
        let base = typography.weight(for: style)
        var font = NSFont.systemFont(ofSize: size, weight: bold && base == .regular ? .bold : (bold ? .heavy : base))
        if italic {
            let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
            font = NSFont(descriptor: descriptor, size: size) ?? font
        }
        return font
    }

    public static func paragraphStyle(_ style: NoteBlock.Style, list: NoteBlock.List?, indent: Int, typography: Typography = .standard) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        let start = typography.textIndent(list: list, indent: indent)
        paragraph.firstLineHeadIndent = start
        paragraph.headIndent = start
        paragraph.lineHeightMultiple = style == .monospaced ? 1.15 : 1.2
        switch style {
        case .title:
            paragraph.paragraphSpacing = 6
        case .heading:
            paragraph.paragraphSpacingBefore = 6
            paragraph.paragraphSpacing = 4
        case .subheading:
            paragraph.paragraphSpacingBefore = 4
            paragraph.paragraphSpacing = 2
        case .body, .monospaced:
            paragraph.paragraphSpacing = 2
        }
        return paragraph
    }

    /// Makes every paragraph the range touches whole again: its style, list and indent from its
    /// first character on all of it, then the font, spacing and colour that follow from them.
    /// A paragraph pasted or typed with no style of its own is body. Monospaced text keeps no
    /// inline styles, as `note.md` keeps none.
    public static func normalise(_ storage: NSMutableAttributedString, range: NSRange, typography: Typography = .standard, palette: Palette = .standard) {
        for paragraph in paragraphRanges(in: storage.string as NSString, covering: range) where paragraph.length > 0 {
            let format = blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil))
            let block = blockAttributes(format.style, list: format.list, indent: format.indent)
            for key in [styleKey, listKey, checkedKey, indentKey] { storage.removeAttribute(key, range: paragraph) }
            storage.addAttributes(block, range: paragraph)
            if format.style == .monospaced {
                for key in [boldKey, italicKey, .underlineStyle, .strikethroughStyle, .link] { storage.removeAttribute(key, range: paragraph) }
            }
            storage.addAttribute(.paragraphStyle, value: paragraphStyle(format.style, list: format.list, indent: format.indent, typography: typography), range: paragraph)
            var done = false
            if case .checklist(let checked)? = format.list { done = checked }
            storage.addAttribute(.foregroundColor, value: done ? palette.done : palette.text, range: paragraph)
            storage.enumerateAttributes(in: paragraph, options: []) { attributes, run, _ in
                let value = font(format.style, bold: attributes[boldKey] as? Bool == true, italic: attributes[italicKey] as? Bool == true, typography: typography)
                storage.addAttribute(.font, value: value, range: run)
            }
        }
    }

    /// The attributes text typed at the caret takes: the paragraph's own format, the inline
    /// styles of the text before it, and the looks that follow.
    public static func typingAttributes(style: NoteBlock.Style, list: NoteBlock.List?, indent: Int, inline: [NSAttributedString.Key: Any] = [:], typography: Typography = .standard, palette: Palette = .standard) -> [NSAttributedString.Key: Any] {
        var attributes = blockAttributes(style, list: list, indent: indent)
        let keys: [NSAttributedString.Key] = style == .monospaced ? [] : [boldKey, italicKey, .underlineStyle, .strikethroughStyle]
        for key in keys { if let value = inline[key] { attributes[key] = value } }
        attributes[.font] = font(style, bold: attributes[boldKey] as? Bool == true, italic: attributes[italicKey] as? Bool == true, typography: typography)
        attributes[.paragraphStyle] = paragraphStyle(style, list: list, indent: indent, typography: typography)
        var done = false
        if case .checklist(let checked)? = list { done = checked }
        attributes[.foregroundColor] = done ? palette.done : palette.text
        return attributes
    }

    /// Each paragraph the range touches, with its line break. A caret after a final line break
    /// touches no paragraph: that empty line is the editor's typing attributes.
    public static func paragraphRanges(in string: NSString, covering range: NSRange) -> [NSRange] {
        guard string.length > 0 else { return [] }
        let start = min(range.location, string.length)
        var location = string.paragraphRange(for: NSRange(location: start, length: 0)).location
        let end = min(range.location + range.length, string.length)
        var result: [NSRange] = []
        repeat {
            let paragraph = string.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }
            result.append(paragraph)
            location = paragraph.location + paragraph.length
        } while location < end && location < string.length
        return result
    }

    // MARK: Editing

    /// Title, heading, subheading, body or monospaced, for each paragraph the range touches.
    /// Only body paragraphs keep a list.
    public static func setStyle(_ style: NoteBlock.Style, in storage: NSMutableAttributedString, range: NSRange, typography: Typography = .standard, palette: Palette = .standard) {
        for paragraph in paragraphRanges(in: storage.string as NSString, covering: range) {
            storage.addAttribute(styleKey, value: style.rawValue, range: paragraph)
            if style != .body {
                for key in [listKey, checkedKey, indentKey] { storage.removeAttribute(key, range: paragraph) }
            }
        }
        normalise(storage, range: range, typography: typography, palette: palette)
    }

    /// A list for each paragraph the range touches, as body text. When they are all in that
    /// list already, the list goes, like the format bar's toggle.
    public static func setList(_ list: NoteBlock.List, in storage: NSMutableAttributedString, range: NSRange, typography: Typography = .standard, palette: Palette = .standard) {
        let paragraphs = paragraphRanges(in: storage.string as NSString, covering: range)
        guard !paragraphs.isEmpty else { return }
        let all = paragraphs.allSatisfy { list.isSameKind(as: blockFormat(storage.attributes(at: $0.location, effectiveRange: nil)).list) }
        for paragraph in paragraphs {
            let current = blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil))
            storage.addAttribute(styleKey, value: NoteBlock.Style.body.rawValue, range: paragraph)
            for key in [listKey, checkedKey, indentKey] { storage.removeAttribute(key, range: paragraph) }
            guard !all else { continue }
            var next = list
            if case .checklist? = current.list, case .checklist = list { next = current.list ?? list }
            let attributes = blockAttributes(.body, list: next, indent: current.list == nil ? 0 : current.indent)
            storage.addAttributes(attributes, range: paragraph)
        }
        normalise(storage, range: range, typography: typography, palette: palette)
    }

    /// Ticks or unticks the checklist item at `index`. Nothing for any other paragraph.
    @discardableResult
    public static func toggleChecked(in storage: NSMutableAttributedString, at index: Int, typography: Typography = .standard, palette: Palette = .standard) -> Bool {
        guard let paragraph = paragraphRanges(in: storage.string as NSString, covering: NSRange(location: index, length: 0)).first else { return false }
        guard case .checklist(let checked)? = blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil)).list else { return false }
        storage.addAttribute(checkedKey, value: !checked, range: paragraph)
        normalise(storage, range: paragraph, typography: typography, palette: palette)
        return true
    }

    /// Moves the list items the range touches in or out, 0 to `NoteDocument.maxIndent`.
    public static func setIndent(by delta: Int, in storage: NSMutableAttributedString, range: NSRange, typography: Typography = .standard, palette: Palette = .standard) {
        for paragraph in paragraphRanges(in: storage.string as NSString, covering: range) {
            let format = blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil))
            guard format.list != nil else { continue }
            storage.addAttribute(indentKey, value: min(max(format.indent + delta, 0), NoteDocument.maxIndent), range: paragraph)
        }
        normalise(storage, range: range, typography: typography, palette: palette)
    }

    /// Whether every character in the range has the style.
    public static func isOn(_ inline: Inline, in text: NSAttributedString, range: NSRange) -> Bool {
        guard range.length > 0, range.location + range.length <= text.length else { return false }
        var all = true
        text.enumerateAttribute(key(for: inline), in: range, options: []) { value, _, stop in
            let on = switch inline {
            case .bold, .italic: value as? Bool == true
            case .underline, .strikethrough: (value as? Int ?? 0) != 0
            }
            if !on {
                all = false
                stop.pointee = true
            }
        }
        return all
    }

    /// Bold, italic, underline or strikethrough on the range, or off when all of it has it.
    public static func toggle(_ inline: Inline, in storage: NSMutableAttributedString, range: NSRange, typography: Typography = .standard, palette: Palette = .standard) {
        guard range.length > 0 else { return }
        let key = key(for: inline)
        if isOn(inline, in: storage, range: range) {
            storage.removeAttribute(key, range: range)
        } else {
            storage.addAttribute(key, value: value(for: inline), range: range)
        }
        normalise(storage, range: range, typography: typography, palette: palette)
    }

    /// A link on the range, or none when `url` is nil or empty.
    public static func setLink(_ url: String?, in storage: NSMutableAttributedString, range: NSRange) {
        guard range.length > 0 else { return }
        let trimmed = url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            storage.removeAttribute(.link, range: range)
        } else {
            storage.addAttribute(.link, value: URL(string: trimmed) ?? trimmed, range: range)
        }
    }

    public static func key(for inline: Inline) -> NSAttributedString.Key {
        switch inline {
        case .bold: boldKey
        case .italic: italicKey
        case .underline: .underlineStyle
        case .strikethrough: .strikethroughStyle
        }
    }

    public static func value(for inline: Inline) -> Any {
        switch inline {
        case .bold, .italic: true
        case .underline, .strikethrough: NSUnderlineStyle.single.rawValue
        }
    }
}
