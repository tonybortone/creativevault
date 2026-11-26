import Foundation

/// A save plus where it lives on disk.
public struct SavedItem: Hashable, Sendable, Identifiable {
    public var save: Save
    /// The save folder, for example `spaces/inspiration/2026-11-13-linear-hero-01JD8.../`.
    public var folderURL: URL
    /// Space folder name (the first level under `spaces/`).
    public var spaceFolder: String
    /// Folder inside the space, when the save sits one level deeper.
    public var subfolder: String?

    public var id: String { save.id }
    public var kind: SaveKind { save.kind }
    public var title: String { save.displayTitle }
    /// The full host the save came from, as save.json says: `designnotes.substack.com`.
    /// Its source line, Open on… and Copy for AI show this.
    public var domain: String { save.source.domain }
    /// The website it is grouped, filtered and opened under: `substack.com` (`MainSite`).
    public var site: String { MainSite.of(save.source.domain) }
    public var createdAt: Date { save.createdAt }

    public init(save: Save, folderURL: URL, spaceFolder: String, subfolder: String? = nil) {
        self.save = save
        self.folderURL = folderURL
        self.spaceFolder = spaceFolder
        self.subfolder = subfolder
    }

    /// Resolves a path from `save.files` against the save folder.
    /// Paths that leave the folder, directly or through a symbolic link, are ignored.
    public func fileURL(_ relativePath: String?) -> URL? {
        guard let relativePath, !relativePath.isEmpty, !relativePath.hasPrefix("/") else { return nil }
        let components = relativePath.split(separator: "/")
        guard !components.contains("..") else { return nil }
        let url = folderURL.appendingPathComponent(relativePath)
        let base = folderURL.resolvingSymlinksInPath().standardizedFileURL.path
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard resolved.hasPrefix(base.hasSuffix("/") ? base : base + "/") else { return nil }
        return url
    }

    /// The original image of an image save, exactly as the page served it.
    public var imageURL: URL? { fileURL(save.files?.image) }
    /// The main picture, for cards, the detail and Copy for AI: the original image when there
    /// is one, else the part alone (`preview.webp`). A placed save's `screenshot.png` is the
    /// whole visible page, never the main picture; an older save's screenshot was the part.
    /// A board shows its cover, or its first picture before the cover is drawn; a prompt its
    /// first result (`files.preview`). A code save has none, even when `files.preview`
    /// lingers from a Change to Code.
    public var previewURL: URL? {
        switch kind {
        case .code: return nil
        case .board: return fileURL(save.files?.preview) ?? boardImageURLs.first
        default: return imageURL ?? fileURL(save.files?.preview) ?? (placement == nil ? fileURL(save.files?.screenshot) : nil)
        }
    }
    public var screenshotURL: URL? { fileURL(save.files?.screenshot) ?? fileURL(save.files?.preview) }
    /// The page as it looked when the part was saved, for "where it came from".
    public var pageScreenshotURL: URL? { fileURL(save.files?.screenshot) }
    /// Where the part sits on `pageScreenshotURL`, when the save says.
    public var placement: Save.Box.Placement? { save.box?.placement }
    public var faviconURL: URL? { fileURL(save.source.favicon) }
    public var htmlURL: URL? { fileURL(save.files?.html) }
    public var cssURL: URL? { fileURL(save.files?.css) }
    public var videoURL: URL? { fileURL(save.files?.video) ?? fileURL(save.motion?.video) }
    public var fontURLs: [URL] { (save.files?.fonts ?? []).compactMap { fileURL($0) } }

    /// Library relative path, for example `spaces/inspiration/<folder>`.
    public var libraryPath: String {
        var parts = ["spaces", spaceFolder]
        if let subfolder { parts.append(subfolder) }
        parts.append(folderURL.lastPathComponent)
        return parts.joined(separator: "/")
    }
}

