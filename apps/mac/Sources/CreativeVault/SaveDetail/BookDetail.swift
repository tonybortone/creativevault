import AppKit
import CreativeVaultCore
import SwiftUI

/// A book open: the cover large, its title and author, where the reading is, the dates, then
/// its highlights. Every change is written as it is made, so closing the page never loses one.
///
/// Changes are made to the book as it is on disk now, never to a copy read earlier: a
/// highlight is changed by what it is, not by its place, and the details write only the fields
/// changed here, so what another Mac changed meanwhile stays. While `highlights.md` is still
/// downloading, or larger than a book holds, the highlights cannot be changed.
struct BookDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    @ViewState private var title = ""
    @ViewState private var authors = ""
    @ViewState private var info = Save.BookInfo()
    @ViewState private var byPercent = false
    @ViewState private var loaded = false
    /// The title and details as last read or written: a commit writes only what changed since.
    @ViewState private var baseline = BookFields(title: "", info: Save.BookInfo())
    @ViewState private var highlights: [Highlight] = []
    @ViewState private var availability: HighlightsAvailability = .ready
    /// The highlight being written, while `composing`: the one being edited, or nil for a new one.
    @ViewState private var composing = false
    @ViewState private var editing: Highlight?
    @ViewState private var draft = HighlightDraft()
    @FocusState private var focus: Field?

    enum Field: Hashable { case title, authors, page, pages, passage }

    private var tones: AccentTones { SaveKind.book.tones }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                header
                Rectangle().fill(Theme.lineHairline).frame(height: 1)
                highlightsSection
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 8)
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear(perform: load)
        .onDisappear(perform: commit)
        // ⌘Q with the page open: what was typed or slid is written before the app quits.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in commit() }
        .task(id: "\(item.id)#\(model.highlightsVersion)#\(item.save.editedAt?.timeIntervalSince1970 ?? 0)#\(CloudDownloads.shared.token(for: model.store?.highlightsURL(item)))") {
            let read = model.bookHighlights(of: item)
            highlights = read.highlights
            availability = read.availability
            if read.availability == .notOnThisMac, let url = model.store?.highlightsURL(item) { CloudDownloads.shared.request(url) }
            if read.availability != .ready, composing { closeComposer() }
        }
        // Another Mac changed the details: the fields not being changed here follow.
        .onChange(of: BookFields(item)) { _, fresh in refresh(fresh) }
        // The percent slider and its arrow keys are written a moment after they stop.
        .task(id: info.percent) {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            commit()
        }
        // Esc in a highlight being written cancels it (`DetailKeys`), and only then closes.
        .onChange(of: model.editingPromptID) { _, id in
            if id != item.id, composing { withCVAnimation { closeComposer() } }
        }
        .onChange(of: focus) { old, _ in
            if old == .title || old == .authors || old == .page || old == .pages { commit() }
        }
    }

    // MARK: Details

    private var header: some View {
        HStack(alignment: .top, spacing: 36) {
            VStack(spacing: 12) {
                BookCoverView(item: item)
                    .frame(width: 220, height: 330)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Theme.lineHairline))
                    .floatShadow()
                    .heroGeometry(model.heroID == item.id ? item.id : "detail-\(item.id)")
                    .accessibilityLabel("Cover of \(item.title)")
                Button { model.chooseBookCover(item) } label: { AppLabel(item.previewURL == nil ? "Add a cover" : "Change cover", icon: .image) }
                    .buttonStyle(PillButtonStyle(kind: .quiet, size: .small))
            }
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Title", text: $title, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(TextStyle.title.font)
                        .tracking(TextStyle.title.tracking)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1...3)
                        .focused($focus, equals: .title)
                        .onSubmit(commit)
                        .accessibilityLabel("Title")
                    TextField("Author", text: $authors)
                        .textFieldStyle(.plain)
                        .font(TextStyle.body.font)
                        .foregroundStyle(Theme.textSecondary)
                        .focused($focus, equals: .authors)
                        .onSubmit(commit)
                        .help("Separate several authors with commas")
                        .accessibilityLabel("Author")
                    if let facts {
                        HStack(spacing: 10) {
                            Text(facts).textStyle(.caption).foregroundStyle(Theme.textTertiary)
                            if let url = info.openLibraryURL {
                                Link(destination: url) { AppLabel("Open Library", icon: .arrowUpRight, iconSize: 12) }
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Theme.accentBlueText)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                PillPicker(options: BookStatus.allCases.map { ($0, $0.title) }, selection: statusBinding, label: "Status")
                progress
                dates
                HStack(spacing: 12) {
                    Button { commit(); model.copyForAI(item) } label: {
                        CopyForAILabel(copied: model.copiedID == item.id)
                    }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .help("The title, the author and every highlight, as Markdown")
                    Text(Formatting.plural(highlights.count, "highlight"))
                        .textStyle(.caption).foregroundStyle(Theme.textTertiary)
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "320 pages · 2018 · ISBN 9780735211292".
    private var facts: String? {
        var parts: [String] = []
        if let pages = info.pages { parts.append(Formatting.plural(pages, "page")) }
        if let year = info.year { parts.append(String(year)) }
        if let isbn = info.isbn { parts.append("ISBN \(isbn)") }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }

    private var statusBinding: Binding<BookStatus> {
        Binding(get: { info.readingStatus }, set: { status in
            info.readingStatus = status
            let today = HighlightsMarkdown.day(Date())
            switch status {
            case .reading:
                if info.startedOn == nil { info.startedOn = today }
            case .finished:
                if info.startedOn == nil { info.startedOn = today }
                if info.finishedOn == nil { info.finishedOn = today }
                if let pages = info.pages { info.currentPage = pages }
                if byPercent || info.pages == nil { info.percent = 100 }
            case .toRead:
                break
            }
            commit()
        })
    }

    @ViewBuilder
    private var progress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Progress").textStyle(.label).foregroundStyle(Theme.textSecondary)
                PillPicker(options: [(false, "Pages"), (true, "Percent")], selection: $byPercent, label: "Progress in")
                    .onChange(of: byPercent) { _, _ in commit() }
            }
            if byPercent {
                HStack(spacing: 12) {
                    Slider(value: percentBinding, in: 0...100, step: 1, onEditingChanged: { sliding in if !sliding { commit() } })
                        .accessibilityLabel("Percent read")
                        .frame(maxWidth: 320)
                        .tint(AccentTones.blue.solid)
                    Text("\(Int((info.percent ?? 0).rounded()))%")
                        .font(CVFonts.mono(size: 13)).foregroundStyle(Theme.textSecondary)
                        .frame(width: 44, alignment: .leading)
                }
            } else {
                HStack(spacing: 8) {
                    Text("Page").textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                    NumberField(placeholder: "0", value: pageBinding).focused($focus, equals: .page).onSubmit(commit)
                    Text("of").textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                    NumberField(placeholder: "pages", value: pagesBinding).focused($focus, equals: .pages).onSubmit(commit)
                }
            }
            if let value = info.progress {
                BookProgressLine(progress: value, height: 4).frame(maxWidth: 420)
            }
        }
    }

    private var percentBinding: Binding<Double> {
        Binding(get: { info.percent ?? 0 }, set: { value in
            info.percent = value
            if value > 0, info.readingStatus == .toRead { info.readingStatus = .reading; info.startedOn = info.startedOn ?? HighlightsMarkdown.day(Date()) }
        })
    }

    private var pageBinding: Binding<Int?> {
        Binding(get: { info.currentPage }, set: { value in
            info.currentPage = value.map { max(0, $0) }
            if (value ?? 0) > 0, info.readingStatus == .toRead { info.readingStatus = .reading; info.startedOn = info.startedOn ?? HighlightsMarkdown.day(Date()) }
        })
    }

    private var pagesBinding: Binding<Int?> {
        Binding(get: { info.pages }, set: { info.pages = $0.flatMap { $0 > 0 ? $0 : nil } })
    }

    @ViewBuilder
    private var dates: some View {
        HStack(spacing: 24) {
            DayField(label: "Started", day: Binding(get: { info.startedOn }, set: { info.startedOn = $0; commit() }))
            DayField(label: "Finished", day: Binding(get: { info.finishedOn }, set: { info.finishedOn = $0; commit() }))
        }
    }

    // MARK: Highlights

    private var highlightsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Text("Highlights").textStyle(.headline).foregroundStyle(Theme.textPrimary).accessibilityAddTraits(.isHeader)
                if !highlights.isEmpty {
                    Text(verbatim: "\(highlights.count)").font(.system(size: 15, weight: .medium)).monospacedDigit().foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                Button { sortByPage() } label: { AppLabel("Sort by page", icon: .arrowsDownUp) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    .disabled(!editable || highlights.count < 2 || HighlightsMarkdown.sortedByPage(highlights) == highlights)
                Button { startComposer(nil) } label: { AppLabel("Add highlight", icon: .plus) }
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .small))
                    .disabled(composing || !editable)
            }
            if availability == .notOnThisMac {
                waitingNotice
            } else {
                if availability == .tooLong { tooLongNotice }
                highlightsList
            }
        }
    }

    private var editable: Bool { availability == .ready }

    /// The place of the highlight being edited, or nil for a new one (or one deleted meanwhile).
    private var editingIndex: Int? { editing.flatMap { highlights.firstIndex(of: $0) } }

    /// Until `highlights.md` is on this Mac nothing can be added, so the highlights another Mac
    /// wrote are never written over by an empty list.
    private var waitingNotice: some View {
        VStack(spacing: 10) {
            AppIconImage(CloudDownloads.shared.icon, size: 26).foregroundStyle(Theme.textTertiary)
            Text("These highlights are still downloading from \(CloudDownloads.shared.provider).")
                .textStyle(.callout).foregroundStyle(Theme.textSecondary)
            Text("They can be changed once they are on this Mac.")
                .textStyle(.labelRegular).foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
    }

    /// A file written in another app past what a book holds: shown, never written over.
    private var tooLongNotice: some View {
        HStack(spacing: 12) {
            AppIconImage(.info, size: 18).foregroundStyle(Theme.textTertiary)
            Text("highlights.md is larger than CreativeVault can change (5 MB), so it is shown as it is.")
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Show in Finder") { model.showInFinder(item) }
                .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
        }
        .padding(14)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .environment(\.onCardSurface, true)
    }

    @ViewBuilder
    private var highlightsList: some View {
        VStack(alignment: .leading, spacing: 16) {
            if composing, editingIndex == nil { composer }
            if highlights.isEmpty, !composing {
                VStack(spacing: 10) {
                    AppIconImage(.quotes, size: 26).foregroundStyle(tones.solid)
                    Text("No highlights yet").textStyle(.callout).foregroundStyle(Theme.textPrimary)
                    Text("Add the passages worth keeping, or import them from Kindle or Readwise.")
                        .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                    Button { model.importHighlightsWithPanel(into: model.space(item.spaceFolder)) } label: { AppLabel("Import highlights", icon: .downloadSimple) }
                        .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                .environment(\.onCardSurface, true)
            }
            VStack(spacing: 12) {
                ForEach(Array(highlights.enumerated()), id: \.offset) { index, highlight in
                    if composing, editingIndex == index {
                        composer
                    } else {
                        HighlightRow(
                            highlight: highlight,
                            tones: tones,
                            editable: editable,
                            onCopy: { model.copyHighlight(highlight, of: item) },
                            onEdit: { startComposer(highlight) },
                            onDelete: { delete(highlight) },
                            onMove: editable && highlights.count > 1 ? { up in move(highlight, up: up) } : nil,
                            canMoveUp: index > 0,
                            canMoveDown: index < highlights.count - 1
                        )
                    }
                }
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                if draft.text.isEmpty {
                    Text("The passage").font(.system(size: 16)).foregroundStyle(Theme.textTertiary).padding(.horizontal, 13).padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $draft.text)
                    .font(.system(size: 16))
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .frame(minHeight: 96, maxHeight: 220)
                    .focused($focus, equals: .passage)
                    .accessibilityLabel("Passage")
            }
            .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(focus == .passage ? Theme.lineFocus : Theme.lineHairline))
            CVTextField(placeholder: "Your note on it (optional)", text: $draft.note)
            HStack(spacing: 10) {
                CVTextField(placeholder: "Page", text: $draft.page).frame(width: 96)
                CVTextField(placeholder: "Location", text: $draft.location).frame(width: 120)
                Spacer()
                Button("Cancel") { withCVAnimation { closeComposer() } }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                Button(editing == nil ? "Add" : "Save") { saveComposer() }
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .small))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(draft.isEmpty)
                    .help("\u{2318}\u{21A9}")
            }
        }
        .padding(16)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .environment(\.onCardSurface, true)
        .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
        .onAppear { focus = .passage }
    }

    // MARK: Actions

    private func load() {
        guard !loaded else { return }
        loaded = true
        baseline = BookFields(item)
        show(baseline)
        byPercent = info.pages == nil && info.percent != nil
        let read = model.bookHighlights(of: item)
        highlights = read.highlights
        availability = read.availability
    }

    /// The fields on screen, as the page would write them.
    private var fields: BookFields {
        var next = info
        let names = authors.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        next.authors = names.isEmpty ? nil : names
        if let pages = next.pages, let page = next.currentPage, page > pages { next.currentPage = pages }
        return BookFields(title: title, info: next)
    }

    /// Puts fields on screen; one being typed in keeps what is typed.
    private func show(_ shown: BookFields) {
        if focus != .title { title = shown.title }
        if focus != .authors { authors = shown.info.authorList.joined(separator: ", ") }
        info = shown.info
    }

    /// Writes what changed here since the details were last read or written, and nothing else.
    private func commit() {
        guard loaded else { return }
        let mine = fields
        guard mine != baseline else { return }
        if let updated = model.updateBook(item, from: baseline, to: mine) {
            baseline = BookFields(updated)
            show(baseline)
        }
    }

    /// The details changed on disk (another Mac, or this page's own write): what is being
    /// changed here stays, the rest follows.
    private func refresh(_ fresh: BookFields) {
        guard loaded, fresh != baseline else { return }
        let merged = BookFields.merged(base: baseline, mine: fields, theirs: fresh)
        baseline = fresh
        show(merged)
    }

    private func startComposer(_ highlight: Highlight?) {
        guard editable else { return }
        withCVAnimation {
            editing = highlight
            draft = highlight.map(HighlightDraft.init) ?? HighlightDraft()
            composing = true
        }
        model.editingPromptID = item.id
    }

    private func closeComposer() {
        composing = false
        editing = nil
        draft = HighlightDraft()
        if model.editingPromptID == item.id { model.editingPromptID = nil }
    }

    /// Adds the highlight, or puts the edited one in place of the one it was, wherever that
    /// one is in the file now.
    private func saveComposer() {
        guard !draft.isEmpty else { return }
        var new = draft.highlight
        let edit: HighlightEdit
        if let old = editing {
            new.added = old.added
            edit = .replace(old, with: new)
        } else {
            new.added = HighlightsMarkdown.day(Date())
            edit = .add(new)
        }
        if let after = model.editHighlights(item, edit, undoName: editing == nil ? "Add Highlight" : "Edit Highlight") {
            withCVAnimation {
                highlights = after
                closeComposer()
            }
        }
    }

    private func delete(_ highlight: Highlight) {
        if let after = model.editHighlights(item, .delete(highlight), undoName: "Delete Highlight") {
            withCVAnimation { highlights = after }
            model.show(Toast(style: .info, message: "Highlight deleted. \u{2318}Z puts it back."))
        }
    }

    private func move(_ highlight: Highlight, up: Bool) {
        if let after = model.editHighlights(item, .move(highlight, up: up), undoName: "Move Highlight") { withCVAnimation { highlights = after } }
    }

    private func sortByPage() {
        if let after = model.editHighlights(item, .sortByPage, undoName: "Sort by Page") { withCVAnimation { highlights = after } }
    }
}

