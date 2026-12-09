import CoreGraphics
import Foundation

/// How a library page shows its saves.
public enum ViewMode: String, Codable, CaseIterable, Hashable, Sendable {
    case list, grid, stack
}

/// The three grid card sizes, stepped with ⌘+ and ⌘−, the View menu and a pinch. The card
/// design is the same at every size; only the column width and the gaps change.
public enum CardSize: String, Codable, CaseIterable, Hashable, Sendable {
    case small, medium, large

    public var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }

    /// Narrowest a card gets before the grid drops a column.
    public var minimum: CGFloat {
        switch self {
        case .small: 180
        case .medium: 250
        case .large: 360
        }
    }

    /// Widest a card grows to while the grid fills the row.
    public var maximum: CGFloat {
        switch self {
        case .small: 260
        case .medium: 420
        case .large: 560
        }
    }

    /// Gap between columns: tight and even, so the pictures read as one wall.
    public var spacing: CGFloat { self == .small ? 16 : 24 }

    /// Gap between rows, after each card's name and source under its picture.
    public var rowSpacing: CGFloat { self == .small ? 20 : 28 }

    /// One step bigger, or nil at Large.
    public var larger: CardSize? {
        switch self {
        case .small: .medium
        case .medium: .large
        case .large: nil
        }
    }

    /// One step smaller, or nil at Small.
    public var smaller: CardSize? {
        switch self {
        case .small: nil
        case .medium: .small
        case .large: .medium
        }
    }

    /// Columns an adaptive grid of this size lays out across `width`.
    public func columns(width: CGFloat) -> Int {
        max(1, Int((width + spacing) / (minimum + spacing)))
    }
}

/// What a sort orders by. Grid and List share one sort per page.
public enum SortKey: String, Codable, CaseIterable, Hashable, Sendable {
    case date, name, website, kind
}

/// The order of the saves on a page: a key and a direction. The Sort menu offers Newest,
/// Oldest, Name, Website and Kind; a List header click on the active column flips it.
public struct SaveSort: Codable, Hashable, Sendable {
    public var key: SortKey
    public var ascending: Bool

    public init(key: SortKey, ascending: Bool) {
        self.key = key
        self.ascending = ascending
    }

    public static let newest = SaveSort(key: .date, ascending: false)
    public static let oldest = SaveSort(key: .date, ascending: true)
    public static let name = SaveSort(key: .name, ascending: true)
    public static let website = SaveSort(key: .website, ascending: true)
    public static let kind = SaveSort(key: .kind, ascending: true)

    /// The Sort menu, in order.
    public static let menu: [SaveSort] = [.newest, .oldest, .name, .website, .kind]

    public var title: String {
        switch key {
        case .date: ascending ? "Oldest" : "Newest"
        case .name: "Name"
        case .website: "Website"
        case .kind: "Kind"
        }
    }

    /// Whether a Sort menu item shows as chosen. Name, Website and Kind stay chosen in
    /// either direction.
    public func matches(_ option: SaveSort) -> Bool {
        key == .date ? self == option : key == option.key
    }

    /// A List header click: the active column flips direction; another column starts at its
    /// natural direction (newest first for dates, A to Z for the rest).
    public func clicked(_ column: SortKey) -> SaveSort {
        if column == key { return SaveSort(key: key, ascending: !ascending) }
        return column == .date ? .newest : SaveSort(key: column, ascending: true)
    }

    /// The saves in this order. Ties fall back to newest first, then the id, so the order
    /// never jumps between reloads. Each save's key is worked out once, not per comparison.
    public func apply(_ items: [SavedItem]) -> [SavedItem] {
        switch key {
        case .date:
            if !ascending, zip(items, items.dropFirst()).allSatisfy({ !SaveSort.newerFirst($1, $0) }) { return items }
            return items.sorted { ascending ? SaveSort.newerFirst($1, $0) : SaveSort.newerFirst($0, $1) }
        case .name:
            return ordered(items.map { ($0, $0.title) }) { $0.localizedStandardCompare($1) }
        case .website:
            // Files from this Mac come after every website, in both directions.
            let keyed = items.map { ($0, SitePile.site(of: $0)) }
            let sites = ordered(keyed.filter { $0.1 != nil }.map { ($0.0, $0.1!) }) { $0.localizedStandardCompare($1) }
            return sites + keyed.filter { $0.1 == nil }.map(\.0).sorted(by: SaveSort.newerFirst)
        case .kind:
            return ordered(items.map { ($0, SaveSort.kindRank($0.kind)) }) { $0 == $1 ? .orderedSame : ($0 < $1 ? .orderedAscending : .orderedDescending) }
        }
    }

    private func ordered<Key>(_ keyed: [(SavedItem, Key)], _ compare: (Key, Key) -> ComparisonResult) -> [SavedItem] {
        keyed.sorted { a, b in
            switch compare(a.1, b.1) {
            case .orderedAscending: ascending
            case .orderedDescending: !ascending
            case .orderedSame: SaveSort.newerFirst(a.0, b.0)
            }
        }
        .map(\.0)
    }

    static func newerFirst(_ a: SavedItem, _ b: SavedItem) -> Bool {
        a.createdAt == b.createdAt ? a.id > b.id : a.createdAt > b.createdAt
    }

    /// Kinds in the order of the kinds chips, then links, posts, videos and unknown kinds.
    static func kindRank(_ kind: SaveKind) -> Int {
        let order: [SaveKind] = [.note, .book, .section, .page, .motion, .image, .board, .icon, .font, .colours, .prompt, .code, .link, .post, .video]
        return order.firstIndex(of: kind) ?? order.count
    }

