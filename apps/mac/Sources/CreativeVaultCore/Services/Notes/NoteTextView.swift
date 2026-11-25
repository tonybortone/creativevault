import AppKit

/// What the format bar and the Format menu ask of the editor.
public enum NoteCommand: Hashable, Sendable {
    case style(NoteBlock.Style)
    case inline(NoteText.Inline)
    case list(NoteBlock.List)
    case indent(Int)
    case toggleChecked
    case link
}

/// What is on at the caret, for the format bar.
public struct NoteFormatState: Equatable, Sendable {
    public var style: NoteBlock.Style = .body
    public var list: NoteBlock.List?
    public var bold = false
    public var italic = false
    public var underline = false
    public var strikethrough = false

    public init(style: NoteBlock.Style = .body, list: NoteBlock.List? = nil) {
        self.style = style
        self.list = list
    }

    public func isOn(_ inline: NoteText.Inline) -> Bool {
        switch inline {
        case .bold: bold
        case .italic: italic
        case .underline: underline
        case .strikethrough: strikethrough
        }
    }
}

// MARK: The text view

/// An NSTextView for notes, on TextKit 1 so list marks and checkboxes can be drawn in the
/// margin. The words are the only characters: marks are never part of the text.
open class NoteTextView: NSTextView {
    public var typography = NoteText.Typography.standard
    public var palette = NoteText.Palette.standard
    /// What is on at the caret changed: the format bar follows.
    public var onFormatChange: ((NoteFormatState) -> Void)?
    /// A format change that touched no character (the empty last line): save anyway.
    public var onEdit: (() -> Void)?

    /// The format of the empty line after the last line break, which has no character to
    /// carry it. AppKit would take the line above's; this keeps the one the person chose.
    public var trailingFormat: (style: NoteBlock.Style, list: NoteBlock.List?, indent: Int) = (.body, nil, 0)

    /// The colours of marks, checkboxes and links, set by the coordinator.
    public var markColour = NSColor.secondaryLabelColor
    public var boxColour = NSColor.tertiaryLabelColor
    public var doneColour = NSColor.systemYellow

    /// The longest Markdown the note may hold, in UTF 8 bytes (1 MB for a note): an edit that
    /// would go past it is refused, with `onRefuse`. Nil: no limit.
    public var textLimit: Int?
    public var onRefuse: (() -> Void)?

    /// Take the keyboard as soon as the view is in a window, so the first keys typed (and ⌘V)
    /// go into the note.
    public var focusWhenShown = false

    /// Keeps every paragraph whole as text is typed, pasted or undone.
    private let normaliser = NoteStorageNormaliser()

    /// The note's own undo, apart from the window's: typing in one note is never undone from
    /// the library or from another note, and Move to Trash is never stuck behind it.
    private let ownUndo = UndoManager()
    private var rotorSearch: [NoteRotorSearch] = []

