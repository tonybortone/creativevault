import CreativeVaultCore
import SwiftUI

/// 09 Search: the ⌘K palette with Websites, Saves and Actions. ↑ ↓ move, ↵ opens, esc closes.
/// Finds saves by words, and by how they look: a hex code (#5E6AD2) or colour word (indigo,
/// dark, warm), a font (Inter, 600) or words in their pictures, each with a reason chip.
struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    @ViewState private var query = ""
    @ViewState private var selection = 0
    @ViewState private var listHeight: CGFloat = 0
    /// Results for the current query, worked out once per query and index change.
    @ViewState private var found = Found()
    @FocusState private var fieldFocused: Bool

    private struct Found {
        var websites: [Website] = []
        var hits: [SearchHit] = []
    }

    private enum Row: Identifiable {
        case website(Website)
        case save(SearchHit)
        case showSite(Website)
        case showAll(count: Int)
        case newSpace
        case newNote
        case newBook
        case importHighlights
        case reading
        case capture

        init(_ action: PaletteAction) {
            switch action {
            case .newNote: self = .newNote
            case .newBook: self = .newBook
            case .reading: self = .reading
            case .importHighlights: self = .importHighlights
            case .newSpace: self = .newSpace
            case .capture: self = .capture
            }
        }

        var id: String {
            switch self {
            case .website(let site): "site-\(site.domain)"
            case .save(let hit): "save-\(hit.id)"
            case .showSite(let site): "show-\(site.domain)"
            case .showAll: "show-all"
            case .newSpace: "new-space"
            case .newNote: "new-note"
            case .newBook: "new-book"
            case .importHighlights: "import-highlights"
            case .reading: "reading"
            case .capture: "capture"
            }
        }
    }

    /// The tallest the list grows before it scrolls: the empty palette's three recent saves
    /// and four actions fit whole.
    private static let listCap: CGFloat = 400

    private var websites: [Website] { found.websites }
    private var hits: [SearchHit] { Array(found.hits.prefix(8)) }
    private var colour: String? { SearchText.colourQuery(query) }

    /// What no match means, honestly: a colour that nothing is close to, words that may still
    /// turn up while CreativeVault reads the saves, or what else search understands.
    private var noMatchTitle: String {
        if let colour { return "No saves have a colour close to \(colour)" }
        return "No saves match \u{201C}\(query.trimmingCharacters(in: .whitespaces))\u{201D}"
    }

    private var noMatchHint: String {
        if model.indexProgress != nil { return "CreativeVault is still reading your saves, so more can turn up in a moment." }
        if colour != nil { return "Try a nearby colour, or a word such as indigo, dark or warm." }
        return "Try a colour such as #5E6AD2 or indigo, a font such as Inter, or words from a picture."
    }

    private func refresh() {
        found = Found(
            websites: Array(model.searchIndex.websites(matching: query).prefix(3)),
            hits: model.searchIndex.search(query, limit: 200)
        )
    }

    private var sections: [(String, [Row])] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            // Few enough recent saves that New note and New book show without scrolling.
            let recent = model.snapshot.items.prefix(PaletteAction.recentLimit).map { Row.save(SearchHit(item: $0, score: 0, field: .title)) }
            return [("Recent", Array(recent)), ("Actions", PaletteAction.suggested.map(Row.init))].filter { !$0.1.isEmpty }
        }
        var result: [(String, [Row])] = []
        if !websites.isEmpty { result.append(("Websites", websites.map(Row.website))) }
        if !hits.isEmpty { result.append(("Saves", hits.map(Row.save))) }
        var actions: [Row] = []
        if !found.hits.isEmpty { actions.append(.showAll(count: found.hits.count)) }
        if let first = websites.first { actions.append(.showSite(first)) }
        // Typing "new note", "import", "kindle", "books" or "reading" offers those actions.
        actions += PaletteAction.matching(query).map(Row.init)
        if !actions.isEmpty { result.append(("Actions", actions)) }
        return result
    }

    private var rows: [Row] { sections.flatMap(\.1) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let colour {
                    Circle()
                        .fill(Color(hex: colour))
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(Theme.lineStrong, lineWidth: 0.5))
                        .accessibilityHidden(true)
                } else {
                    AppIconImage(.magnifyingGlass, size: 21)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                }
                TextField("Search saves, sites, colours, fonts and text", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.textPrimary)
                    .focused($fieldFocused)
                    .onSubmit { activate(selection) }
                    .accessibilityLabel("Search")
                Kbd(keys: "esc")
            }
            .padding(.horizontal, 20)
            .frame(height: 52)
            Rectangle().fill(Theme.lineHairline).frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if rows.isEmpty {
                            VStack(spacing: 4) {
                                Text(noMatchTitle)
                                    .textStyle(.labelRegular)
                                    .foregroundStyle(Theme.textSecondary)
                                Text(noMatchHint)
                                    .textStyle(.caption).fontWeight(.regular)
                                    .foregroundStyle(Theme.textTertiary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                            .padding(.horizontal, 24)
                            .accessibilityElement(children: .combine)
                        }
                        ForEach(sections, id: \.0) { title, sectionRows in
                            Text(title)
                                .textStyle(.label)
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.top, 12)
                                .padding(.bottom, 4)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(sectionRows) { row in
                                let index = rows.firstIndex { $0.id == row.id } ?? 0
                                rowView(row, selected: index == selection)
                                    .id(row.id)
                                    .onTapGesture { activate(index) }
                                    .onHover { if $0 { selection = index } }
                            }
                        }
                    }
                    .padding(8)
                    .background(GeometryReader { proxy in
                        Color.clear.onAppear { listHeight = proxy.size.height }
                            .onChange(of: proxy.size.height) { _, height in listHeight = height }
                    })
                }
                .frame(height: min(max(listHeight, 44), Self.listCap))
                // A longer list fades out at its foot, so it reads as one that scrolls.
                .overlay(alignment: .bottom) {
                    if listHeight > Self.listCap + 1 {
                        LinearGradient(colors: [Theme.surfacePage.opacity(0), Theme.surfacePage], startPoint: .top, endPoint: .bottom)
                            .frame(height: 28)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .onChange(of: selection) { _, new in
                    guard rows.indices.contains(new) else { return }
                    proxy.scrollTo(rows[new].id)
                }
            }
            HStack(spacing: 16) {
                AppLabel("move", icon: .arrowsDownUp)
                AppLabel("open", icon: .arrowElbowDownLeft)
                Spacer()
            }
            .labelStyle(.titleAndIcon)
            .textStyle(.caption)
            .fontWeight(.regular)
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 20)
            .frame(height: 36)
            .background(Theme.surfaceRaised)
            .accessibilityHidden(true)
        }
        .frame(width: 576)
        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Theme.lineHairline))
        .dialogShadow()
        .onAppear {
            fieldFocused = true
            if let launch = model.launchSearch {
                model.launchSearch = nil
                query = launch
            }
            refresh()
        }
        .onChange(of: query) { selection = 0; refresh() }
        .onChange(of: model.searchRevision) { refresh() }
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.return, phases: .down) { press in
            guard press.modifiers.contains(.command), let index = rows.firstIndex(where: { if case .showAll = $0 { true } else { false } }) else { return .ignored }
            activate(index)
            return .handled
        }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onExitCommand { close() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search")
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder
    private func rowView(_ row: Row, selected: Bool) -> some View {
        HStack(spacing: 12) {
            switch row {
            case .website(let site):
                Favicon(url: site.faviconURL, domain: site.domain, size: 24)
                highlighted(site.domain)
                // Found by a writer's host: say which, so "designnotes" shows why Substack is here.
                if let host = site.matchedHost(SearchText.words(query)) {
                    highlighted(host)
                        .truncationMode(.head)
                        .accessibilityLabel("found by \(host)")
                }
                Spacer()
                Text(Formatting.saves(site.saveCount)).textStyle(.caption).foregroundStyle(selected ? Theme.textSecondary : Theme.textTertiary)
            case .save(let hit):
                SavePreview(item: hit.item, iconSize: 12)
                    .frame(width: 40, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.lineHairline))
                if hit.item.kind == .book, let authors = (hit.item.save.book ?? Save.BookInfo()).shortAuthorLine {
                    // A book says who wrote it, never where it is: "by David Thomas, Andrew Hunt".
                    // Found by its author, the title gives way first, so the match stays in view.
                    let byAuthor = hit.field == .author
                    HStack(spacing: 4) {
                        highlighted(hit.item.title)
                            .frame(minWidth: byAuthor ? 72 : nil, alignment: .leading)
                            .layoutPriority(byAuthor ? 0 : 1)
                        // Only the names are matched, never the word "by".
                        (Text("by ").foregroundStyle(Theme.textSecondary) + highlightedText(authors))
                            .textStyle(.labelRegular)
                            .lineLimit(1)
                            .layoutPriority(byAuthor ? 1 : 0)
                    }
                    .accessibilityElement(children: .combine)
                } else if hit.field == .title || query.isEmpty || hit.item.kind == .book {
                    highlighted(hit.item.title)
                } else {
                    (Text(hit.item.title + " from ").foregroundStyle(Theme.textSecondary) + highlightedText(hit.item.domain))
                        .textStyle(.labelRegular)
                        .lineLimit(1)
                }
                Spacer()
                if let reason = hit.reason {
                    ReasonChip(reason: reason)
                } else {
                    KindTag(kind: hit.item.kind)
                }
            case .showAll(let count):
                AppIconImage(colour == nil ? .squaresFour : .circleHalf, size: 18)
                    .frame(width: 24)
                    .foregroundStyle(Theme.textSecondary)
                Text(count == 1
                    ? (colour == nil ? "Show it in the grid" : "Show the save with this colour")
                    : (colour == nil ? "Show all \(Formatting.saves(count))" : "Show all \(Formatting.saves(count)) with this colour"))
                    .textStyle(.labelRegular)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Kbd(keys: "⌘↵")
            case .showSite(let site):
                AppIconImage(.globeSimple, size: 18).frame(width: 24).foregroundStyle(Theme.textSecondary)
                (Text("Show all \(Formatting.saves(site.saveCount)) from ").foregroundStyle(Theme.textSecondary) + highlightedText(site.domain))
                    .textStyle(.labelRegular)
                Spacer()
            case .newSpace:
                AppIconImage(.folderSimplePlus, size: 18).frame(width: 24).foregroundStyle(Theme.textSecondary)
                Text("New space").textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                Spacer()
                Kbd(keys: "⌘N")
            case .newNote:
                AppIconImage(.note, size: 18).frame(width: 24).foregroundStyle(Theme.textSecondary)
                Text("New note").textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                Spacer()
                Kbd(keys: "⌥⌘N")
            case .newBook:
                AppIconImage(.bookOpen, size: 18).frame(width: 24).foregroundStyle(Theme.textSecondary)
                Text("New book").textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                Spacer()
                Kbd(keys: "⌃⌘N")
            case .importHighlights:
                AppIconImage(.downloadSimple, size: 18).frame(width: 24).foregroundStyle(Theme.textSecondary)
                Text("Import highlights from Kindle or Readwise").textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                Spacer()
            case .reading:
                AppIconImage(.quotes, size: 18).frame(width: 24).foregroundStyle(Theme.textSecondary)
                Text("Show Reading").textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                Spacer()
            case .capture:
                AppIconImage(.crosshairSimple, size: 18).frame(width: 24).foregroundStyle(Theme.textSecondary)
                Text("Open \(model.browserName) to capture").textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                Spacer()
                // The app's own shortcut for this command (Library › Capture in Chrome).
                Kbd(keys: "⌥⌘C")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(selected ? Theme.surfaceControl : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { activate(rows.firstIndex { $0.id == row.id } ?? 0) }
    }

    private func highlighted(_ text: String) -> some View {
        highlightedText(text).textStyle(.labelRegular).lineLimit(1)
    }

    /// Matched letters turn bold.
    private func highlightedText(_ text: String) -> Text {
        var attributed = AttributedString(text)
        attributed.foregroundColor = Theme.textSecondary
        for range in SearchText.matchRanges(in: text, query: query) {
            if let lower = AttributedString.Index(range.lowerBound, within: attributed),
               let upper = AttributedString.Index(range.upperBound, within: attributed) {
                attributed[lower..<upper].font = .system(size: 14, weight: .semibold)
                attributed[lower..<upper].foregroundColor = Theme.textPrimary
            }
        }
        return Text(attributed)
    }

    private func move(_ delta: Int) {
        guard !rows.isEmpty else { return }
        selection = (selection + delta + rows.count) % rows.count
    }

    private func activate(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        close()
        switch row {
        case .website(let site), .showSite(let site):
            model.route = .library(.website(site.domain))
        case .save(let hit):
            model.open(hit.item)
        case .showAll:
            model.showResults(.text(query.trimmingCharacters(in: .whitespaces)))
        case .newSpace:
            model.dialog = .newSpace
        case .newNote:
            model.newNote()
        case .newBook:
            model.newBook()
        case .importHighlights:
            model.importHighlightsWithPanel()
        case .reading:
            model.route = .library(.reading)
        case .capture:
            model.startCapture()
        }
    }

    private func close() {
        withCVAnimation { model.isSearchOpen = false }
    }
}
