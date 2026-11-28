import Foundation

/// Keeps this Mac's search records of a library up to date, in Application Support, never in the
/// library (`AppPaths.libraryCacheDirectory`): one small JSON file per save with what the Mac
/// worked out by looking at it (`DerivedRecord`). Incremental: a save is read again only when its
/// files, declared colours or fonts change. Saves whose files are not downloaded yet wait, and
/// are never requested, so indexing never downloads the whole library.
/// The caller runs `update` on a low priority background queue; it stops between saves when
/// cancelled, and everything done so far is kept.
public final class DerivedIndexer: @unchecked Sendable {
    /// A run that can be stopped from another thread.
    public final class Run: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        public init() {}
        public var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
        public func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    }

    public struct Progress: Sendable, Equatable {
        public var done: Int
        public var total: Int
        public var isFinished: Bool { done >= total }
    }

    public let folder: URL
    /// Files that are not on this Mac are skipped, never requested.
    let probe: any CloudFileProbe
    private let lock = NSLock()
    private var records: [String: DerivedRecord] = [:]
    private var loaded = false
    private var computed = 0

    /// The pictures of Motion saves, frames of their recordings, beside the records:
    /// `<support>/Libraries/<hash>/posters`.
    public let posters: MotionPosterCache

    public init(folder: URL, probe: any CloudFileProbe = SystemCloudFileProbe.shared) {
        self.folder = folder
        self.probe = probe
        posters = MotionPosterCache(folder: folder.deletingLastPathComponent().appendingPathComponent("posters", isDirectory: true), probe: probe)
    }

    /// The records of `store`'s library on this Mac: `<support>/Libraries/<hash>/derived`.
    public convenience init(store: LibraryStore, support: URL) {
        self.init(
            folder: AppPaths.libraryCacheDirectory(for: store.root, in: support).appendingPathComponent("derived", isDirectory: true),
            probe: store.probe
        )
    }

    /// Every record in memory, by save id.
    public var all: [String: DerivedRecord] {
        lock.lock()
        defer { lock.unlock() }
        return records
    }

    public func record(id: String) -> DerivedRecord? {
        lock.lock()
        defer { lock.unlock() }
        return records[id]
    }

    /// How many saves were read (not loaded from disk) since this indexer was made. For tests.
    public var computedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return computed
    }

    // MARK: Disk

    /// Reads the records already on disk, once. Files that cannot be read are ignored; their
    /// saves are simply read again.
    public func loadFromDisk() {
        lock.lock()
        let done = loaded
        loaded = true
        lock.unlock()
        guard !done else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        var found: [String: DerivedRecord] = [:]
        let decoder = JSONDecoder()
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let record = try? decoder.decode(DerivedRecord.self, from: data),
                  record.version == DerivedRecord.currentVersion,
                  file.lastPathComponent == Self.fileName(for: record.id) else { continue }
            found[record.id] = record
        }
        lock.lock()
        for (id, record) in found where records[id] == nil { records[id] = record }
        lock.unlock()
    }

    /// `<id>.json` for ordinary ids; ids that are not safe file names get a hash instead.
    static func fileName(for id: String) -> String {
        if id.count <= 80, FolderNames.isSafeComponent(id), id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) {
            return id + ".json"
        }
        return "id-" + Self.hash(id) + ".json"
    }

    private static func hash(_ text: String) -> String {
        var value: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            value ^= UInt64(byte)
            value = value &* 0x100000001b3
        }
        return String(format: "%016llx", value) + String(text.utf8.count)
    }

    private func write(_ record: DerivedRecord) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(record)
            try data.write(to: folder.appendingPathComponent(Self.fileName(for: record.id)), options: .atomic)
        } catch {
            // The record still helps in memory; it is made again next launch.
        }
    }

    // MARK: Records of earlier builds

    /// Moves the records earlier builds kept inside the library (`.creativevault/derived`) to this
    /// Mac's cache folder. Only when it is a real folder of the library, never a link. Each record
    /// on this Mac that is missing here is copied; one not downloaded is skipped, never fetched.
    /// The first time, `library.txt` gets `migrated: <date>`. `.creativevault/` is removed only when
    /// nothing in it changed for 30 days: a second Mac on an older version may still write there.
    public func migrateLegacy(from store: LibraryStore, now: Date = Date()) {
        let fm = FileManager.default
        let legacy = store.legacyCacheURL
        let derived = legacy.appendingPathComponent("derived", isDirectory: true)
        guard store.isRealFolder(legacy, inside: store.root) else { return }
        if store.isRealFolder(derived, inside: legacy) {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in (try? fm.contentsOfDirectory(at: derived, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? []
            where file.pathExtension == "json" {
                let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
                let destination = folder.appendingPathComponent(file.lastPathComponent)
                guard !fm.fileExists(atPath: destination.path), store.probe.state(of: file) == .local else { continue }
                try? fm.copyItem(at: file, to: destination)
            }
            noteMigrated(now: now)
        }
        if Self.newestChange(in: legacy).map({ now.timeIntervalSince($0) > 30 * 24 * 3600 }) ?? false {
            try? fm.removeItem(at: legacy)
        }
    }

    /// Adds `migrated: <date>` to `library.txt` next to `derived/`, once.
    private func noteMigrated(now: Date) {
        let file = folder.deletingLastPathComponent().appendingPathComponent("library.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        guard !old.split(separator: "\n").contains(where: { $0.hasPrefix("migrated: ") }) else { return }
        let date = ISO8601DateFormatter().string(from: now)
        let text = old + (old.isEmpty || old.hasSuffix("\n") ? "" : "\n") + "migrated: \(date)\n"
        try? Data(text.utf8).write(to: file, options: .atomic)
    }

    /// The newest modification date of a folder and everything in it, walked without following
    /// links. Nil when it cannot be read.
    static func newestChange(in folder: URL) -> Date? {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard var newest = try? folder.resourceValues(forKeys: Set(keys)).contentModificationDate else { return nil }
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [])
        while let url = enumerator?.nextObject() as? URL {
            if let date = try? url.resourceValues(forKeys: Set(keys)).contentModificationDate, date > newest { newest = date }
        }
        return newest
    }

    // MARK: Work

    /// The inputs of a save's record: each file's name, size and date, plus the colours and
    /// fonts `save.json` declares. Nil while a file is still downloading.
    public static func stamp(for item: SavedItem, posters: MotionPosterCache? = nil) -> String? {
        stamp(for: item, probe: SystemCloudFileProbe.shared, posters: posters)
    }

    static func stamp(for item: SavedItem, probe: any CloudFileProbe, posters: MotionPosterCache? = nil) -> String? {
        var parts = ["v\(DerivedRecord.currentVersion)"]
        for url in inputFiles(of: item, posters: posters) {
            let state = probe.state(of: url)
            if state == .notDownloaded || state == .downloading { return nil }
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let date = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
            parts.append("\(url.lastPathComponent):\(values?.fileSize ?? -1):\(Int(date))")
        }
        let declared = (item.save.colours ?? []).map { "\($0.hex)/\($0.role ?? "")/\($0.coverage ?? -1)" }
            + (item.save.fonts ?? []).map { "\($0.family)/\(($0.weights ?? []).map(String.init).joined(separator: "."))" }
        parts.append(declared.joined(separator: ","))
        return parts.joined(separator: "|")
    }

    /// The files a record is made from. The text of a prompt or a code save is one, so the
    /// record is made again when the text changes.
    static func inputFiles(of item: SavedItem, posters: MotionPosterCache? = nil) -> [URL] {
        var urls: [URL] = []
        for url in pictures(of: item, posters: posters) + [item.htmlURL, item.cssURL, item.textURL] {
            if let url, !urls.contains(url) { urls.append(url) }
        }
        return urls
    }

    /// True when the save has no record, or one made from other inputs.
    public func needsWork(_ item: SavedItem) -> Bool {
        guard let stamp = Self.stamp(for: item, probe: probe, posters: posters) else { return false }
        return record(id: item.id)?.stamp != stamp
    }

    /// True when the save has been looked at but its text not read yet.
    func needsText(_ item: SavedItem) -> Bool {
        guard let stamp = Self.stamp(for: item, probe: probe, posters: posters), let record = record(id: item.id) else { return false }
        return record.stamp == stamp && !record.textRead
    }

    /// Reads every save that needs it, newest first, and writes its record: first how each
    /// one looks (colours, fonts, feature print, hash; quick), then the text in its pictures
    /// (slower, and the text model can take a minute to load). Calls `onBatch` with the new
    /// records every few steps and once at the end. Progress counts steps, two per save.
    /// Returns early, keeping what is done, when `isCancelled` says so (by default, when the
    /// current task is cancelled). Records of saves no longer in the library are removed once
    /// nothing is still arriving from iCloud.
    @discardableResult
    public func update(
        _ snapshot: LibrarySnapshot,
        store: LibraryStore,
        batchSize: Int = 8,
        isCancelled: () -> Bool = { Task.isCancelled },
        onBatch: ([DerivedRecord], Progress) -> Void = { _, _ in }
    ) -> Progress {
        loadFromDisk()
        // An animation is looked at by a frame of its recording: made first, once, on this Mac.
        for item in snapshot.items where item.kind == .motion && !isCancelled() {
            _ = autoreleasepool { posters.fileNow(for: item) }
        }
        let looks = snapshot.items.filter(needsWork)
        let lookIDs = Set(looks.map(\.id))
        let texts = snapshot.items.filter { lookIDs.contains($0.id) || needsText($0) }
        var progress = Progress(done: 0, total: looks.count + texts.count)
        var batch: [DerivedRecord] = []
        var lastReport = Date()
        func finished(_ record: DerivedRecord) {
            lock.lock()
            records[record.id] = record
            lock.unlock()
            write(record)
            batch.append(record)
            progress.done += 1
            if batch.count >= batchSize || Date().timeIntervalSince(lastReport) > 1 {
                onBatch(batch, progress)
                batch = []
                lastReport = Date()
            }
        }
        for item in looks {
            if isCancelled() { break }
            guard let stamp = Self.stamp(for: item, probe: probe, posters: posters) else { continue }
            let record = autoreleasepool { Self.makeRecord(for: item, store: store, stamp: stamp, readingText: false, posters: posters) }
            lock.lock()
            computed += 1
            lock.unlock()
            finished(record)
        }
        for item in texts {
            if isCancelled() { break }
            guard needsText(item), var record = record(id: item.id) else { continue }
            record.text = autoreleasepool { Self.readText(of: item, posters: posters) }
            record.textRead = true
            finished(record)
        }
        let stopped = isCancelled()
        if !stopped { progress.done = progress.total }
        onBatch(batch, progress)
        if !stopped, snapshot.pending.isEmpty, snapshot.problems.isEmpty {
            prune(keeping: Set(snapshot.items.map(\.id)))
        }
        return progress
    }

    /// Drops records, and their files, of saves that are gone.
    func prune(keeping ids: Set<String>) {
        lock.lock()
        let gone = records.keys.filter { !ids.contains($0) }
        for id in gone { records[id] = nil }
        lock.unlock()
        for id in gone { try? FileManager.default.removeItem(at: folder.appendingPathComponent(Self.fileName(for: id))) }
        // Files left by a crash or an older app, for saves that are gone too.
        let keep = Set(ids.map(Self.fileName(for:)))
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        where file.pathExtension == "json" && !keep.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
        // And the recording frames of animations that are gone.
        posters.prune(keeping: ids)
    }

    // MARK: One save

    /// Looks at one save: colours from `save.json`, its picture and its CSS; fonts from
    /// `save.json` and the CSS; the text in its pictures; a feature print and a content hash.
    public static func makeRecord(for item: SavedItem, store: LibraryStore, stamp: String, readingText: Bool = true, posters: MotionPosterCache? = nil) -> DerivedRecord {
        var record = DerivedRecord(id: item.id, stamp: stamp, textRead: false)

        // Declared colours first: the extension measured them on the live page.
        for colour in item.save.colours ?? [] {
            guard let hex = OKLab.canonicalHex(colour.hex) else { continue }
            record.colours.append(DerivedColour(hex: hex, source: .save, coverage: colour.coverage, role: colour.role))
        }

        // The picture: the original image when ImageIO can read it, else the capture.
        let pictures = Self.pictures(of: item, posters: posters)
        if let image = pictures.lazy.compactMap({ ImageFeatures.image(at: $0, maxPixel: 512) }).first {
            record.aspect = image.height > 0 ? Double(image.width) / Double(image.height) : nil
            for (hex, coverage) in ImageFeatures.dominantColours(of: image) {
                record.colours.append(DerivedColour(hex: hex, source: .image, coverage: coverage))
            }
            record.featurePrint = try? ImageFeatures.featurePrint(of: image)
        }

        // Code: fonts and colours from the CSS, and from a CSS or SCSS snippet, so its colours
        // find it in search.
        let text = item.kind == .prompt || item.kind == .code ? store.readSaveText(item) : nil
        let snippetCSS = item.kind == .code && ["css", "scss"].contains(item.save.code?.language ?? "") ? text : nil
        let html = store.readText(item.htmlURL, limit: 1 << 20)
        let css = [store.readText(item.cssURL, limit: 1 << 20), snippetCSS].compactMap { $0 }.joined(separator: "\n").nilIfEmpty
        if html != nil || css != nil {
            let sheet = StyleSheetReader.css(html: html, css: css)
            for (hex, uses) in StyleSheetReader.colours(in: sheet).prefix(12) {
                record.colours.append(DerivedColour(hex: hex, source: .css, uses: uses))
            }
            record.fonts = StyleSheetReader.fonts(in: sheet)
        }
        // Declared fonts lead: the extension knows which ones the element really uses.
        var fonts: [DerivedFont] = []
        for font in item.save.fonts ?? [] {
            guard let family = FontName.clean(font.family) else { continue }
            var derived = DerivedFont(family: family, weights: font.weights ?? [])
            if let fromCSS = record.fonts.first(where: { $0.key == derived.key }) {
                derived.weights += fromCSS.weights.filter { !derived.weights.contains($0) }
            }
            if !fonts.contains(where: { $0.key == derived.key }) { fonts.append(derived) }
        }
        for font in record.fonts where !fonts.contains(where: { $0.key == font.key }) { fonts.append(font) }
        record.fonts = Array(fonts.prefix(8))

        if readingText {
            record.text = readText(of: item, posters: posters)
            record.textRead = true
        }

        // The same text (line ends and white space around aside), the same code, or else the
        // same picture, means an exact copy.
        if item.kind == .prompt || item.kind == .code {
            record.contentHash = text.map(TextFiles.contentHash)
        } else if item.htmlURL != nil || item.cssURL != nil {
            record.contentHash = ImageFeatures.sha256(of: [item.htmlURL, item.cssURL].compactMap { $0 })
        } else if let picture = pictures.first {
            record.contentHash = ImageFeatures.sha256(of: [picture])
        }
        return record
    }

    /// The pictures a save is looked at by: the original image, the preview (a prompt's first
    /// result, a board's cover) and the screenshot. None for a code save, even when
    /// `files.preview` lingers from a Change to Code. An animation is looked at by a frame of
    /// its recording once that is made (`MotionPosterCache`), and its preview and screenshot
    /// then count no more: an older save's preview may show the page around it.
    static func pictures(of item: SavedItem, posters: MotionPosterCache? = nil) -> [URL] {
        guard item.kind != .code else { return [] }
        if item.kind == .motion, let poster = posters?.cachedFile(for: item) { return [poster] }
        return [item.imageURL, item.fileURL(item.save.files?.preview), item.fileURL(item.save.files?.screenshot)].compactMap { $0 }
    }

    /// Text in the preview, the screenshot and the image, each picture read once.
    static func readText(of item: SavedItem, posters: MotionPosterCache? = nil) -> String {
        let pictures = Self.pictures(of: item, posters: posters)
        // An imported picture is both the preview and the screenshot: same size, read once.
        var lines: [String] = []
        var seen = Set<Int>()
        for url in pictures where seen.insert((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? url.hashValue).inserted {
            guard let image = ImageFeatures.imageForText(at: url), let text = try? ImageFeatures.recognisedText(in: image) else { continue }
            for line in text.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty, !lines.contains(trimmed) { lines.append(trimmed) }
            }
        }
        return String(lines.joined(separator: "\n").prefix(8000))
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
