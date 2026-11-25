import CreativeVaultCore
import SwiftUI

/// A book open: the cover large, its title and author, where the reading is, the dates, then
/// its highlights. Every change is written as it is made, so closing the page never loses one.
struct BookDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    @ViewState private var title = ""
    @ViewState private var authors = ""
    @ViewState private var info = Save.BookInfo()
    @ViewState private var byPercent = false
    @ViewState private var loaded = false
    @ViewState private var highlights: [Highlight] = []
    /// The highlight being written: its index, or nil for a new one, while `composing`.
    @ViewState private var composing = false
    @ViewState private var editingIndex: Int?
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
        .task(id: "\(item.id)#\(model.highlightsVersion)#\(item.save.editedAt?.timeIntervalSince1970 ?? 0)") {
            highlights = model.highlights(of: item)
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
            }
            if byPercent {
                HStack(spacing: 12) {
                    Slider(value: percentBinding, in: 0...100, step: 1) { Text("Percent read") }
                        .labelsHidden()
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
                    .disabled(highlights.count < 2 || HighlightsMarkdown.sortedByPage(highlights) == highlights)
                Button { startComposer(nil) } label: { AppLabel("Add highlight", icon: .plus) }
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .small))
                    .disabled(composing)
            }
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
            }
            VStack(spacing: 12) {
                ForEach(Array(highlights.enumerated()), id: \.offset) { index, highlight in
                    if composing, editingIndex == index {
                        composer
                    } else {
                        HighlightRow(
                            highlight: highlight,
                            tones: tones,
                            onCopy: { model.copyHighlight(highlight, of: item) },
                            onEdit: { startComposer(index) },
                            onDelete: { delete(index) },
                            onMove: index > 0 || index < highlights.count - 1 ? { up in move(index, up: up) } : nil,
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
                Button(editingIndex == nil ? "Add" : "Save") { saveComposer() }
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .small))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(draft.isEmpty)
                    .help("\u{2318}\u{21A9}")
            }
        }
        .padding(16)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
        .onAppear { focus = .passage }
    }

    // MARK: Actions

    private func load() {
        guard !loaded else { return }
        loaded = true
        title = item.title
        info = item.save.book ?? Save.BookInfo()
        authors = info.authorList.joined(separator: ", ")
        byPercent = info.pages == nil && info.percent != nil
        highlights = model.highlights(of: item)
    }

    /// Writes the title and details when they changed.
    private func commit() {
        guard loaded else { return }
        var next = info
        let names = authors.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        next.authors = names.isEmpty ? nil : names
        if let pages = next.pages, let page = next.currentPage, page > pages { next.currentPage = pages }
        info = next
        model.updateBook(item, title: title, info: next)
    }

    private func startComposer(_ index: Int?) {
        withCVAnimation {
            editingIndex = index
            draft = index.map { HighlightDraft(highlights[$0]) } ?? HighlightDraft()
            composing = true
        }
        model.editingPromptID = item.id
    }

    private func closeComposer() {
        composing = false
        editingIndex = nil
        draft = HighlightDraft()
        if model.editingPromptID == item.id { model.editingPromptID = nil }
    }

    private func saveComposer() {
        guard !draft.isEmpty else { return }
        var list = highlights
        if let index = editingIndex, list.indices.contains(index) {
            var edited = draft.highlight
            edited.added = list[index].added
            list[index] = edited
        } else {
            var new = draft.highlight
            new.added = HighlightsMarkdown.day(Date())
            list.append(new)
        }
        if model.setHighlights(item, list, undoName: editingIndex == nil ? "Add Highlight" : "Edit Highlight") {
            withCVAnimation {
                highlights = list
                closeComposer()
            }
        }
    }

    private func delete(_ index: Int) {
        var list = highlights
        guard list.indices.contains(index) else { return }
        list.remove(at: index)
        if model.setHighlights(item, list, undoName: "Delete Highlight") {
            withCVAnimation { highlights = list }
            model.show(Toast(style: .info, message: "Highlight deleted. \u{2318}Z puts it back."))
        }
    }

    private func move(_ index: Int, up: Bool) {
        let target = up ? index - 1 : index + 1
        guard highlights.indices.contains(index), highlights.indices.contains(target) else { return }
        var list = highlights
        list.swapAt(index, target)
        if model.setHighlights(item, list, undoName: "Move Highlight") { withCVAnimation { highlights = list } }
    }

    private func sortByPage() {
        let list = HighlightsMarkdown.sortedByPage(highlights)
        if model.setHighlights(item, list, undoName: "Sort by Page") { withCVAnimation { highlights = list } }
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
                Button("Edit", action: onEdit)
                    .buttonStyle(PillButtonStyle(kind: .quiet, size: .small))
                IconButton(icon: .trash, label: "Delete highlight", size: 28, bordered: false, tint: hovering ? Theme.textPrimary : Theme.textTertiary, action: onDelete)
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(hovering ? Theme.surfaceRaised : Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy Highlight", action: onCopy)
            Button("Edit", action: onEdit)
            if let onMove {
                Divider()
                Button("Move Up") { onMove(true) }.disabled(!canMoveUp)
                Button("Move Down") { onMove(false) }.disabled(!canMoveDown)
            }
            Divider()
            Button("Delete", action: onDelete)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Copy highlight", onCopy)
        .accessibilityAction(named: "Edit", onEdit)
        .accessibilityAction(named: "Delete", onDelete)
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
