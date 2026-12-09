import CreativeVaultCore
import SwiftUI

/// Library › Reading: every book on shelves (Reading, To read, Finished), and at the top the
/// daily review: three highlights picked for the day, the same all day, new ones tomorrow.
struct ReadingPage: View {
    @Environment(AppModel.self) private var model
    @ViewState private var headingVisible = true
    @ViewState private var shelf: [LibraryBook] = []
    @ViewState private var loaded = false

    private var books: [SavedItem] { model.items(for: .reading) }

    /// Changes when a book is added, removed or changed, so the shelf reads it again.
    private var stamp: String {
        books.map { "\($0.id)#\($0.save.editedAt?.timeIntervalSince1970 ?? 0)" }.joined(separator: ",") + "#\(model.highlightsVersion)"
    }

    private var highlightCount: Int { shelf.reduce(0) { $0 + $1.highlights.count } }

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar(title: "Reading", titleVisible: !headingVisible) {
                Button { model.importHighlightsWithPanel() } label: { AppLabel("Import highlights", icon: .downloadSimple, iconSize: 16) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, height: LibraryToolbar.controlHeight))
                    .fixedSize()
                    .help("Import highlights from Kindle or Readwise")
                // The page's own action, so it is the black one, last on the right.
                ToolbarActionButton(action: LibraryToolbar.newBook, kind: .primary) { model.newBook() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    PageHeading(title: "Reading", subtitle: subtitle)
                    if books.isEmpty {
                        empty
                    } else {
                        DailyReviewSection(shelf: shelf, loaded: loaded)
                        ForEach(BookStatus.shelfOrder) { status in
                            let onShelf = books.filter { ($0.save.book?.readingStatus ?? .toRead) == status }
                            if !onShelf.isEmpty { Shelf(status: status, books: onShelf, shelf: shelf) }
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .tracksPageHeading($headingVisible)
        }
        .task(id: stamp) {
            shelf = await model.readingShelf()
            loaded = true
        }
    }

    private var subtitle: String {
        guard !books.isEmpty else { return "The books you read and the passages worth keeping" }
        let highlights = loaded ? " \u{00B7} \(Formatting.plural(highlightCount, "highlight"))" : ""
        return Formatting.plural(books.count, "book") + highlights
    }

    private var empty: some View {
        VStack(spacing: 12) {
            AppIconImage(.bookOpen, size: 30).foregroundStyle(SaveKind.book.tones.solid)
            Text("No books yet").textStyle(.headline).foregroundStyle(Theme.textPrimary)
            Text("Add the book you are reading, or import your highlights from Kindle or Readwise.")
                .textStyle(.callout).fontWeight(.regular).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button { model.newBook() } label: { AppLabel("New book", icon: .bookOpen) }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                Button { model.importHighlightsWithPanel() } label: { AppLabel("Import highlights", icon: .downloadSimple) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}

extension BookStatus {
    /// The shelves, top to bottom.
    static let shelfOrder: [BookStatus] = [.reading, .toRead, .finished]
}

/// Three highlights for today, each with its book, Copy and Open book.
private struct DailyReviewSection: View {
    @Environment(AppModel.self) private var model
    let shelf: [LibraryBook]
    let loaded: Bool

    private var picks: [DailyReview.Pick] {
        DailyReview.picks(from: shelf.map { DailyReview.Book(id: $0.item.id, highlights: $0.highlights) }, on: Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Daily review").textStyle(.headline).foregroundStyle(Theme.textPrimary).accessibilityAddTraits(.isHeader)
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .textStyle(.caption).foregroundStyle(Theme.textTertiary)
            }
            if loaded, picks.isEmpty {
                HStack(spacing: 14) {
                    AppIconImage(.quotes, size: 22).foregroundStyle(SaveKind.book.tones.solid)
                    Text("Add highlights to a book, or import them, and three come back here each day to read again.")
                        .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 520), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                    ForEach(picks) { pick in
                        if let book = shelf.first(where: { $0.item.id == pick.bookID })?.item {
                            ReviewCard(pick: pick, book: model.item(id: book.id) ?? book)
                        }
                    }
                }
            }
        }
    }
}

private struct ReviewCard: View {
    @Environment(AppModel.self) private var model
    let pick: DailyReview.Pick
    let book: SavedItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                AppIconImage(.quotes, size: 18).foregroundStyle(SaveKind.book.tones.solid)
                Spacer(minLength: 8)
                IconButton(icon: .copy, label: "Copy highlight", size: 28, bordered: true) { model.copyHighlight(pick.highlight, of: book) }
                Button("Open book") { model.open(book) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    .fixedSize()
            }
            if !pick.highlight.text.isEmpty {
                Text(pick.highlight.text)
                    .font(.system(size: 16))
                    .lineSpacing(4)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(9)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = pick.highlight.note {
                Text(note).font(.system(size: 14)).foregroundStyle(Theme.textSecondary).lineLimit(4)
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                BookCoverView(item: book)
                    .frame(width: 28, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Theme.lineHairline))
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Text([book.save.book?.authorLine, pick.highlight.place].compactMap { $0 }.joined(separator: " \u{00B7} "))
                        .textStyle(.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .environment(\.onCardSurface, true)
        .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("From \(book.title)")
    }
}

/// One shelf: its name and count, then the covers in a row, scrolling sideways. Each book's
/// cover, title and author line up on the same left edge, the edge of the shelf's name.
private struct Shelf: View {
    @Environment(AppModel.self) private var model
    let status: BookStatus
    let books: [SavedItem]
    let shelf: [LibraryBook]

    /// How far the shelf's scroll view reaches into the page's gutters: enough for a cover's
    /// shadow, well short of the gutter's 32 points.
    private static let bleed: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(status.title).textStyle(.callout).foregroundStyle(Theme.textPrimary).accessibilityAddTraits(.isHeader)
                Text(verbatim: "\(books.count)").font(.system(size: 14, weight: .medium)).monospacedDigit().foregroundStyle(Theme.textTertiary)
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .bottom, spacing: 22) {
                    ForEach(books) { book in
                        ShelfBook(item: book, highlights: shelf.first { $0.item.id == book.id }?.highlights.count)
                    }
                }
                // Room for the shadows and the hover lift inside the scroll view's clip...
                .padding(.horizontal, Self.bleed)
                .padding(.top, 10)
                .padding(.bottom, 14)
            }
            // ...which reaches that far into the page's gutters, so at rest the covers still
            // line up with the shelf's name, and a long shelf is cut well inside the pane.
            .padding(.horizontal, -Self.bleed)
            .scrollIndicators(.never)
        }
    }
}