    /// What a note copies and drags inside CreativeVault: its Markdown, so every style comes
    /// along. Other apps get the rich and plain text AppKit writes.
    public static let pasteboardType = NSPasteboard.PasteboardType("com.creativevault.note-markdown")

    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        normaliser.view = self
        textStorage?.delegate = normaliser
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        normaliser.view = self
        textStorage?.delegate = normaliser
    }

    /// A note's Markdown in the editor, with nothing to undo yet. An empty note starts with
    /// its title, as in Notes.
    public func load(markdown: String) {
        let document = NoteMarkdown.parse(markdown)
        let text = NoteText.attributed(document, typography: typography, palette: palette)
        textStorage?.setAttributedString(text)
        ownUndo.removeAllActions()
        if document.blocks.isEmpty {
            setSelectedRange(NSRange(location: 0, length: 0))
            setTrailing((.title, nil, 0))
        } else {
            trailingFormat = (.body, nil, 0)
            setSelectedRange(NSRange(location: 0, length: 0))
            refreshTypingAttributes()
        }
        reportFormat()
        needsDisplay = true
    }

    /// The note as it stands, with the empty last line while the caret is on it.
    public var document: NoteDocument {
        guard let textStorage else { return NoteDocument() }
        let trailing = isTrailingCaret(selectedRange()) ? typingAttributes : nil
        return NoteText.document(from: textStorage, trailing: trailing)
    }

    /// What `note.md` holds for the note as it stands.
    public var markdown: String { NoteMarkdown.render(document) }

    open override var undoManager: UndoManager? { ownUndo }

    open override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard focusWhenShown, let window else { return }
        focusWhenShown = false
        window.makeFirstResponder(self)
    }

    /// The typing attributes follow the line the caret moves to.
    open override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        guard !stillSelecting else { return }
        refreshTypingAttributes()
        reportFormat()
        needsDisplay = true
    }

    // MARK: Commands

    public func perform(_ command: NoteCommand) {
        let range = selectedRange()
        switch command {
        case .style(let style):
            editParagraphs(range) { NoteText.setStyle(style, in: $0, range: range, typography: typography, palette: palette) } typing: { format in
                (style, style == .body ? format.list : nil, style == .body ? format.indent : 0)
            }
        case .list(let list):
            let current = caretFormat()
            let off = list.isSameKind(as: current.list) && isTrailingCaret(range)
            editParagraphs(range) { NoteText.setList(list, in: $0, range: range, typography: typography, palette: palette) } typing: { format in
                (.body, off || list.isSameKind(as: format.list) ? nil : list, 0)
            }
        case .indent(let delta):
            editParagraphs(range) { NoteText.setIndent(by: delta, in: $0, range: range, typography: typography, palette: palette) } typing: { format in
                (format.style, format.list, format.list == nil ? 0 : min(max(format.indent + delta, 0), NoteDocument.maxIndent))
            }
        case .toggleChecked:
            toggleCheckbox(at: range.location)
        case .inline(let inline):
            if range.length == 0 {
                var attributes = typingAttributes
                let key = NoteText.key(for: inline)
                if attributes[key] != nil, isTyped(inline, in: attributes) { attributes[key] = nil } else { attributes[key] = NoteText.value(for: inline) }
                let format = NoteText.blockFormat(attributes)
                typingAttributes = NoteText.typingAttributes(style: format.style, list: format.list, indent: format.indent, inline: attributes, typography: typography, palette: palette)
            } else {
                editAttributes(range) { NoteText.toggle(inline, in: $0, range: range, typography: typography, palette: palette) }
            }
        case .link:
            askForLink(range)
        }
        reportFormat()
    }

    private func isTyped(_ inline: NoteText.Inline, in attributes: [NSAttributedString.Key: Any]) -> Bool {
        switch inline {
        case .bold, .italic: attributes[NoteText.key(for: inline)] as? Bool == true
        case .underline, .strikethrough: (attributes[NoteText.key(for: inline)] as? Int ?? 0) != 0
        }
    }

    /// An attribute change the text view can undo.
    public func editAttributes(_ range: NSRange, _ change: (NSMutableAttributedString) -> Void) {
        guard let storage = textStorage, storage.length > 0 else { return }
        let ns = string as NSString
        let start = min(range.location, ns.length - 1)
        let end = min(range.location + range.length, ns.length)
        let whole = ns.paragraphRange(for: NSRange(location: start, length: max(0, end - start)))
        guard shouldChangeText(in: whole, replacementString: nil) else { return }
        storage.beginEditing()
        change(storage)
        storage.endEditing()
        didChangeText()
    }

    /// A paragraph command: on the paragraphs of the selection, and on what the caret types
    /// next when it sits on the empty line after the last line break.
    private func editParagraphs(_ range: NSRange, _ change: (NSMutableAttributedString) -> Void, typing: ((style: NoteBlock.Style, list: NoteBlock.List?, indent: Int)) -> (NoteBlock.Style, NoteBlock.List?, Int)) {
        if isTrailingCaret(range) {
            let next = typing(trailingFormat)
            setTrailing((next.0, next.1, next.2))
            needsDisplay = true
            onEdit?()
            return
        }
        editAttributes(range, change)
        refreshTypingAttributes()
    }

    /// The empty last line's format, and the typing attributes that go with it.
    public func setTrailing(_ format: (style: NoteBlock.Style, list: NoteBlock.List?, indent: Int), inline: [NSAttributedString.Key: Any] = [:]) {
        trailingFormat = format
        typingAttributes = NoteText.typingAttributes(style: format.style, list: format.list, indent: format.indent, inline: inline, typography: typography, palette: palette)
        needsDisplay = true
    }

    /// The caret on the empty line after the last line break, or in an empty note: no
    /// character there carries the paragraph's format, the typing attributes do.
    public func isTrailingCaret(_ range: NSRange) -> Bool {
        let ns = string as NSString
        return range.length == 0 && range.location >= ns.length && (ns.length == 0 || ns.hasSuffix("\n"))
    }

    /// The format of the paragraph at the caret.
    public func caretFormat() -> (style: NoteBlock.Style, list: NoteBlock.List?, indent: Int) {
        let range = selectedRange()
        guard !isTrailingCaret(range), let storage = textStorage, storage.length > 0 else { return trailingFormat }
        let paragraph = (string as NSString).paragraphRange(for: NSRange(location: min(range.location, storage.length - 1), length: 0))
        return NoteText.blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil))
    }

    /// The typing attributes follow the paragraph the caret is in, so text typed at the
    /// start of a line takes that line's style, never the one above.
    public func refreshTypingAttributes() {
        guard let storage = textStorage else { return }
        let range = selectedRange()
        guard !isTrailingCaret(range), storage.length > 0 else {
            let inline = typingAttributes
            return setTrailing(trailingFormat, inline: inline)
        }
        let ns = string as NSString
        let location = min(range.location, storage.length - 1)
        let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
        let format = NoteText.blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil))
        // Inline styles come from the text before the caret on this line, else its first character.
        let source = range.location > paragraph.location ? range.location - 1 : paragraph.location
        var inline: [NSAttributedString.Key: Any] = [:]
        if source < storage.length, ns.character(at: source) != 0x0A {
            inline = storage.attributes(at: source, effectiveRange: nil)
        }
        typingAttributes = NoteText.typingAttributes(style: format.style, list: format.list, indent: format.indent, inline: inline, typography: typography, palette: palette)
    }

    public func reportFormat() {
        let format = caretFormat()
        let range = selectedRange()
        var state = NoteFormatState(style: format.style, list: format.list)
        if range.length > 0, let storage = textStorage {
            state.bold = NoteText.isOn(.bold, in: storage, range: range)
            state.italic = NoteText.isOn(.italic, in: storage, range: range)
            state.underline = NoteText.isOn(.underline, in: storage, range: range)
            state.strikethrough = NoteText.isOn(.strikethrough, in: storage, range: range)
        } else {
            state.bold = isTyped(.bold, in: typingAttributes)
            state.italic = isTyped(.italic, in: typingAttributes)
            state.underline = isTyped(.underline, in: typingAttributes)
            state.strikethrough = isTyped(.strikethrough, in: typingAttributes)
        }
        onFormatChange?(state)
    }

    // MARK: Links

    private func askForLink(_ range: NSRange) {
        guard let storage = textStorage else { return }
        var target = range
        if target.length == 0, target.location < storage.length {
            // The caret in a link edits that link.
            var effective = NSRange()
            if storage.attribute(.link, at: target.location, effectiveRange: &effective) != nil { target = effective }
        }
        guard target.length > 0 else {
            NSSound.beep()
            return
        }
        let existing = storage.attribute(.link, at: target.location, effectiveRange: nil)
        let alert = NSAlert()
        alert.messageText = existing == nil ? "Add a link" : "Edit the link"
        alert.informativeText = "The web address the selected words open."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "https://"
        if let existing {
            field.stringValue = (existing as? URL)?.absoluteString ?? (existing as? String) ?? ""
        } else if let copied = NSPasteboard.general.string(forType: .string), copied.hasPrefix("http") {
            field.stringValue = copied.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        alert.accessoryView = field
        alert.addButton(withTitle: existing == nil ? "Add Link" : "Save Link")
        alert.addButton(withTitle: "Cancel")
        if existing != nil { alert.addButton(withTitle: "Remove Link") }
        alert.window.initialFirstResponder = field
        let answer = alert.runModal()
        switch answer {
        case .alertFirstButtonReturn:
            var url = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !url.isEmpty, !url.contains(":") { url = "https://" + url }
            editAttributes(target) { NoteText.setLink(url, in: $0, range: target) }
        case .alertThirdButtonReturn:
            editAttributes(target) { NoteText.setLink(nil, in: $0, range: target) }
        default:
            break
        }
        window?.makeFirstResponder(self)
    }

    // MARK: Typing

    open override func insertNewline(_ sender: Any?) {
        let range = selectedRange()
        let format = caretFormat()
        let ns = string as NSString
        let trailing = isTrailingCaret(range)
        let paragraph = trailing || ns.length == 0 ? NSRange(location: ns.length, length: 0) : ns.paragraphRange(for: NSRange(location: min(range.location, ns.length - 1), length: 0))
        let words = trailing ? "" : ns.substring(with: paragraph).trimmingCharacters(in: .newlines)
        // Return on an empty list item ends the list, as in Notes.
        if let list = format.list, words.isEmpty, range.length == 0 {
            perform(.list(list))
            return
        }
        let lineEnd = paragraph.location + paragraph.length - (ns.substring(with: paragraph).hasSuffix("\n") ? 1 : 0)
        let atEnd = range.location + range.length >= lineEnd
        super.insertNewline(sender)
        var next = format
        if format.style != .body, format.style != .monospaced, atEnd { next = (.body, nil, 0) }
        if case .checklist? = next.list { next.list = .checklist(checked: false) }
        // The new line's own characters, when it has any, take that format.
        let caret = selectedRange().location
        if let storage = textStorage, caret < storage.length {
            let newParagraph = (string as NSString).paragraphRange(for: NSRange(location: caret, length: 0))
            storage.beginEditing()
            for key in [NoteText.styleKey, NoteText.listKey, NoteText.checkedKey, NoteText.indentKey] { storage.removeAttribute(key, range: newParagraph) }
            storage.addAttributes(NoteText.blockAttributes(next.style, list: next.list, indent: next.indent), range: newParagraph)
            NoteText.normalise(storage, range: newParagraph, typography: typography, palette: palette)
            storage.endEditing()
        }
        let inline = next.style == format.style ? typingAttributes : [:]
        if isTrailingCaret(selectedRange()) {
            setTrailing(next, inline: inline)
        } else {
            typingAttributes = NoteText.typingAttributes(style: next.style, list: next.list, indent: next.indent, inline: inline, typography: typography, palette: palette)
        }
        reportFormat()
    }

    open override func deleteBackward(_ sender: Any?) {
        let range = selectedRange()
        let format = caretFormat()
        if range.length == 0, let list = format.list, atParagraphStart(range.location) {
            // Backspace at the start of a list item takes the mark away, or moves it out first.
            if format.indent > 0 { perform(.indent(-1)) } else { perform(.list(list)) }
            return
        }
        super.deleteBackward(sender)
    }

    open override func insertTab(_ sender: Any?) {
        if caretFormat().list != nil { return perform(.indent(1)) }
        super.insertTab(sender)
    }

    open override func insertBacktab(_ sender: Any?) {
        if caretFormat().list != nil { return perform(.indent(-1)) }
        super.insertBacktab(sender)
    }

    /// `- `, `* `, `1. ` and `[] ` at the start of a line turn it into a list, as in Notes.
    open override func insertText(_ string: Any, replacementRange: NSRange) {
        let range = selectedRange()
        if let typed = string as? String, typed == " ", range.length == 0, caretFormat().list == nil, caretFormat().style == .body,
           let start = lineStart(range.location) {
            let prefix = (self.string as NSString).substring(with: NSRange(location: start, length: range.location - start))
            let list: NoteBlock.List? = switch prefix {
            case "-": .dashed
            case "*", "•": .bulleted
            case "1.": .numbered
            case "[]", "[ ]": .checklist(checked: false)
            default: nil
            }
            if let list {
                let marker = NSRange(location: start, length: range.location - start)
                if shouldChangeText(in: marker, replacementString: "") {
                    replaceCharacters(in: marker, with: "")
                    didChangeText()
                }
                perform(.list(list))
                return
            }
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    private func atParagraphStart(_ location: Int) -> Bool {
        let ns = string as NSString
        if location >= ns.length { return ns.length == 0 || ns.hasSuffix("\n") }
        return ns.paragraphRange(for: NSRange(location: location, length: 0)).location == location
    }

    private func lineStart(_ location: Int) -> Int? {
        let ns = string as NSString
        guard ns.length > 0, location > 0 else { return nil }
        return ns.paragraphRange(for: NSRange(location: location - 1, length: 0)).location
    }

    // MARK: Copy, paste and drag

    open override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
        if let replacement = replacementString, exceedsLimit(replacing: range, with: replacement) {
            NSSound.beep()
            onRefuse?()
            return false
        }
        return super.shouldChangeText(in: range, replacementString: replacementString)
    }

    /// Whether replacing `range` with `replacement` would take the note's Markdown past
    /// `textLimit`. A change that makes the text shorter is always allowed.
    public func exceedsLimit(replacing range: NSRange, with replacement: String) -> Bool {
        guard let limit = textLimit else { return false }
        let ns = string as NSString
        let removed = ns.substring(with: NSIntersectionRange(range, NSRange(location: 0, length: ns.length))).utf8.count
        let added = replacement.utf8.count
        guard added > removed else { return false }
        let words = string.utf8.count - removed + added
        if words > limit { return true }
        // Marks and escapes make the Markdown longer than the words: measured once the words
        // come near the limit, with room for every new character to need an escape.
        guard words * 4 >= limit else { return false }
        return markdown.utf8.count - removed + added * 2 > limit
    }

    /// Paste reads the note's own Markdown first, then plain text: never rich text from
    /// another app, whose looks a note cannot keep.
    open override func paste(_ sender: Any?) {
        _ = readSelection(from: .general)
    }

    open override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [Self.pasteboardType, .string]
    }

    open override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        [Self.pasteboardType, .string]
    }

    open override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [Self.pasteboardType] + super.writablePasteboardTypes.filter { $0 != Self.pasteboardType }
    }

    open override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == Self.pasteboardType else { return super.writeSelection(to: pboard, type: type) }
        let range = selectedRange()
        guard let storage = textStorage, range.length > 0, NSMaxRange(range) <= storage.length else { return false }
        let part = storage.attributedSubstring(from: range)
        let copied: [String: Any] = [
            "markdown": NoteMarkdown.render(NoteText.document(from: part)),
            "wholeFirstLine": atParagraphStart(range.location),
        ]
        return pboard.setPropertyList(copied, forType: type)
    }

    open override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if type == Self.pasteboardType,
           let copied = pboard.propertyList(forType: type) as? [String: Any],
           let markdown = copied["markdown"] as? String {
            let text = NoteText.attributed(NoteMarkdown.parse(markdown), typography: typography, palette: palette)
            return insertPasted(text, keepFirstLine: copied["wholeFirstLine"] as? Bool ?? true)
        }
        if type == .string, let plain = pboard.string(forType: .string) {
            return insertPlain(TextFiles.normaliseLineEnds(plain))
        }
        return false
    }

    /// Lines from a note, with their styles. A first line copied in part takes the style of
    /// the line it lands on; whole lines keep their own.
    private func insertPasted(_ text: NSAttributedString, keepFirstLine: Bool) -> Bool {
        let pasted = NSMutableAttributedString(attributedString: text)
        guard pasted.length > 0 else { return false }
        if !(keepFirstLine && pasted.string.contains("\n")) {
            let target = formatAt(rangeForUserTextChange.location)
            let first = (pasted.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
            for key in [NoteText.styleKey, NoteText.listKey, NoteText.checkedKey, NoteText.indentKey] { pasted.removeAttribute(key, range: first) }
            pasted.addAttributes(NoteText.blockAttributes(target.style, list: target.list, indent: target.indent), range: first)
            NoteText.normalise(pasted, range: first, typography: typography, palette: palette)
        }
        return insertWhole(pasted)
    }

    /// Plain text in the style of the line it lands on. After a title or a heading the lines
    /// that follow are body text, as Return makes them.
    private func insertPlain(_ plain: String) -> Bool {
        guard !plain.isEmpty else { return false }
        let target = formatAt(rangeForUserTextChange.location)
        let text = NSMutableAttributedString(string: plain, attributes: NoteText.typingAttributes(style: target.style, list: target.list, indent: target.indent, inline: typingAttributes, typography: typography, palette: palette))
        if target.style != .body, target.style != .monospaced {
            let ns = plain as NSString
            let firstEnd = ns.range(of: "\n").location
            if firstEnd != NSNotFound, firstEnd + 1 < ns.length {
                let rest = NSRange(location: firstEnd + 1, length: ns.length - firstEnd - 1)
                text.setAttributes(NoteText.typingAttributes(style: .body, list: nil, indent: 0, typography: typography, palette: palette), range: rest)
            }
        }
        return insertWhole(text)
    }

    /// Replaces the selection (or the drop point) with `text`, as one change Undo takes back.
    private func insertWhole(_ text: NSAttributedString) -> Bool {
        let range = rangeForUserTextChange
        guard range.location != NSNotFound, let storage = textStorage else { return false }
        let lastLine = lastLineFormat(of: text)
        guard shouldChangeText(in: range, replacementString: text.string) else { return false }
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: text)
        storage.endEditing()
        didChangeText()
        setSelectedRange(NSRange(location: range.location + text.length, length: 0))
        if text.string.hasSuffix("\n"), isTrailingCaret(selectedRange()), var next = lastLine {
            // The empty line after the paste goes on as Return would make it.
            if next.style != .body, next.style != .monospaced { next = (.body, nil, 0) }
            if case .checklist? = next.list { next.list = .checklist(checked: false) }
            setTrailing(next)
        }
        reportFormat()
        return true
    }

    private func lastLineFormat(of text: NSAttributedString) -> (style: NoteBlock.Style, list: NoteBlock.List?, indent: Int)? {
        let ns = text.string as NSString
        guard ns.length > 0 else { return nil }
        let end = ns.hasSuffix("\n") ? ns.length - 1 : ns.length
        guard end > 0 else { return nil }
        let paragraph = ns.paragraphRange(for: NSRange(location: end - 1, length: 0))
        return NoteText.blockFormat(text.attributes(at: paragraph.location, effectiveRange: nil))
    }

    /// The format of the paragraph at a location, or of the empty last line.
    private func formatAt(_ location: Int) -> (style: NoteBlock.Style, list: NoteBlock.List?, indent: Int) {
        guard let storage = textStorage, !isTrailingCaret(NSRange(location: location, length: 0)), storage.length > 0 else { return trailingFormat }
        let paragraph = (string as NSString).paragraphRange(for: NSRange(location: min(location, storage.length - 1), length: 0))
        return NoteText.blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil))
    }

    // MARK: VoiceOver

    /// The headings, and the checklist items with whether each is ticked, in order: what the
    /// VoiceOver rotors list, since the marks are drawn and are not characters.
    public func accessibilityEntries(_ rotor: NoteRotor) -> [(range: NSRange, label: String)] {
        guard let storage = textStorage else { return [] }
        let ns = storage.string as NSString
        var entries: [(range: NSRange, label: String)] = []
        for paragraph in NoteText.paragraphRanges(in: ns, covering: NSRange(location: 0, length: ns.length)) {
            let format = NoteText.blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil))
            let words = ns.substring(with: paragraph).trimmingCharacters(in: .newlines)
            let range = NSRange(location: paragraph.location, length: (words as NSString).length)
            switch rotor {
            case .headings:
                if [.title, .heading, .subheading].contains(format.style) { entries.append((range, "\(format.style.name), \(words)")) }
            case .checklist:
                if case .checklist(let checked)? = format.list { entries.append((range, "\(checked ? "Ticked" : "Not ticked"), \(words)")) }
            }
        }
        return entries
    }

    open override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
        if rotorSearch.isEmpty { rotorSearch = [NoteRotorSearch(view: self, rotor: .headings), NoteRotorSearch(view: self, rotor: .checklist)] }
        return [
            NSAccessibilityCustomRotor(label: "Headings", itemSearchDelegate: rotorSearch[0]),
            NSAccessibilityCustomRotor(label: "Checklist", itemSearchDelegate: rotorSearch[1]),
        ]
    }

    // MARK: Marks in the margin

    /// Where a paragraph's mark is drawn, in view coordinates, and the font of its line.
    public func markRect(forParagraphAt location: Int) -> (rect: NSRect, font: NSFont, baseline: CGFloat)? {
        guard let layoutManager, let textContainer, let storage = textStorage, location < storage.length else { return nil }
        let format = NoteText.blockFormat(storage.attributes(at: location, effectiveRange: nil))
        guard format.list != nil else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: location)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let font = storage.attribute(.font, at: location, effectiveRange: nil) as? NSFont ?? NoteText.font(.body, bold: false, italic: false, typography: typography)
        let baseline = line.minY + layoutManager.location(forGlyphAt: glyph).y
        return markRect(line: line.union(used), baseline: baseline, font: font, indent: format.indent, origin: textContainerOrigin, padding: textContainer.lineFragmentPadding)
    }

    private func markRect(line: NSRect, baseline: CGFloat, font: NSFont, indent: Int, origin: NSPoint, padding: CGFloat) -> (rect: NSRect, font: NSFont, baseline: CGFloat) {
        let x = origin.x + padding + CGFloat(indent) * typography.indentStep
        let rect = NSRect(x: x, y: origin.y + line.minY, width: typography.listIndent - 6, height: line.height)
        return (rect, font, origin.y + baseline)
    }

    open override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let layoutManager, let textContainer, let storage = textStorage else { return }
        let ns = storage.string as NSString
        let visible = NSRect(x: dirtyRect.minX - textContainerOrigin.x, y: dirtyRect.minY - textContainerOrigin.y, width: dirtyRect.width, height: dirtyRect.height)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let paragraphs = NoteText.paragraphRanges(in: ns, covering: NSRange(location: 0, length: ns.length))
        let formats = paragraphs.map { NoteText.blockFormat(storage.attributes(at: $0.location, effectiveRange: nil)) }
        var items = formats.map { (list: $0.list, indent: $0.indent) }
        let hasTrailing = (ns.length == 0 || ns.hasSuffix("\n")) && trailingFormat.list != nil && isTrailingCaret(selectedRange())
        if hasTrailing { items.append((trailingFormat.list, trailingFormat.indent)) }
        let numbers = NoteDocument.numbers(items)
        for (index, paragraph) in paragraphs.enumerated() {
            guard let list = formats[index].list, NSIntersectionRange(paragraph, characters).length > 0 || paragraph.location == characters.location,
                  let mark = markRect(forParagraphAt: paragraph.location) else { continue }
            drawMark(list, number: numbers[index], in: mark.rect, font: mark.font, baseline: mark.baseline)
        }
        // The empty last line, while it is a list item still to be typed.
        if hasTrailing, let list = trailingFormat.list {
            let extra = layoutManager.extraLineFragmentRect
            if extra.height > 0 {
                let font = typingAttributes[.font] as? NSFont ?? NoteText.font(.body, bold: false, italic: false, typography: typography)
                let baseline = extra.minY + (extra.height + font.ascender + font.descender) / 2
                let mark = markRect(line: extra, baseline: baseline, font: font, indent: trailingFormat.indent, origin: textContainerOrigin, padding: textContainer.lineFragmentPadding)
                drawMark(list, number: numbers.last ?? nil, in: mark.rect, font: font, baseline: mark.baseline)
            }
        }
    }

    private func drawMark(_ list: NoteBlock.List, number: Int?, in rect: NSRect, font: NSFont, baseline: CGFloat) {
        let middle = baseline - font.xHeight / 2
        switch list {
        case .bulleted:
            let size = max(5, font.pointSize * 0.34)
            markColour.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.maxX - size - 6, y: middle - size / 2, width: size, height: size)).fill()
        case .dashed:
            let width = font.pointSize * 0.6
            markColour.setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.maxX - width - 4, y: middle - 0.75, width: width, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()
        case .numbered:
            let text = NSAttributedString(string: "\(number ?? 1).", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular),
                .foregroundColor: markColour,
            ])
            let size = text.size()
            text.draw(at: NSPoint(x: rect.maxX - size.width - 2, y: baseline - font.ascender))
        case .checklist(let checked):
            let side = max(14, font.pointSize * 1.15)
            let box = NSRect(x: rect.maxX - side - 2, y: middle - side / 2, width: side, height: side)
            drawIcon(checked ? .checkCircleFill : .circle, in: box, colour: checked ? doneColour : boxColour)
        }
    }

    /// A Phosphor icon from the app's set, drawn in the margin. The text view is flipped, as
    /// the icons' grid is.
    private func drawIcon(_ icon: AppIcon, in rect: NSRect, colour: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = rect.width / AppIcon.gridSize
        var transform = CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale)
        guard let path = icon.cgPath.copy(using: &transform) else { return }
        context.saveGState()
        context.addPath(path)
        context.setFillColor(colour.cgColor)
        context.fillPath()
        context.restoreGState()
    }

    // MARK: Checkboxes

    open override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let location = checkboxParagraph(at: point) {
            toggleCheckbox(at: location)
            return
        }
        super.mouseDown(with: event)
    }

    /// The paragraph whose checkbox is under the pointer.
    private func checkboxParagraph(at point: NSPoint) -> Int? {
        guard let layoutManager, let textContainer, let storage = textStorage, storage.length > 0 else { return nil }
        let inContainer = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: inContainer, in: textContainer)
        let character = min(layoutManager.characterIndexForGlyph(at: glyph), storage.length - 1)
        let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: character, length: 0))
        guard case .checklist? = NoteText.blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil)).list,
              let mark = markRect(forParagraphAt: paragraph.location) else { return nil }
        let first = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: paragraph.location), effectiveRange: nil)
        let hit = NSRect(x: mark.rect.minX, y: textContainerOrigin.y + first.minY, width: mark.rect.width + 4, height: first.height)
        return hit.contains(point) ? paragraph.location : nil
    }

    public func toggleCheckbox(at location: Int) {
        guard let storage = textStorage, !isTrailingCaret(NSRange(location: location, length: 0)), storage.length > 0 else {
            // The empty last line: what it types next is ticked or not.
            if case .checklist(let checked)? = trailingFormat.list {
                setTrailing((.body, .checklist(checked: !checked), trailingFormat.indent), inline: typingAttributes)
            }
            return
        }
        let index = min(location, storage.length - 1)
        editAttributes(NSRange(location: index, length: 0)) { _ = NoteText.toggleChecked(in: $0, at: index, typography: typography, palette: palette) }
        reportFormat()
    }

    open override func resetCursorRects() {
        super.resetCursorRects()
        guard let storage = textStorage else { return }
        for paragraph in NoteText.paragraphRanges(in: storage.string as NSString, covering: NSRange(location: 0, length: storage.length)) {
            guard case .checklist? = NoteText.blockFormat(storage.attributes(at: paragraph.location, effectiveRange: nil)).list,
                  let mark = markRect(forParagraphAt: paragraph.location) else { continue }
            addCursorRect(mark.rect.intersection(visibleRect), cursor: .pointingHand)
        }
    }
}


