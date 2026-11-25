import Foundation

/// The searchable text of prompts, code, boards, notes and books, kept between reloads. Its own entries,
/// keyed by save folder and stamped by the text file's modification date, so it never shares
/// `CodeTextCache`'s entries, which are stamped by other files. A text that is not on this
/// Mac yet is skipped until it arrives, so indexing never downloads the library.
public final class BodyTextCache: @unchecked Sendable {
    private struct Entry {
        var stamp: Date?
        var path: String
        var text: String
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private let limit: Int
    private let isLocal: @Sendable (URL) -> Bool
    /// How many texts were read from disk, for tests.
    public private(set) var reads = 0

    /// - Parameter isLocal: whether a file is on this Mac and can be opened without starting
    ///   a download. Today: not marked not downloaded by iCloud.
    public init(limit: Int = 64 * 1024, isLocal: @escaping @Sendable (URL) -> Bool = { BodyTextCache.isOnThisMac($0) }) {
        self.limit = limit
        self.isLocal = isLocal
    }

    /// Today's check: the file is not marked not downloaded by iCloud.
    public static func isOnThisMac(_ url: URL) -> Bool {
        !CodeTextCache.isNotDownloaded(url)
    }

    /// A prompt's text with its settings, a code save's text, a board's captions, a note's
    /// words without their Markdown. Nil for other kinds, and for a text that is not on this
    /// Mac yet.
    public func body(for item: SavedItem, store: LibraryStore) -> String? {
        switch item.kind {
        case .board:
            // From save.json, no file to read.
            let captions = (item.save.board?.items ?? []).compactMap(\.caption).filter { !$0.isEmpty }
            return captions.isEmpty ? nil : captions.joined(separator: "\n")
        case .prompt:
            let settings = (item.save.prompt?.settings ?? []).map { "\($0.key) \($0.value)" }
            let parts = [text(for: item, store: store)].compactMap { $0 } + settings
            return parts.isEmpty ? nil : parts.joined(separator: "\n")
        case .code:
            return text(for: item, store: store)
        case .note:
            return text(for: item, store: store).map(NoteMarkdown.plainText)
        case .book:
            return text(for: item, store: store).map(HighlightsMarkdown.plainText)
        default:
            return nil
        }
    }

    private func text(for item: SavedItem, store: LibraryStore) -> String? {
        guard let url = item.textURL, isLocal(url) else { return nil }
        let stamp = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let key = item.folderURL.path
        lock.lock()
        if let entry = entries[key], entry.stamp == stamp, entry.path == url.path {
            lock.unlock()
            return entry.text
        }
        lock.unlock()
        // A note is searched whole: it is the person's own writing, at most 1 MB.
        // So are a book's highlights, up to 5 MB.
        let limit = item.kind == .note || item.kind == .book ? max(limit, TextFiles.limit(for: item.kind)) : limit
        guard let text = store.readText(url, limit: limit) else { return nil }
        lock.lock()
        entries[key] = Entry(stamp: stamp, path: url.path, text: text)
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
}
