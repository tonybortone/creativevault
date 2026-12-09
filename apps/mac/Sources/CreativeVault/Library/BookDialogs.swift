import CreativeVaultCore
import SwiftUI

/// File › New Book: one search field. Typing searches Open Library by title, author or ISBN;
/// a result fills everything and brings its cover. "Add without searching" types the book in.
/// Offline, it says so calmly and offers the same.
struct NewBookDialog: View {
    @Environment(AppModel.self) private var model
    @ViewState private var query = ""
    @ViewState private var state: SearchState = .idle
    /// The results, with the one chosen; they belong to the words they answer.
    @ViewState private var found = BookResults()
    /// The cover being fetched for the book chosen; Cancel stops it, and nothing is added.
    @ViewState private var addTask: Task<Void, Never>?
    @ViewState private var manual = false
    @ViewState private var manualTitle = ""
    @ViewState private var manualAuthors = ""
    @ViewState private var manualPages = ""
    @ViewState private var adding = false
    @ViewState private var spaceFolder = ""
    @FocusState private var focus: Field?

    enum Field: Hashable { case search, title }

    enum SearchState: Equatable {
        case idle, searching, offline, failed, results
    }

    /// The result Add book and Return add: one for the words typed now, never an older search's.
    private var selected: BookSearchResult? { found.pick(for: query) }

    private var place: (space: Space, folder: String?)? {
        model.bookPlace ?? model.space(spaceFolder).map { ($0, nil) }
    }