/// A website the user saved from, built from the saves: one per main site, so every writer
/// on Substack is in the one `substack.com` website.
public struct Website: Hashable, Sendable, Identifiable {
    /// The main site (`MainSite`), what the card and the page are called.
    public var domain: String
    public var saveCount: Int
    public var lastSaved: Date
    /// Newest saves first, used for the three thumbnails on the card.
    public var recent: [SavedItem]
    public var faviconURL: URL?
    /// Every full host its saves came from, newest first, so searching a writer's name finds
    /// the website: `designnotes.substack.com`, `substack.com`.
    public var hosts: [String] = []

    public var id: String { domain }

    /// The icon of a website or a pile: a save from the main site's own host when there is
    /// one, else the newest save's. `items` are newest first.
    public static func favicon(of items: [SavedItem], site: String) -> URL? {
        items.lazy.filter { Self.isOwnHost($0.domain, of: site) }.compactMap(\.faviconURL).first
            ?? items.lazy.compactMap(\.faviconURL).first
    }

    /// True when every query word (`SearchText.words`) is in its main site or one of its hosts.
    public func matches(_ words: [String]) -> Bool {
        let names = ([domain] + hosts).map(SearchText.normalise).joined(separator: " ")
        return words.allSatisfy { names.contains($0) }
    }

    /// The host a search found the website by, when its main site alone does not match:
    /// `designnotes.substack.com` for "designnotes". Nil when the main site matches.
    public func matchedHost(_ words: [String]) -> String? {
        let site = SearchText.normalise(domain)
        guard !words.isEmpty, !words.allSatisfy({ site.contains($0) }) else { return nil }
        return hosts.first { host in
            let name = SearchText.normalise(host)
            return words.allSatisfy { name.contains($0) }
        }
    }

    static func isOwnHost(_ host: String, of site: String) -> Bool {
        var host = host.lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host == site
    }
}

/// Everything read from the library folder at one moment.
public struct LibrarySnapshot: Sendable {
    public var spaces: [Space]
    /// Newest first.
    public var items: [SavedItem]
    /// Save folders that could not be read, with the reason.
    public var problems: [LibraryProblem]
    /// Saves still arriving from iCloud or another sync service: the folder is there, its
    /// `save.json` is not on this Mac yet.
    public var pending: [PendingSave]
    /// Save folders with the id of a save already in `items` (a move on one Mac while the other
    /// edits): the newest `save.json` is in `items`, the others are here, never shown.
    public var duplicates: [SavedItem]

    public init(spaces: [Space] = [], items: [SavedItem] = [], problems: [LibraryProblem] = [], pending: [PendingSave] = [], duplicates: [SavedItem] = []) {
        self.spaces = spaces
        self.items = items
        self.problems = problems
        self.pending = pending
        self.duplicates = duplicates
    }

    /// Saves still downloading that belong on a page: All saves, their space or their folder.
    public func pending(in filter: LibraryFilter) -> [PendingSave] {
        switch filter {
        case .all: pending
        case .space(let folder): pending.filter { $0.spaceFolder == folder }
        case .folder(let space, let name): pending.filter { $0.spaceFolder == space && $0.subfolder == name }
        default: []
        }
    }

    public static let empty = LibrarySnapshot()

    public var recentWindow: TimeInterval { 7 * 24 * 3600 }

    public func items(in filter: LibraryFilter, now: Date = Date()) -> [SavedItem] {
        switch filter {
        case .all: items
        case .recent: items.filter { now.timeIntervalSince($0.lastChanged) <= recentWindow }
        case .starred: items.filter { $0.save.starred }
        case .content: items.filter { $0.kind.isContent }
        case .reading: items.filter { $0.kind == .book }
        case .space(let folder): items.filter { $0.spaceFolder == folder }
        case .folder(let space, let name): items.filter { $0.spaceFolder == space && $0.subfolder == name }
        // An old route may name a writer's host: the page shows its whole main site.
        case .website(let host): items.filter { [site = MainSite.of(host)] in $0.site == site }
        }
    }

