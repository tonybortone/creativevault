import Foundation

/// The HTML and CSS text the search index reads, kept between reloads. A save's code is read
/// again only when its files changed (their modification dates), so a change in one save does
/// not reread the code of every save. Files iCloud has not downloaded are skipped until they
/// arrive (the store's `probe`), so indexing never downloads the whole library.
public final class CodeTextCache: @unchecked Sendable {
    private struct Entry {
        var stamp: [Date?]
        var text: String
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private let limit: Int
    /// How many saves had their files read, for tests.
    public private(set) var reads = 0

    public init(limit: Int = 64 * 1024) {
        self.limit = limit
    }

    public func text(for item: SavedItem, store: LibraryStore) -> String {
        let files = [item.htmlURL, item.cssURL]
        // A file not on this Mac is never read here: indexing never downloads the library.
        if files.contains(where: { url in url.map { store.probe.state(of: $0) == .notDownloaded || store.probe.state(of: $0) == .downloading } ?? false }) { return "" }
        let stamp = files.map { url in url.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate } }
        let key = item.folderURL.path
        lock.lock()
        if let entry = entries[key], entry.stamp == stamp {
            lock.unlock()
            return entry.text
        }
        lock.unlock()
        let text = (store.readText(item.htmlURL, limit: limit) ?? "") + "\n" + (store.readText(item.cssURL, limit: limit) ?? "")
        lock.lock()
        entries[key] = Entry(stamp: stamp, text: text)
        reads += 1
        lock.unlock()
        return text
    }

    /// Drops saves that are no longer in the library.
    public func keepOnly(_ items: [SavedItem]) {
        let keys = Set(items.map(\.folderURL.path))
        lock.lock()
        entries = entries.filter { keys.contains($0.key) }
        lock.unlock()
    }

    static func isNotDownloaded(_ url: URL) -> Bool {
        guard let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus else { return false }
        return status == .notDownloaded
    }
}