private struct ShelfBook: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let item: SavedItem
    let highlights: Int?
    @ViewState private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        let info = item.save.book ?? Save.BookInfo()
        Button { model.open(item) } label: {
            VStack(alignment: .leading, spacing: 8) {
                BookCoverView(item: item)
                    .frame(width: 120, height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(focused ? Theme.lineFocus : Theme.lineHairline, lineWidth: focused ? 2 : 1))
                    .shadow(color: Shadows.floatColor, radius: hovering ? 8 : 3, y: hovering ? 5 : 2)
                    .offset(y: hovering && !reduceMotion ? -4 : 0)
                    .heroGeometry(item.id, isSource: model.openSaveID != item.id)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Text(info.authorLine ?? "Unknown author").textStyle(.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                    if info.readingStatus == .reading, let progress = info.progress {
                        BookProgressLine(progress: progress).padding(.top, 3)
                    } else if let highlights, highlights > 0 {
                        Text(Formatting.plural(highlights, "highlight")).textStyle(.caption).foregroundStyle(Theme.textTertiary)
                    }
                }
                .frame(width: 120, alignment: .leading)
                .frame(height: 52, alignment: .top)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .onHover { hovering = $0 }
        .animation(Motion.animation(reduceMotion), value: hovering)
        .contextMenu { ItemMenuItems(item: item) }
        .accessibilityLabel(item.spokenSummary)
        .accessibilityHint("Opens the book")
    }
}