    var body: some View {
        DialogCard(width: 560) {
            HStack {
                Text("New book").textStyle(.headline).foregroundStyle(Theme.textPrimary)
                Spacer()
                if let target = model.bookPlace {
                    Text("In \(target.space.name)\(target.folder.map { " \u{203A} \(SpaceFolder(name: $0, saveCount: 0).displayName)" } ?? "")")
                        .textStyle(.caption).foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.bottom, 16)
            if manual { manualForm } else { search }
            if model.bookPlace == nil, !model.snapshot.spaces.isEmpty {
                Picker("Add to", selection: $spaceFolder) {
                    ForEach(model.snapshot.spaces) { space in Text(space.name).tag(space.folder) }
                }
                .pickerStyle(.menu)
                .padding(.top, 16)
            }
            HStack(spacing: 12) {
                if manual {
                    Button { withCVAnimation { manual = false }; focus = .search } label: { AppLabel("Search Open Library", icon: .magnifyingGlass) }
                        .buttonStyle(PillButtonStyle(kind: .quiet))
                } else {
                    Button("Add without searching") { startManual() }
                        .buttonStyle(PillButtonStyle(kind: .quiet))
                }
                Spacer()
                Button("Cancel") {
                    addTask?.cancel()
                    addTask = nil
                    withCVAnimation { model.dialog = nil }
                }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button(adding ? "Adding\u{2026}" : "Add book", action: add)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(adding || place == nil || (manual ? manualTitle.trimmingCharacters(in: .whitespaces).isEmpty : selected == nil))
            }
            .padding(.top, 20)
        }
        .onAppear {
            spaceFolder = model.snapshot.spaces.first?.folder ?? ""
            if let typed = model.newBookQuery {
                model.newBookQuery = nil
                query = typed
            }
            focus = .search
        }
        // Closed any way (Esc too): a cover still coming is not waited for, and no book is added.
        .onDisappear { addTask?.cancel() }
    }

    // MARK: Search

    private var search: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                AppIconImage(.magnifyingGlass, size: 16).foregroundStyle(Theme.textTertiary)
                TextField("Title, author or ISBN", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textPrimary)
                    .focused($focus, equals: .search)
                    .onSubmit { if selected != nil { add() } }
                    // ↓ and ↑ choose among the results while typing stays here.
                    .onKeyPress(.downArrow) { found.move(1); return .handled }
                    .onKeyPress(.upArrow) { found.move(-1); return .handled }
                    .accessibilityLabel("Search Open Library")
                    .accessibilityHint("Down and up arrows choose a result, Return adds it")
                if state == .searching { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(focus == .search ? Theme.lineFocus : Theme.lineHairline))
            results
                .frame(height: 300)
            Text("Searching sends only what you type to Open Library, a free catalogue of books.")
                .textStyle(.micro).foregroundStyle(Theme.textTertiary)
        }
        // A pause in typing searches; each new key cancels the search before it.
        .task(id: query) {
            let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard typed.count >= 2 else { state = .idle; found.clear(); return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            state = .searching
            do {
                let results = try await model.bookLookup.search(typed)
                guard !Task.isCancelled else { return }
                found.show(results, for: typed)
                state = .results
            } catch BookLookupError.offline {
                guard !Task.isCancelled else { return }
                found.clear()
                state = .offline
            } catch {
                guard !Task.isCancelled else { return }
                found.clear()
                state = .failed
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        switch state {
        case .idle:
            calm(icon: .bookOpen, title: "Find the book you are reading", text: "Type its title, its author or the ISBN on its back.")
        case .searching:
            calm(icon: .magnifyingGlass, title: "Searching Open Library\u{2026}", text: nil)
        case .offline:
            calm(icon: .cloud, title: "You seem to be offline", text: "Add the book yourself now; its title and author are all it needs.", action: ("Add without searching", startManual))
        case .failed:
            calm(icon: .info, title: "Open Library didn\u{2019}t answer", text: "Try again in a moment, or add the book yourself.", action: ("Add without searching", startManual))
        case .results where found.results.isEmpty:
            calm(icon: .bookOpen, title: "No books found for \u{201C}\(found.query)\u{201D}", text: "Check the spelling, try the author, or add it yourself.", action: ("Add without searching", startManual))
        case .results:
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(found.results) { result in
                            // A button, so the keyboard, Full Keyboard Access and VoiceOver
                            // can choose any result, not only the first.
                            Button { found.select(result) } label: {
                                ResultRow(result: result, selected: found.selected == result)
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture(count: 2).onEnded { found.select(result); add() })
                            .id(result.id)
                        }
                    }
                }
                .scrollIndicators(.automatic)
                .onChange(of: found.index) { _, _ in
                    if let id = found.selected?.id { withCVAnimation { reader.scrollTo(id) } }
                }
            }
        }
    }

    private func calm(icon: AppIcon, title: String, text: String?, action: (String, () -> Void)? = nil) -> some View {
        VStack(spacing: 10) {
            AppIconImage(icon, size: 26).foregroundStyle(Theme.textTertiary)
            Text(title).textStyle(.callout).foregroundStyle(Theme.textPrimary).multilineTextAlignment(.center)
            if let text { Text(text).textStyle(.labelRegular).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center) }
            if let action {
                Button(action.0, action: action.1)
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .environment(\.onCardSurface, true)
    }

    // MARK: Typed in

    private var manualForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Title").textStyle(.label).foregroundStyle(Theme.textSecondary)
            CVTextField(placeholder: "The title of the book", text: $manualTitle, focused: focus == .title)
                .focused($focus, equals: .title)
                .onSubmit(add)
            Text("Author").textStyle(.label).foregroundStyle(Theme.textSecondary)
            CVTextField(placeholder: "Separate several with commas", text: $manualAuthors)
                .onSubmit(add)
            Text("Pages").textStyle(.label).foregroundStyle(Theme.textSecondary)
            CVTextField(placeholder: "Optional", text: $manualPages)
                .frame(width: 140)
                .onSubmit(add)
        }
        .frame(minHeight: 300, alignment: .top)
    }

    private func startManual() {
        withCVAnimation {
            manual = true
            let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if manualTitle.isEmpty, !OpenLibrary.isISBN(typed) { manualTitle = typed }
        }
        focus = .title
    }

    // MARK: Adding

    private func add() {
        guard !adding, let place else { return }
        if manual {
            let title = manualTitle.trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { return }
            let authors = manualAuthors.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let draft = BookDraft(title: title, authors: authors, pages: Int(manualPages.trimmingCharacters(in: .whitespaces)))
            withCVAnimation { model.dialog = nil }
            model.addBook(draft, in: place.space, folder: place.folder)
            return
        }
        guard let result = selected else { return }
        adding = true
        let lookup = model.bookLookup
        addTask = Task { @MainActor in
            var cover: Data?
            if let id = result.coverID {
                // The cover waits at most 10 seconds; past that the book comes without one.
                cover = await Deadline.value(within: 10) {
                    if let large = try? await lookup.cover(id, size: .large) { return large }
                    return try? await lookup.cover(id, size: .medium)
                }
            }
            adding = false
            guard !Task.isCancelled else { return }
            withCVAnimation { model.dialog = nil }
            model.addBook(OpenLibrary.draft(from: result, cover: cover), in: place.space, folder: place.folder)
        }
    }
}