/// What the highlight being written holds.
struct HighlightDraft: Equatable {
    var text = ""
    var note = ""
    var page = ""
    var location = ""

    init() {}

    init(_ highlight: Highlight) {
        text = highlight.text
        note = highlight.note ?? ""
        page = highlight.page ?? ""
        location = highlight.location ?? ""
    }

    var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var highlight: Highlight {
        func clean(_ value: String) -> String? {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return Highlight(text: text.trimmingCharacters(in: .whitespacesAndNewlines), note: clean(note), page: clean(page), location: clean(location))
    }
}

/// One highlight on the book page: the passage with a bar in the book's tone, the note, where
/// it is and when it was added, and Copy, Edit and Delete.
struct HighlightRow: View {
    let highlight: Highlight
    let tones: AccentTones
    /// False while the highlights cannot be changed: only Copy is offered.
    var editable = true
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    var onMove: ((Bool) -> Void)?
    var canMoveUp = false
    var canMoveDown = false
    @ViewState private var hovering = false

    private var meta: String? {
        var parts: [String] = []
        if let place = highlight.place { parts.append(place) }
        if let added = highlight.added { parts.append("Added \(Formatting.day(added))") }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Capsule().fill(highlight.text.isEmpty ? Theme.lineStrong : tones.solid).frame(width: 3)
            VStack(alignment: .leading, spacing: 8) {
                if !highlight.text.isEmpty {
                    Text(highlight.text)
                        .font(.system(size: 16))
                        .lineSpacing(4)
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note = highlight.note {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        AppIconImage(.note, size: 13).foregroundStyle(Theme.textTertiary)
                        Text(note)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textSecondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let meta {
                    Text(meta).textStyle(.micro).foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                IconButton(icon: .copy, label: "Copy highlight", size: 28, bordered: false, tint: hovering ? Theme.textPrimary : Theme.textTertiary, action: onCopy)
                if editable {
                    Button("Edit", action: onEdit)
                        .buttonStyle(PillButtonStyle(kind: .quiet, size: .small))
                    IconButton(icon: .trash, label: "Delete highlight", size: 28, bordered: false, tint: hovering ? Theme.textPrimary : Theme.textTertiary, action: onDelete)
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(hovering ? Theme.surfaceRaised : Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy Highlight", action: onCopy)
            if editable {
                Button("Edit", action: onEdit)
                if let onMove {
                    Divider()
                    Button("Move Up") { onMove(true) }.disabled(!canMoveUp)
                    Button("Move Down") { onMove(false) }.disabled(!canMoveDown)
                }
                Divider()
                Button("Delete", action: onDelete)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Copy highlight", onCopy)
        .accessibilityAction(named: "Edit") { if editable { onEdit() } }
        .accessibilityAction(named: "Delete") { if editable { onDelete() } }
    }
}

/// A small field for a whole number, empty when there is none.
struct NumberField: View {
    let placeholder: String
    @Binding var value: Int?

    var body: some View {
        TextField(placeholder, value: $value, format: .number.grouping(.never))
            .textFieldStyle(.plain)
            .font(.system(size: 14).monospacedDigit())
            .foregroundStyle(Theme.textPrimary)
            .multilineTextAlignment(.trailing)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(width: 76)
            .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.lineHairline))
            .accessibilityLabel(placeholder)
    }
}

/// A date that may be missing: "Started 1 November 2026", changed with the Mac's date field,
/// or "Add" when there is none.
struct DayField: View {
    let label: String
    @Binding var day: String?

    private static var calendar: Calendar { .current }

    private var date: Binding<Date> {
        Binding(
            get: { day.flatMap(Self.date(of:)) ?? Date() },
            set: { day = HighlightsMarkdown.day($0, calendar: Self.calendar) }
        )
    }

    static func date(of day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return DateComponents(calendar: calendar, year: parts[0], month: parts[1], day: parts[2], hour: 12).date
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(label).textStyle(.label).foregroundStyle(Theme.textSecondary)
            if day != nil {
                DatePicker(label, selection: date, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.field)
                    .fixedSize()
                IconButton(icon: .x, label: "Clear the \(label.lowercased()) date", size: 22, bordered: false, tint: Theme.textTertiary) { day = nil }
            } else {
                Button("Add") { day = HighlightsMarkdown.day(Date(), calendar: Self.calendar) }
                    .buttonStyle(PillButtonStyle(kind: .quiet, size: .small))
                    .accessibilityLabel("Add the \(label.lowercased()) date")
            }
        }
    }
}