    /// The key a page's sort is saved under in the config.
    public static func pageKey(_ filter: LibraryFilter) -> String {
        switch filter {
        case .all: "all"
        case .recent: "recent"
        case .starred: "starred"
        case .content: "content"
        case .reading: "reading"
        case .space(let folder): "space/\(folder)"
        case .folder(let space, let name): "folder/\(space)/\(name)"
        case .website(let host): "website/\(MainSite.of(host))"
        }
    }

    /// A page's remembered sort. A website page also finds a sort the previous version kept
    /// for one of its hosts (`website/designnotes.substack.com` for `substack.com`); the
    /// main site's own key wins.
    /// The sorts with `sort` kept for `filter`; Newest, the default, is left out. A website page
    /// also drops what the previous version kept for its hosts, so it never comes back.
    public static func storing(_ sort: SaveSort, for filter: LibraryFilter, in sorts: [String: SaveSort]) -> [String: SaveSort] {
        let key = pageKey(filter)
        var sorts = sorts
        if case .website = filter {
            sorts = sorts.filter { LibraryFilter(pageKey: $0.key).map(pageKey) != key }
        }
        sorts[key] = sort == .newest ? nil : sort
        return sorts
    }

    public static func stored(in sorts: [String: SaveSort], for filter: LibraryFilter) -> SaveSort? {
        let key = pageKey(filter)
        if let sort = sorts[key] { return sort }
        guard case .website = filter else { return nil }
        return sorts.keys.sorted().lazy
            .filter { LibraryFilter(pageKey: $0).map(pageKey) == key }
            .compactMap { sorts[$0] }.first
    }
}

extension LibraryFilter {
    /// The page a `SaveSort.pageKey` names, or nil for anything else.
    public init?(pageKey key: String) {
        let parts = key.split(separator: "/", maxSplits: 2).map(String.init)
        switch (parts.first, parts.count) {
        case ("all", 1): self = .all
        case ("recent", 1): self = .recent
        case ("starred", 1): self = .starred
        case ("content", 1): self = .content
        case ("reading", 1): self = .reading
        case ("space", 2): self = .space(parts[1])
        case ("folder", 3): self = .folder(space: parts[1], name: parts[2])
        case ("website", 2): self = .website(MainSite.of(parts[1]))
        default: return nil
        }
    }
}

/// One Stack pile: the saves of one website on the current page, or the files imported from
/// this Mac. Piles come most recently used site first.
public struct SitePile: Identifiable, Hashable, Sendable {
    /// The website, or nil for files from this Mac and for notes.
    public var domain: String?
    /// Newest first. Set once, so the icon worked out from it stays right.
    public private(set) var items: [SavedItem]
    /// The person's own notes, in a pile of their own rather than with files from this Mac.
    public var isNotes: Bool
    /// The books, in a pile of their own too.
    public var isBooks: Bool

    /// The pile's icon: a save from the main site's own host, else the newest save's. Worked
    /// out once, when the pile is made, not on every redraw of Stack.
    public let faviconURL: URL?

    public init(domain: String?, items: [SavedItem], isNotes: Bool = false, isBooks: Bool = false) {
        self.domain = domain
        self.items = items
        self.isNotes = isNotes
        self.isBooks = isBooks
        faviconURL = domain.map { Website.favicon(of: items, site: $0) } ?? items.lazy.compactMap(\.faviconURL).first
    }

    /// The keys of the notes and books piles. A website's domain never holds a space.
    public static let notesKey = "notes pile"
    public static let booksKey = "books pile"

    /// What a pile is called, by its `id`.
    public static func title(of id: String) -> String {
        switch id {
        case notesKey: "Notes"
        case booksKey: "Books"
        default: id
        }
    }

    public var id: String { isNotes ? Self.notesKey : isBooks ? Self.booksKey : (domain ?? LibraryStore.localDomain) }
    /// What the pile is called: the site, This Mac, Notes or Books.
    public var title: String { Self.title(of: id) }
    public var newest: Date { items.first?.createdAt ?? .distantPast }

    /// The website a save came from, by its main site, or nil for a file from this Mac.
    public static func site(of item: SavedItem) -> String? {
        let domain = item.domain
        return domain.isEmpty || domain == LibraryStore.localDomain || SourceLink.isLocal(item.save) ? nil : item.site
    }

    /// The pile a save goes in: its website, This Mac, the notes or the books.
    static func key(of item: SavedItem) -> String {
        switch item.kind {
        case .note: notesKey
        case .book: booksKey
        default: site(of: item) ?? LibraryStore.localDomain
        }
    }

    /// Groups saves by website, the site with the newest save first. Notes have their own pile.
    public static func group(_ items: [SavedItem]) -> [SitePile] {
        var order: [String] = []
        var groups: [String: [SavedItem]] = [:]
        for item in items.sorted(by: SaveSort.newerFirst) {
            let key = key(of: item)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(item)
        }
        return order.map { key in
            SitePile(
                domain: [LibraryStore.localDomain, notesKey, booksKey].contains(key) ? nil : key,
                items: groups[key] ?? [], isNotes: key == notesKey, isBooks: key == booksKey
            )
        }
    }

    /// The saves of one pile, by its `id`, for the Grid a pile opens to. An id naming one of a
    /// site's hosts (`--site designnotes.substack.com`) opens the main site's pile.
    public static func filter(_ items: [SavedItem], pile id: String) -> [SavedItem] {
        let id = mainID(id)
        return items.filter { key(of: $0) == id }
    }

    /// A pile id with a website named by its main site. Notes, Books and This Mac stay.
    public static func mainID(_ id: String) -> String {
        [notesKey, booksKey, LibraryStore.localDomain].contains(id) ? id : MainSite.of(id)
    }
}