/// One Open Library result: the cover, the title, the author and the year.
private struct ResultRow: View {
    @Environment(AppModel.self) private var model
    let result: BookSearchResult
    let selected: Bool
    @ViewState private var cover: NSImage?
    @ViewState private var hovering = false

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                if let cover {
                    Image(nsImage: cover).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                } else {
                    TypesetCover(title: result.title, author: nil)
                }
            }
            .frame(width: 40, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.lineHairline))
            VStack(alignment: .leading, spacing: 4) {
                Text(result.title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(2)
                Text(byline).textStyle(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if selected { AppIconImage(.checkCircleFill, size: 18).foregroundStyle(Theme.textPrimary) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(selected ? Theme.surfaceSelected : (hovering ? Theme.surfaceRaised : .clear), in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .task(id: result.coverID) {
            guard let id = result.coverID, let data = try? await model.bookLookup.cover(id, size: .medium) else { return }
            cover = NSImage(data: data)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(result.title), \(byline)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var byline: String {
        var parts: [String] = []
        parts.append(result.authors.isEmpty ? "Unknown author" : result.authors.prefix(3).joined(separator: ", "))
        if let year = result.year { parts.append(String(year)) }
        return parts.joined(separator: " \u{00B7} ")
    }
}

/// Import Highlights: what the file holds, with Open Library only when asked, then how it went
/// ("12 books, 340 highlights, 3 already there").
struct ImportHighlightsDialog: View {
    @Environment(AppModel.self) private var model
    @ViewState private var lookUp = false
    @ViewState private var spaceFolder = ""

    var body: some View {
        DialogCard(width: 520) {
            if let review = model.highlightImport {
                switch review.phase {
                case .reading: progress("Reading \(review.files.joined(separator: ", "))\u{2026}", cancel: true)
                case .review: reviewing(review)
                case .working(let looked, let toLookUp):
                    progress(looked < toLookUp ? "Looking up \(looked + 1) of \(toLookUp) on Open Library\u{2026}" : "Importing\u{2026}", cancel: looked < toLookUp)
                case .writing: progress("Importing\u{2026}", cancel: false)
                case .done(let summary, let failed, let skipped): done(summary: summary, failed: failed, skipped: skipped)
                }
            }
        }
        .onAppear { spaceFolder = model.highlightImport?.space?.folder ?? model.snapshot.spaces.first?.folder ?? "" }
        // Esc closes the dialog: what was reading or looking up stops too.
        .onDisappear { if model.highlightImport != nil { model.closeImport() } }
    }

    private func source(_ review: HighlightImportReview) -> String {
        let files = review.files.joined(separator: ", ")
        guard let source = review.source else { return files }
        return "From \(files) (\(source.name))"
    }

    @ViewBuilder
    private func reviewing(_ review: HighlightImportReview) -> some View {
        Text("Import highlights").textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 6)
        Text(source(review)).textStyle(.labelRegular).foregroundStyle(Theme.textSecondary).lineLimit(2).padding(.bottom, 16)
        Text(review.plan.summary).textStyle(.callout).foregroundStyle(Theme.textPrimary).padding(.bottom, review.plan.waiting > 0 ? 4 : 10)
        if review.plan.waiting > 0 {
            Text("\(Formatting.plural(review.plan.waiting, "book")) in your library \(review.plan.waiting == 1 ? "is" : "are") still downloading from \(CloudDownloads.shared.provider), so \(review.plan.waiting == 1 ? "it stays" : "they stay") as \(review.plan.waiting == 1 ? "it is" : "they are"). Import the file again later; nothing is added twice.")
                .textStyle(.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)
        }
        ScrollView {
            VStack(spacing: 2) {
                ForEach(review.plan.entries) { entry in
                    HStack(spacing: 12) {
                        AppIconImage(.bookOpen, size: 15).foregroundStyle(SaveKind.book.tones.solid)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.book.title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                            Text(entry.book.authors.isEmpty ? "Unknown author" : entry.book.authors.joined(separator: ", "))
                                .textStyle(.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(entryLine(entry)).textStyle(.caption).foregroundStyle(Theme.textSecondary).monospacedDigit()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                }
            }
        }
        .frame(maxHeight: 220)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .padding(.bottom, 16)
        if review.plan.newBooks > 0 {
            Toggle(isOn: $lookUp) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Look up covers and details on Open Library").textStyle(.label).foregroundStyle(Theme.textPrimary)
                    Text("Sends the title and author of each new book to openlibrary.org. Off, the books keep only what the file says.")
                        .textStyle(.caption).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.checkbox)
            .padding(.bottom, 12)
            if model.bookPlace == nil && review.space != nil, model.snapshot.spaces.count > 1 {
                Picker("New books go to", selection: $spaceFolder) {
                    ForEach(model.snapshot.spaces) { space in Text(space.name).tag(space.folder) }
                }
                .pickerStyle(.menu)
                .padding(.bottom, 12)
            }
        }
        HStack(spacing: 12) {
            Spacer()
            Button("Cancel") { close() }
                .buttonStyle(PillButtonStyle(kind: .secondary))
                .keyboardShortcut(.cancelAction)
            Button(review.plan.hasChanges ? "Import" : "Done") {
                guard review.plan.hasChanges else { return close() }
                if let space = model.space(spaceFolder), model.bookPlace == nil { model.highlightImport?.space = space; model.highlightImport?.folder = nil }
                model.performImport(lookUp: lookUp)
            }
            .buttonStyle(PillButtonStyle(kind: .primary))
            .keyboardShortcut(.defaultAction)
        }
        .padding(.top, 4)
    }

    private func entryLine(_ entry: ImportPlan.Entry) -> String {
        if entry.waiting { return "still downloading" }
        var parts: [String] = []
        if !entry.added.isEmpty { parts.append("+\(entry.added.count)") }
        if entry.updated > 0 { parts.append("\(entry.updated) updated") }
        if entry.alreadyThere > 0 { parts.append("\(entry.alreadyThere) there") }
        parts.append(entry.existing == nil ? "new book" : "in your library")
        return parts.joined(separator: " \u{00B7} ")
    }

    private func progress(_ text: String, cancel: Bool) -> some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.regular)
            Text(text)
                .textStyle(.callout).foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if cancel {
                Button("Cancel") { close() }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    .keyboardShortcut(.cancelAction)
                    .help("Stops here; nothing is written")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    @ViewBuilder
    private func done(summary: String, failed: Int, skipped: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DialogIcon(icon: .check, tones: .green).padding(.bottom, 16)
            Text("Highlights imported").textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 8)
            Text(summary).textStyle(.callout).foregroundStyle(Theme.textPrimary).padding(.bottom, 6)
            if failed > 0 {
                Text("\(Formatting.plural(failed, "book")) weren\u{2019}t found on Open Library and kept what the file says.")
                    .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
            }
            if skipped > 0 {
                Text("\(Formatting.plural(skipped, "book")) stayed as \(skipped == 1 ? "it was" : "they were"): \(skipped == 1 ? "its" : "their") highlights aren\u{2019}t on this Mac yet. Import the file again later; nothing is added twice.")
                    .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            HStack(spacing: 12) {
                Spacer()
                Button("Show in Reading") {
                    close()
                    model.route = .library(.reading)
                }
                .buttonStyle(PillButtonStyle(kind: .secondary))
                Button("Done") { close() }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 20)
        }
    }

    private func close() {
        model.closeImport()
    }
}
