import CreativeVaultCore
import SwiftUI

/// 09 Search: the ⌘K palette with Websites, Saves and Actions. ↑ ↓ move, ↵ opens, esc closes.
struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    @ViewState private var query = ""
    @ViewState private var selection = 0
    @ViewState private var listHeight: CGFloat = 0
    @FocusState private var fieldFocused: Bool

    private enum Row: Identifiable {
        case website(Website)
        case save(SearchHit)
        case showSite(Website)
        case newSpace
        case capture

        var id: String {
            switch self {
            case .website(let site): "site-\(site.domain)"
            case .save(let hit): "save-\(hit.id)"
            case .showSite(let site): "show-\(site.domain)"
            case .newSpace: "new-space"
            case .capture: "capture"
            }
        }
    }

    private var websites: [Website] { Array(model.searchIndex.websites(matching: query).prefix(3)) }
    private var hits: [SearchHit] { model.searchIndex.search(query, limit: 8) }

    private var sections: [(String, [Row])] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            let recent = model.snapshot.items.prefix(5).map { Row.save(SearchHit(item: $0, score: 0, field: .title)) }
            return [("Recent", Array(recent)), ("Actions", [.capture, .newSpace])].filter { !$0.1.isEmpty }
        }
        var result: [(String, [Row])] = []
        if !websites.isEmpty { result.append(("Websites", websites.map(Row.website))) }
        if !hits.isEmpty { result.append(("Saves", hits.map(Row.save))) }
        if let first = websites.first { result.append(("Actions", [.showSite(first)])) }
        return result
    }

    private var rows: [Row] { sections.flatMap(\.1) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
                TextField("Search saves, sites, code", text: $query)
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
                            Text("No saves match \u{201C}\(query)\u{201D}")
                                .textStyle(.labelRegular)
                                .foregroundStyle(Theme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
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
                .frame(height: min(max(listHeight, 44), 340))
                .onChange(of: selection) { _, new in
                    guard rows.indices.contains(new) else { return }
                    proxy.scrollTo(rows[new].id)
                }
            }
            HStack(spacing: 16) {
                Label("move", systemImage: "arrow.up.arrow.down")
                Label("open", systemImage: "return")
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
        .onAppear { fieldFocused = true }
        .onChange(of: query) { selection = 0 }
        .onKeyPress(.downArrow) { move(1); return .handled }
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
                Spacer()
                Text(Formatting.saves(site.saveCount)).textStyle(.caption).foregroundStyle(selected ? Theme.textSecondary : Theme.textTertiary)
            case .save(let hit):
                SavePreview(item: hit.item, colourful: model.config.colourfulPreviews, iconSize: 12)
                    .frame(width: 40, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.lineHairline))
                if hit.field == .title || query.isEmpty {
                    highlighted(hit.item.title)
                } else {
                    (Text(hit.item.title + " from ").foregroundStyle(Theme.textSecondary) + highlightedText(hit.item.domain))
                        .textStyle(.labelRegular)
                        .lineLimit(1)
                }
                Spacer()
                KindTag(kind: hit.item.kind)
            case .showSite(let site):
                Image(systemName: "globe").frame(width: 24).foregroundStyle(Theme.textSecondary)
                (Text("Show all \(Formatting.saves(site.saveCount)) from ").foregroundStyle(Theme.textSecondary) + highlightedText(site.domain))
                    .textStyle(.labelRegular)
                Spacer()
            case .newSpace:
                Image(systemName: "folder.badge.plus").frame(width: 24).foregroundStyle(Theme.textSecondary)
                Text("New space").textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                Spacer()
                Kbd(keys: "⌘N")
            case .capture:
                Image(systemName: "scope").frame(width: 24).foregroundStyle(Theme.textSecondary)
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
        case .newSpace:
            model.dialog = .newSpace
        case .capture:
            model.startCapture()
        }
    }

    private func close() {
        withCVAnimation { model.isSearchOpen = false }
    }
}
