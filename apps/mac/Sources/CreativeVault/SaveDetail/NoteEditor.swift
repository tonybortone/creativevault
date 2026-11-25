import AppKit
import CreativeVaultCore
import SwiftUI

/// Between the SwiftUI format bar and the AppKit text view of the open note.
@MainActor @Observable
final class NoteEditorController {
    var state = NoteFormatState()
    @ObservationIgnored weak var textView: NoteTextView?
    @ObservationIgnored var save: () -> Void = {}

    func perform(_ command: NoteCommand) {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        textView.perform(command)
    }

    /// Writes any typing not saved yet, before something reads the file.
    func saveNow() { save() }
}

/// The looks of a note, from the tokens.
enum NoteLooks {
    static var typography: NoteText.Typography {
        NoteText.Typography(
            title: TextStyle.headline.size + 6,
            heading: TextStyle.headline.size,
            subheading: TextStyle.body.size,
            body: TextStyle.callout.size,
            monospaced: TextStyle.caption.size + 1
        )
    }

    static var palette: NoteText.Palette {
        NoteText.Palette(text: NSColor(Theme.textPrimary), done: NSColor(Theme.textSecondary))
    }

    /// The paper of a note, its card and its editor: the yellow tint of notes in light mode;
    /// in dark mode that tint laid over the card surface, a warm dark that stays calm next to
    /// the other cards. Both come from the tokens.
    static let paper = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        var paper = NSColor.clear
        appearance.performAsCurrentDrawingAppearance {
            let tint = NSColor(Theme.accentYellowTint).usingColorSpace(.sRGB) ?? .clear
            guard dark, let card = NSColor(Theme.surfaceCard).usingColorSpace(.sRGB) else {
                paper = tint
                return
            }
            paper = card.blended(withFraction: 0.45, of: tint) ?? tint
        }
        return paper
    })
}

// MARK: SwiftUI

/// The open note's text view, wrapped for SwiftUI (TextEditor gains rich text only in macOS 26).
/// It saves by itself: a moment after typing stops, when the note closes, when another opens
/// and when the app quits.
struct NoteEditorView: NSViewRepresentable {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let item: SavedItem
    let controller: NoteEditorController

    func makeCoordinator() -> NoteEditorCoordinator {
        NoteEditorCoordinator(model: model, item: item, controller: controller)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(containerSize: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        let textView = NoteTextView(frame: .zero, textContainer: container)
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isEditable = true
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticLinkDetectionEnabled = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 28, height: 24)
        textView.setAccessibilityLabel("Note")
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = textView
        context.coordinator.attach(textView)
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        context.coordinator.update(item: item, colorScheme: colorScheme)
    }

    static func dismantleNSView(_ view: NSScrollView, coordinator: NoteEditorCoordinator) {
        coordinator.close()
    }
}

/// Loads the note into the text view, keeps the format bar in step, and writes `note.md` a
/// moment after the typing stops.
@MainActor
final class NoteEditorCoordinator: NSObject, NSTextViewDelegate {
    private weak var model: AppModel?
    private(set) var item: SavedItem
    private let controller: NoteEditorController
    private weak var textView: NoteTextView?
    /// What `note.md` holds as far as this editor knows: the text and the date it last wrote or read.
    private var savedMarkdown: String?
    private var fileDate: Date?
    private var knownEdit: Date?
    private var pending = false
    private var saveTask: Task<Void, Never>?
    private var loading = false
    private var quitObserver: NSObjectProtocol?
    /// A note larger than a note holds: shown, never written.
    private var readOnly = false

    /// How long typing pauses before the note is written.
    static let pause: Duration = .milliseconds(700)

    init(model: AppModel, item: SavedItem, controller: NoteEditorController) {
        self.model = model
        self.item = item
        self.controller = controller
        super.init()
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
    }

    func attach(_ textView: NoteTextView) {
        self.textView = textView
        textView.delegate = self
        applyLooks(to: textView)
        textView.onFormatChange = { [weak self] state in self?.controller.state = state }
        textView.onEdit = { [weak self] in self?.edited() }
        textView.textLimit = TextFiles.limit(for: .note)
        textView.onRefuse = { [weak self] in self?.model?.noteIsFull() }
        controller.textView = textView
        controller.save = { [weak self] in self?.saveNow() }
        model?.noteEditor = controller
        load()
        // Every note opens ready to type, so the first keys and ⌘V go into it at once.
        if model?.focusNoteID == item.id { model?.focusNoteID = nil }
        textView.focusWhenShown = true
    }