/// The rotors VoiceOver offers in a note.
public enum NoteRotor: Sendable {
    case headings, checklist
}

/// Steps a VoiceOver rotor through a note's headings or checklist items.
final class NoteRotorSearch: NSObject, NSAccessibilityCustomRotorItemSearchDelegate {
    weak var view: NoteTextView?
    let rotor: NoteRotor

    init(view: NoteTextView, rotor: NoteRotor) {
        self.view = view
        self.rotor = rotor
    }

    func rotor(_ rotor: NSAccessibilityCustomRotor, resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters) -> NSAccessibilityCustomRotor.ItemResult? {
        guard let view else { return nil }
        let filter = searchParameters.filterString
        let current = searchParameters.currentItem?.targetRange.location
        let backwards = searchParameters.searchDirection == .previous
        let kind = self.rotor
        // VoiceOver asks on the main thread.
        let found: (range: NSRange, label: String)? = MainActor.assumeIsolated {
            var entries = view.accessibilityEntries(kind)
            if !filter.isEmpty { entries = entries.filter { $0.label.localizedCaseInsensitiveContains(filter) } }
            guard let current else { return backwards ? entries.last : entries.first }
            return backwards ? entries.last { $0.range.location < current } : entries.first { $0.range.location > current }
        }
        guard let found else { return nil }
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: view)
        result.targetRange = found.range
        result.customLabel = found.label
        return result
    }
}

/// Makes each paragraph whole again after its characters change.
final class NoteStorageNormaliser: NSObject, NSTextStorageDelegate {
    weak var view: NoteTextView?

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        let typography = MainActor.assumeIsolated { view?.typography } ?? .standard
        let palette = MainActor.assumeIsolated { view?.palette } ?? .standard
        NoteText.normalise(textStorage, range: editedRange, typography: typography, palette: palette)
    }
}
