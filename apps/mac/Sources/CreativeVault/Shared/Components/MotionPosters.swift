import CreativeVaultCore
import Foundation
import Observation

/// The pictures of Motion saves on this Mac: a frame of each save's own recording
/// (`MotionPoster`), made once and kept in this Mac's caches for the open library
/// (`MotionPosterCache`), never in the library. Every place that shows a save's picture asks
/// here first (`SavedItem.pictureURL`): the grid card, the list row, Stacks, the command
/// palette, the detail before it plays, drag out, Copy Image, Quick Look and Make Board. The
/// save's `preview.webp` stands in only until a frame is made, which needs the recording on
/// this Mac once; a frame made before stays when iCloud takes the recording back.
@MainActor
final class MotionPosters {
    static let shared = MotionPosters()

    /// One save's picture, so a view redraws only when its own save's picture comes.
    @Observable
    final class Slot {
        var url: URL?
    }

    /// Pictures found on disk, by recording path: read without observing anything.
    private var found: [String: URL] = [:]
    /// Pictures being made, by recording path: a view that read one redraws when it comes.
    private var slots: [String: Slot] = [:]
    /// Recordings already asked about, with their download token: asked once each.
    private var asked: Set<String> = []
    private var generation = 0

    /// The open library's cache, also read off the main thread (drag, Copy Image, Quick Look).
    nonisolated private static let lock = NSLock()
    nonisolated(unsafe) private static var current: MotionPosterCache?

    /// The open library's cache, for Make Board.
    nonisolated static var cache: MotionPosterCache? { lock.withLock { current } }

    /// Starts over for the library that just opened.
    func use(library root: URL, support: URL, probe: any CloudFileProbe) {
        Self.lock.withLock { Self.current = MotionPosterCache(library: root, support: support, probe: probe) }
        for slot in slots.values { slot.url = nil }
        found = [:]
        slots = [:]
        asked = []
        generation += 1
    }

    /// The picture of a Motion save: the one on this Mac's disk at once (also when iCloud took
    /// the recording back), else nil, and it is made in the background when the recording is
    /// on this Mac (never downloaded for it). Nil for any other save.
    func file(for item: SavedItem) -> URL? {
        guard item.kind == .motion, let video = item.videoURL else { return nil }
        let key = video.path
        if let hit = found[key], FileManager.default.fileExists(atPath: hit.path) { return hit }
        if let cached = Self.cache?.cachedFile(for: item) {
            found[key] = cached
            return cached
        }
        let slot = slot(for: key)
        if let made = slot.url { return made }
        // Read, so the view asks again once the recording arrives.
        let cloud = CloudDownloads.shared
        let ask = "\(key)#\(cloud.token(for: video))"
        guard cloud.isLocal(video), !asked.contains(ask) else { return nil }
        asked.insert(ask)
        let generation = self.generation
        Task { [weak self] in await self?.make(item, key: key, generation: generation) }
        return nil
    }

    /// The picture, made now when it is not and the recording is here. For a view that waits
    /// for it before it shows anything (the grid card).
    func make(for item: SavedItem) async -> URL? {
        guard item.kind == .motion, let video = item.videoURL else { return nil }
        if let hit = file(for: item) { return hit }
        guard CloudDownloads.shared.isLocal(video) else { return nil }
        await make(item, key: video.path, generation: generation)
        return found[video.path] ?? slots[video.path]?.url
    }

    private func slot(for key: String) -> Slot {
        if let slot = slots[key] { return slot }
        let slot = Slot()
        slots[key] = slot
        return slot
    }

    private func make(_ item: SavedItem, key: String, generation: Int) async {
        guard let cache = Self.cache else { return }
        let made = await Task.detached(priority: .userInitiated) { await cache.file(for: item) }.value
        guard generation == self.generation, let made else { return }
        let slot = slot(for: key)
        if slot.url != made { slot.url = made }
    }

    /// Off the main thread: the picture made before, else nil.
    nonisolated static func cachedFile(for item: SavedItem) -> URL? {
        guard item.kind == .motion else { return nil }
        return cache?.cachedFile(for: item)
    }
}

extension SavedItem {
    /// The picture that shows for a save: an animation's frame of its own recording once made
    /// on this Mac, else the preview (`previewURL`).
    @MainActor var pictureURL: URL? {
        kind == .motion ? MotionPosters.shared.file(for: self) ?? previewURL : previewURL
    }
}