    private func applyLooks(to textView: NoteTextView) {
        textView.typography = NoteLooks.typography
        textView.palette = NoteLooks.palette
        textView.markColour = NSColor(Theme.textTertiary)
        textView.boxColour = NSColor(Theme.textTertiary)
        textView.doneColour = NSColor(Theme.accentYellowText)
        textView.insertionPointColor = NSColor(Theme.textPrimary)
        textView.linkTextAttributes = [
            .foregroundColor: NSColor(Theme.accentBlueText),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
    }

    /// The text from `note.md`. A note still downloading is not shown here (`NoteDetail`
    /// waits for it), and one over the limit never opens for editing, so neither is written over.
    private func load() {
        guard let textView, let store = model?.store else { return }
        loading = true
        defer { loading = false }
        readOnly = store.noteIsTooLong(item)
        textView.isEditable = !readOnly
        let markdown = TextFiles.normaliseLineEnds(store.readSaveText(item) ?? "")
        textView.load(markdown: markdown)
        savedMarkdown = markdown
        fileDate = store.textModificationDate(item)
        knownEdit = item.save.editedAt
        pending = false
    }

    /// The note again from `note.md`, the caret kept where it was as far as the text allows.
    private func reload() {
        guard let textView else { return }
        let selection = textView.selectedRange()
        load()
        let length = (textView.string as NSString).length
        textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
    }

    private static func sameInstant(_ a: Date?, _ b: Date?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a.timeIntervalSince(b)) < 0.001
    }

    func update(item newItem: SavedItem, colorScheme: ColorScheme) {
        guard let textView else { return }
        if newItem.id != item.id {
            finish()
            item = newItem
            load()
            return
        }
        let changedElsewhere = !Self.sameInstant(newItem.save.editedAt, knownEdit)
        item = newItem
        // Written on another Mac or in another app while nothing waits to be saved here: show it.
        if changedElsewhere {
            knownEdit = newItem.save.editedAt
            if !pending, savedMarkdown != model?.store?.readSaveText(newItem).map(TextFiles.normaliseLineEnds) { reload() }
        }
        textView.needsDisplay = true
    }

    // MARK: Delegates

    func textDidChange(_ notification: Notification) {
        edited()
    }

    /// The first key after a save looks at `note.md` first: when another Mac or another app
    /// changed it since, that version shows before anything is typed over it, and this one
    /// key is not taken.
    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard !pending, !loading, let store = model?.store, store.noteChangedOnDisk(item, since: fileDate) else { return true }
        let disk = store.locate(item).flatMap { store.readSaveText($0) }.map(TextFiles.normaliseLineEnds)
        if disk == nil || disk == savedMarkdown {
            // Only its date moved: nothing to show.
            if let located = store.locate(item) { fileDate = store.textModificationDate(located) }
            return true
        }
        let title = item.title
        DispatchQueue.main.async { [weak self] in
            guard let self, let store = self.model?.store else { return }
            if let located = store.locate(self.item) { self.item = located }
            self.reload()
            self.model?.show(Toast(style: .info, message: "\u{201C}\(title)\u{201D} was changed on another Mac. This is that version; type again."))
        }
        return false
    }

    private func edited() {
        guard !loading else { return }
        pending = true
        if let textView {
            textView.needsDisplay = true
            textView.window?.invalidateCursorRects(for: textView)
        }
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Writes the note when it changed since it was last written.
    func saveNow() {
        saveTask?.cancel()
        guard pending, !readOnly, let textView, let model else { return }
        let markdown = TextFiles.normaliseLineEnds(textView.markdown)
        pending = false
        guard markdown != savedMarkdown else { return }
        guard let saved = model.saveNote(item, markdown: markdown, expected: fileDate) else {
            pending = true
            return
        }
        item = saved.item
        savedMarkdown = markdown
        fileDate = saved.fileDate
        knownEdit = saved.item.save.editedAt
    }

    /// The note being left: written, or kept in the Trash when it cannot be; then its folder
    /// takes its title.
    private func finish() {
        saveNow()
        if pending, let textView, let model {
            model.keepUnsavedNote(TextFiles.normaliseLineEnds(textView.markdown), title: item.title)
            pending = false
        }
        model?.settleNoteFolder(item)
    }

    func close() {
        finish()
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        if model?.noteEditor === controller { model?.noteEditor = nil }
    }
}
