import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Sort, card sizes and Stack piles")
struct LibraryLayoutTests {
    /// A save `hours` hours old, from `domain`, or a file from this Mac when domain is nil.
    func item(_ id: String, _ title: String, _ kind: SaveKind, domain: String?, hours: Double) -> SavedItem {
        let source = domain.map { Save.Source(url: "https://\($0)/page", domain: $0) }
            ?? Save.Source(url: "file:///Users/me/Desktop/\(title).png", domain: LibraryStore.localDomain)
        let save = Save(id: id, kind: kind, title: title, source: source, space: "inbox", createdAt: Date(timeIntervalSince1970: 1_000_000 - hours * 3600))
        return SavedItem(save: save, folderURL: URL(fileURLWithPath: "/tmp/\(id)"), spaceFolder: "inbox")
    }

    var library: [SavedItem] {
        [
            item("a", "hero 10", .section, domain: "linear.app", hours: 1),
            item("b", "Avatar", .icon, domain: "stripe.com", hours: 2),
            item("c", "hero 9", .image, domain: nil, hours: 3),
            item("d", "Button", .section, domain: "linear.app", hours: 4),
            item("e", "Display", .font, domain: "stripe.com", hours: 5),
        ]
    }

    @Test("newest, oldest, name, website and kind each order the saves")
    func sorts() {
        let items = library
        #expect(SaveSort.newest.apply(items).map(\.id) == ["a", "b", "c", "d", "e"])
        #expect(SaveSort.oldest.apply(items).map(\.id) == ["e", "d", "c", "b", "a"])
        // Natural order: "hero 9" before "hero 10".
        #expect(SaveSort.name.apply(items).map(\.id) == ["b", "d", "e", "c", "a"])
        // Linear, then Stripe, newest first within a site, then the file from this Mac.
        #expect(SaveSort.website.apply(items).map(\.id) == ["a", "d", "b", "e", "c"])
        #expect(SaveSort(key: .website, ascending: false).apply(items).map(\.id) == ["b", "e", "a", "d", "c"])
        // Sections, then images, icons and fonts, in the kinds chips' order.
        #expect(SaveSort.kind.apply(items).map(\.id) == ["a", "d", "c", "b", "e"])
    }

    @Test("a header click flips the active column and starts another at its natural direction")
    func headerClicks() {
        #expect(SaveSort.newest.clicked(.date) == .oldest)
        #expect(SaveSort.oldest.clicked(.date) == .newest)
        #expect(SaveSort.newest.clicked(.name) == .name)
        #expect(SaveSort.name.clicked(.name) == SaveSort(key: .name, ascending: false))
        #expect(SaveSort.name.clicked(.date) == .newest)
        #expect(SaveSort(key: .name, ascending: false).matches(.name))
        #expect(!SaveSort.oldest.matches(.newest))
        #expect(SaveSort.menu.map(\.title) == ["Newest", "Oldest", "Name", "Website", "Kind"])
    }

    @Test("each page keeps its own sort key")
    func pageKeys() {
        #expect(SaveSort.pageKey(.all) == "all")
        #expect(SaveSort.pageKey(.space("inbox")) == "space/inbox")
        #expect(SaveSort.pageKey(.folder(space: "inbox", name: "heroes")) == "folder/inbox/heroes")
        #expect(SaveSort.pageKey(.website("linear.app")) != SaveSort.pageKey(.space("linear.app")))
        for page: LibraryFilter in [.all, .recent, .starred, .content, .space("inbox"), .folder(space: "inbox", name: "heroes"), .website("linear.app")] {
            #expect(LibraryFilter(pageKey: SaveSort.pageKey(page)) == page)
        }
        #expect(LibraryFilter(pageKey: "space") == nil)
        #expect(LibraryFilter(pageKey: "elsewhere/x") == nil)
    }

    @Test("three card sizes step with ⌘+ and ⌘−, and the columns follow the width")
    func cardSizes() {
        #expect(CardSize.small.larger == .medium && CardSize.medium.larger == .large && CardSize.large.larger == nil)
        #expect(CardSize.large.smaller == .medium && CardSize.small.smaller == nil)
        #expect((CardSize.small.minimum, CardSize.small.maximum, CardSize.small.spacing) == (180, 260, 16))
        #expect((CardSize.medium.minimum, CardSize.medium.maximum, CardSize.medium.spacing) == (250, 420, 24))
        #expect((CardSize.large.minimum, CardSize.large.maximum, CardSize.large.spacing) == (360, 560, 24))
        // The 1040 pt content column of a 1280 pt window.
        #expect(CardSize.small.columns(width: 1040) == 5)
        #expect(CardSize.medium.columns(width: 1040) == 3)
        #expect(CardSize.large.columns(width: 1040) == 2)
        #expect(CardSize.large.columns(width: 100) == 1)
    }

    @Test("Stack makes one pile per website, the most recent site first, with This Mac apart")
    func piles() {
        let piles = SitePile.group(library)
        #expect(piles.map(\.id) == ["linear.app", "stripe.com", LibraryStore.localDomain])
        #expect(piles[0].items.map(\.id) == ["a", "d"])
        #expect(piles[2].domain == nil)
        #expect(piles[1].newest == library[1].createdAt)
        #expect(SitePile.filter(library, pile: "stripe.com").map(\.id) == ["b", "e"])
        #expect(SitePile.filter(library, pile: LibraryStore.localDomain).map(\.id) == ["c"])
        #expect(SitePile.group([]).isEmpty)
    }

    @Test("the view, the card size and the sorts are remembered, and an unknown value falls back")
    func remembered() throws {
        var config = AppConfig()
        config.viewMode = .stack
        config.cardSize = .large
        config.sorts = ["all": .name, "space/inbox": .oldest]
        let decoded = try JSONDecoder().decode(AppConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded == config)

        let newer = Data(#"{"setupComplete":true,"viewMode":"wall","cardSize":"huge"}"#.utf8)
        let fallback = try JSONDecoder().decode(AppConfig.self, from: newer)
        #expect(fallback.setupComplete)
        #expect(fallback.viewMode == .grid)
        #expect(fallback.cardSize == .medium)
        #expect(fallback.sorts.isEmpty)
    }
}