    public func count(_ filter: LibraryFilter, now: Date = Date()) -> Int {
        items(in: filter, now: now).count
    }

    /// Every site saved from, one per main site, most saves first.
    public var websites: [Website] {
        var groups: [String: [SavedItem]] = [:]
        for item in items where !item.domain.isEmpty && item.domain != LibraryStore.localDomain {
            groups[item.site, default: []].append(item)
        }
        return groups.map { site, saves in
            let sorted = saves.sorted(by: SaveSort.newerFirst)
            var hosts: [String] = []
            var seen: Set<String> = []
            for item in sorted where seen.insert(item.domain).inserted { hosts.append(item.domain) }
            return Website(
                domain: site,
                saveCount: saves.count,
                lastSaved: sorted.first?.createdAt ?? .distantPast,
                recent: Array(sorted.prefix(3)),
                faviconURL: Website.favicon(of: sorted, site: site),
                hosts: hosts
            )
        }
        .sorted { ($0.saveCount, $0.lastSaved) > ($1.saveCount, $1.lastSaved) }
    }

    public func space(_ folder: String) -> Space? { spaces.first { $0.folder == folder } }
    public func item(id: String) -> SavedItem? { items.first { $0.id == id } }

    /// The save whose folder `url` is (a card dragged out of the grid), resolving symlinks
    /// and `..`. Nil for any other file or folder.
    public func item(atFolder url: URL) -> SavedItem? {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return items.first { $0.folderURL.standardizedFileURL.resolvingSymlinksInPath().path == path }
    }
}

/// Which saves a page shows.
public enum LibraryFilter: Hashable, Sendable {
    case all, recent, starred, content
    /// Every book, by where it is in its reading: the Reading place in the sidebar.
    case reading
    case space(String)
    case folder(space: String, name: String)
    case website(String)
}

/// A save folder whose save.json has not arrived from iCloud yet. Only its folder name is
/// known, so the title and date come from it: `2026-11-13-linear-hero-01JD8…` is
/// "Linear hero", made when its id says.
public struct PendingSave: Hashable, Sendable, Identifiable {
    public var folderURL: URL
    public var spaceFolder: String
    public var subfolder: String?
    public var title: String
    public var createdAt: Date
    /// Where it is downloading from: "iCloud", "Dropbox" or another provider's name.
    public var provider: String

    public var id: String { folderURL.path }

    public init(folderURL: URL, spaceFolder: String, subfolder: String? = nil, fallbackDate: Date = Date(timeIntervalSince1970: 0), provider: String = "iCloud") {
        self.folderURL = folderURL
        self.spaceFolder = spaceFolder
        self.subfolder = subfolder
        self.provider = provider
        let parsed = Self.parse(folderURL.lastPathComponent)
        title = parsed.title
        createdAt = parsed.date ?? fallbackDate
    }

    /// Title and date from a save folder name: `<date>-<slug>-<id>`, maybe with `-2` added.
    static func parse(_ name: String) -> (title: String, date: Date?) {
        var parts = name.split(separator: "-").map(String.init)
        if parts.count > 1, let last = parts.last, Int(last) != nil, last.count < 4 { parts.removeLast() }
        var date: Date?
        if let id = parts.last, (10...26).contains(id.count), id.allSatisfy({ $0.isLetter || $0.isNumber }), parts.count >= 5 {
            date = ULID.date(of: id)
            parts.removeLast()
        }
        if parts.count >= 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]), parts[0].count == 4 {
            if date == nil { date = DateComponents(calendar: Calendar(identifier: .gregorian), year: year, month: month, day: day).date }
            parts.removeFirst(3)
        }
        let words = parts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard let first = words.first else { return ("A save", date) }
        return (first.uppercased() + words.dropFirst(), date)
    }
}

public struct LibraryProblem: Hashable, Sendable {
    public var url: URL
    public var reason: String
}
