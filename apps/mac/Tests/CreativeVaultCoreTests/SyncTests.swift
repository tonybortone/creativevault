import Foundation
import Testing
@testable import CreativeVaultCore

// MARK: Fakes

/// A cloud probe whose answers a test sets, by path. A path not listed is on this Mac when it
/// exists, as with `AlwaysLocalProbe`. Never reads iCloud or Dropbox.
final class FakeCloudProbe: CloudFileProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var byPath: [String: CloudFileState] = [:]
    private var asked: [URL] = []

    var requested: [URL] {
        lock.lock(); defer { lock.unlock() }
        return asked
    }

    func set(_ state: CloudFileState, for url: URL) {
        lock.lock(); defer { lock.unlock() }
        byPath[Self.key(url)] = state
    }

    func state(of url: URL) -> CloudFileState {
        lock.lock()
        let listed = byPath[Self.key(url)]
        lock.unlock()
        if let listed { return listed }
        return FileManager.default.fileExists(atPath: url.path) ? .local : .missing
    }

    func requestDownload(_ url: URL) {
        lock.lock(); defer { lock.unlock() }
        asked.append(url)
    }

    func requests(for url: URL) -> Int {
        requested.filter { Self.key($0) == Self.key(url) }.count
    }

    /// The same key for `/var/…` and `/private/var/…`: the parent folder resolved, then the name.
    static func key(_ url: URL) -> String {
        url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            .appendingPathComponent(url.lastPathComponent).path
    }
}

/// iCloud's conflict versions, set by a test. `resolve` copies the chosen version over the file.
final class FakeConflictVersions: ConflictVersions, @unchecked Sendable {
    private let lock = NSLock()
    private var found: [String: [(url: URL, modified: Date)]] = [:]
    private var calls: [(file: String, chosen: URL?)] = []

    var resolved: [(file: String, chosen: URL?)] {
        lock.lock(); defer { lock.unlock() }
        return calls
    }

    func add(_ version: URL, modified: Date, for url: URL) {
        lock.lock(); defer { lock.unlock() }
        found[FakeCloudProbe.key(url), default: []].append((version, modified))
    }

    func conflicts(of url: URL) -> [(url: URL, modified: Date)] {
        lock.lock(); defer { lock.unlock() }
        return found[FakeCloudProbe.key(url)] ?? []
    }

    func resolve(_ url: URL, keeping chosen: URL?) throws {
        if let chosen { try Data(contentsOf: chosen).write(to: url) }
        lock.lock(); defer { lock.unlock() }
        calls.append((FakeCloudProbe.key(url), chosen))
        found[FakeCloudProbe.key(url)] = nil
    }
}

/// Records what file coordination tells a presenter about a folder.
final class FolderPresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let lock = NSLock()
    private var heard: [String] = []

    init(_ url: URL) {
        presentedItemURL = url
        super.init()
        NSFileCoordinator.addFilePresenter(self)
    }

    func stop() { NSFileCoordinator.removeFilePresenter(self) }

    var notes: [String] {
        lock.lock(); defer { lock.unlock() }
        return heard
    }

    private func note(_ text: String) {
        lock.lock(); defer { lock.unlock() }
        heard.append(text)
    }

    func presentedSubitemDidChange(at url: URL) { note("change \(url.lastPathComponent)") }
    func presentedSubitemDidAppear(at url: URL) { note("appear \(url.lastPathComponent)") }
    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) { note("move \(oldURL.lastPathComponent)") }
}

enum SyncSupport {
    static let fm = FileManager.default

    static func setDate(_ url: URL, _ date: Date) throws {
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    static func date(_ url: URL) -> Date { LibraryStore.modificationDate(url) }

    /// A save's JSON with some fields changed, as another Mac would have written it.
    static func saveJSON(from file: URL, changing changes: [String: Any]) throws -> Data {
        var object = try Sample.jsonObject(Data(contentsOf: file))
        for (key, value) in changes { object[key] = value }
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }

    static func title(of file: URL) throws -> String? {
        try Sample.jsonObject(Data(contentsOf: file))["title"] as? String
    }

    /// Waits at most 2 seconds for `condition`.
    static func wait(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<40 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    static func trashNames(_ library: TempLibrary) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: library.trash.path)) ?? []).sorted()
    }
}

// MARK: Library location

@Suite("Library location")
struct LibraryLocationTests {
    let fm = FileManager.default

    /// A fake home with the folders a test names, so paths resolve the same way as the home.
    func home(_ library: TempLibrary, folders: [String]) throws -> URL {
        let home = library.base.appendingPathComponent("Home", isDirectory: true)
        for folder in folders {
            try fm.createDirectory(at: home.appendingPathComponent(folder, isDirectory: true), withIntermediateDirectories: true)
        }
        return home
    }

    func kind(_ url: URL, home: URL, ubiquitous: Bool = false, inside: Bool? = true) -> LibraryLocation.Kind {
        LibraryLocation.of(url, home: home, isUbiquitous: { _ in ubiquitous }, isInternal: { _ in inside }).kind
    }

    @Test("iCloud Drive: Mobile Documents, and Desktop or Documents kept by iCloud")
    func iCloudDrive() throws {
        let library = try TempLibrary(copyFixture: false)
        let icloud = "Library/Mobile Documents/com~apple~CloudDocs/CreativeVault"
        let home = try home(library, folders: [icloud, "Desktop/CreativeVault"])
        #expect(kind(home.appendingPathComponent(icloud), home: home) == .iCloudDrive)
        #expect(kind(home.appendingPathComponent("Desktop/CreativeVault"), home: home, ubiquitous: true) == .iCloudDrive)
        #expect(kind(home.appendingPathComponent("Desktop/CreativeVault"), home: home, ubiquitous: false) == .thisMac)
    }

    @Test("Dropbox: CloudStorage folders, and the older app's info.json")
    func dropbox() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = try home(library, folders: [
            "Library/CloudStorage/Dropbox/CreativeVault",
            "Library/CloudStorage/Dropbox-Personal/CreativeVault",
            "Dropbox/CreativeVault",
            ".dropbox",
        ])
        #expect(kind(home.appendingPathComponent("Library/CloudStorage/Dropbox/CreativeVault"), home: home) == .dropbox)
        #expect(kind(home.appendingPathComponent("Library/CloudStorage/Dropbox-Personal/CreativeVault"), home: home) == .dropbox)

        // Not listed yet: on this Mac.
        let older = home.appendingPathComponent("Dropbox/CreativeVault")
        #expect(kind(older, home: home) == .thisMac)
        let info = ["personal": ["path": home.appendingPathComponent("Dropbox").path]]
        try JSONSerialization.data(withJSONObject: info).write(to: home.appendingPathComponent(".dropbox/info.json"))
        #expect(kind(older, home: home) == .dropbox)
    }

    @Test("another provider is named, and its account never shows")
    func otherCloud() throws {
        let library = try TempLibrary(copyFixture: false)
        let folder = "Library/CloudStorage/GoogleDrive-someone@example.com/CreativeVault"
        let home = try home(library, folders: [folder])
        let location = LibraryLocation.of(home.appendingPathComponent(folder), home: home, isUbiquitous: { _ in false }, isInternal: { _ in true })
        #expect(location.kind == .otherCloud("Google Drive"))
        #expect(location.providerName == "Google Drive")
        #expect(location.isSynced)

        // The name is worked out from the path alone; nothing under the real home is read.
        let name = AppPaths.displayName(for: AppPaths.homeDirectory.appendingPathComponent(folder))
        #expect(name == "Google Drive › CreativeVault")
        #expect(!name.contains("someone"))
        #expect(!name.contains("example.com"))
    }

    @Test("an external drive, this Mac, and a link to a Dropbox folder")
    func drivesAndLinks() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = try home(library, folders: ["Library/CloudStorage/Dropbox/CreativeVault", "Documents/CreativeVault", "Desktop"])
        let documents = home.appendingPathComponent("Documents/CreativeVault")
        if case .externalDrive = kind(documents, home: home, inside: false) {} else {
            Issue.record("a volume that is not inside this Mac is an external drive")
        }
        #expect(kind(documents, home: home) == .thisMac)
        #expect(kind(documents, home: home, inside: nil) == .thisMac)

        let link = home.appendingPathComponent("Desktop/Library link")
        try fm.createSymbolicLink(at: link, withDestinationURL: home.appendingPathComponent("Library/CloudStorage/Dropbox/CreativeVault"))
        #expect(kind(link, home: home) == .dropbox)
    }

    @Test("what a save still downloading names")
    func downloadSource() {
        #expect(LibraryLocation(kind: .iCloudDrive).downloadSource == "iCloud")
        #expect(LibraryLocation(kind: .thisMac).downloadSource == "iCloud")
        #expect(LibraryLocation(kind: .dropbox).downloadSource == "Dropbox")
        #expect(LibraryLocation(kind: .otherCloud("OneDrive")).downloadSource == "OneDrive")
        #expect(!LibraryLocation(kind: .thisMac).isSynced)
        #expect(!LibraryLocation(kind: .externalDrive("Studio")).isSynced)
        #expect(LibraryLocation(kind: .thisMac).providerName == nil)
    }

    @Test("isInICloudDrive agrees with the path rule and reads nothing")
    func pathOnly() {
        let home = AppPaths.homeDirectory
        let token = UUID().uuidString
        let paths = [
            "Library/Mobile Documents/com~apple~CloudDocs/CreativeVault-\(token)",
            "Library/Mobile Documents/iCloud~com~example~app/Documents-\(token)",
            "Library/CloudStorage/Dropbox/CreativeVault-\(token)",
            "Desktop/CreativeVault-\(token)",
            "CreativeVault-\(token)",
        ]
        for path in paths {
            let url = home.appendingPathComponent(path, isDirectory: true)
            #expect(!fm.fileExists(atPath: url.path))
            let rule = LibraryLocation.pathKind(url.standardizedFileURL.path, home: home.standardizedFileURL.path) == .iCloudDrive
            #expect(AppPaths.isInICloudDrive(url) == rule, "\(path)")
            #expect(rule == path.hasPrefix("Library/Mobile Documents/"), "\(path)")
        }
    }
}

// MARK: Files not downloaded

@Suite("Files not downloaded")
struct FilesNotDownloadedTests {
    let fm = FileManager.default

    func pendingSave(_ state: CloudFileState) throws {
        let library = try TempLibrary()
        let probe = FakeCloudProbe()
        let store = library.store(location: LibraryLocation(kind: .dropbox), probe: probe)
        let before = store.load()
        let item = try #require(before.items.first { $0.spaceFolder == "clients" })
        let saveJSON = item.folderURL.appendingPathComponent("save.json")
        // Broken on disk: reading it would list a problem.
        try Data("not json at all".utf8).write(to: saveJSON)
        probe.set(state, for: saveJSON)

        let snapshot = store.load()
        #expect(!snapshot.items.contains { $0.id == item.id })
        #expect(snapshot.items.count == before.items.count - 1)
        #expect(snapshot.problems.isEmpty)
        let pending = try #require(snapshot.pending.first { FakeCloudProbe.key($0.folderURL) == FakeCloudProbe.key(item.folderURL) })
        #expect(pending.provider == "Dropbox")
        #expect(pending.spaceFolder == "clients")
        #expect(probe.requests(for: saveJSON) == 1)
    }

    @Test("a save whose save.json is not downloaded is a pending save, requested once and never read")
    func notDownloaded() throws { try pendingSave(.notDownloaded) }

    @Test("a save whose save.json is downloading is a pending save too")
    func downloading() throws { try pendingSave(.downloading) }

    @Test("existingSave skips a save.json not on this Mac")
    func existingSave() throws {
        let library = try TempLibrary()
        let probe = FakeCloudProbe()
        let store = library.store(location: LibraryLocation(kind: .iCloudDrive), probe: probe)
        let item = try #require(store.load().items.first { $0.spaceFolder == "clients" })
        let saveJSON = item.folderURL.appendingPathComponent("save.json")

        probe.set(.notDownloaded, for: saveJSON)
        #expect(store.existingSave(id: item.id, inSpace: "clients") == nil)
        probe.set(.local, for: saveJSON)
        #expect(store.existingSave(id: item.id, inSpace: "clients")?.id == item.id)
    }

    @Test("CodeTextCache reads nothing for code not downloaded")
    func codeText() throws {
        let library = try TempLibrary()
        let probe = FakeCloudProbe()
        let store = library.store(location: LibraryLocation(kind: .dropbox), probe: probe)
        let item = try #require(store.load().items.first { $0.htmlURL != nil })
        probe.set(.notDownloaded, for: try #require(item.htmlURL))

        let cache = CodeTextCache()
        #expect(cache.text(for: item, store: store) == "")
        #expect(cache.reads == 0)
        #expect(probe.requested.isEmpty)
    }

    @Test("DerivedIndexer skips pictures not downloaded and asks for nothing")
    func indexer() throws {
        let library = try TempLibrary()
        let probe = FakeCloudProbe()
        let store = library.store(location: LibraryLocation(kind: .iCloudDrive), probe: probe)
        let all = store.load()
        let withFiles = all.items.filter { !DerivedIndexer.inputFiles(of: $0).isEmpty }
        #expect(!withFiles.isEmpty)
        for item in withFiles {
            // An animation is looked at by a frame of its recording: the video is not here either.
            for url in DerivedIndexer.pictures(of: item) + [item.videoURL].compactMap({ $0 }) { probe.set(.notDownloaded, for: url) }
        }
        let pictured = withFiles.filter { !DerivedIndexer.pictures(of: $0).isEmpty }
        #expect(!pictured.isEmpty)

        let indexer = DerivedIndexer(store: store, support: library.support)
        #expect(pictured.allSatisfy { !indexer.needsWork($0) })
        let progress = indexer.update(LibrarySnapshot(spaces: all.spaces, items: pictured), store: store)
        #expect(progress.total == 0)
        #expect(indexer.computedCount == 0)
        #expect(probe.requested.isEmpty)
    }

    @Test("LibraryUsage counts the full size and the size on this Mac apart")
    func usage() throws {
        let library = try TempLibrary()
        let probe = FakeCloudProbe()
        let store = library.store(location: LibraryLocation(kind: .iCloudDrive), probe: probe)
        let items = store.load().items
        let away = Array(items.filter { $0.previewURL != nil }.prefix(2))
        #expect(away.count == 2)
        let awayKeys = Set(away.compactMap(\.previewURL).map(FakeCloudProbe.key))
        for item in away { probe.set(.notDownloaded, for: try #require(item.previewURL)) }

        var files = 0
        let enumerator = fm.enumerator(at: library.root, includingPropertiesForKeys: [.isRegularFileKey])
        while let url = enumerator?.nextObject() as? URL {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { files += 1 }
        }
        let usage = store.usage(items: items) { url in
            (100, awayKeys.contains(FakeCloudProbe.key(url)) ? 0 : 100)
        }
        #expect(usage.totalBytes == Int64(files) * 100)
        #expect(usage.localBytes == Int64(files - 2) * 100)
        #expect(usage.saves == items.count)
        #expect(usage.savesOnThisMac == items.count - 2)
    }
}

// MARK: Caches stay on this Mac

@Suite("Caches stay on this Mac")
struct CachesStayOnThisMacTests {
    let fm = FileManager.default

    @Test("prepare, a save and indexing leave nothing extra in the library")
    func nothingInLibrary() throws {
        let library = try TempLibrary(copyFixture: false)
        let store = library.store(location: LibraryLocation(kind: .iCloudDrive))
        try store.prepare()
        _ = try store.createSpace(name: "Inspiration")
        // Fonts and no pictures: a record is made without Vision.
        let item = try store.write(Sample.save(title: "Type pairing", fonts: [.init(family: "Inter", weights: [400, 700])]))

        let indexer = DerivedIndexer(store: store, support: library.support)
        indexer.update(store.load(), store: store)

        #expect(!fm.fileExists(atPath: store.legacyCacheURL.path))
        let cache = AppPaths.libraryCacheDirectory(for: store.root, in: library.support)
        #expect(cache.deletingLastPathComponent().path == library.support.appendingPathComponent("Libraries").path)
        #expect(cache.lastPathComponent.count == 16)
        #expect(cache.lastPathComponent.allSatisfy { "0123456789abcdef".contains($0) })
        #expect(fm.fileExists(atPath: cache.appendingPathComponent("derived/\(DerivedIndexer.fileName(for: item.id))").path))
        #expect(indexer.folder.standardizedFileURL.path == cache.appendingPathComponent("derived").standardizedFileURL.path)
    }

    @Test("a save from Chrome into a synced library makes no .creativevault")
    func hostSave() throws {
        let library = try TempLibrary()
        let host = library.host(location: LibraryLocation(kind: .iCloudDrive))
        let response = try Sample.jsonObject(host.handle(Sample.request([
            "type": "save", "save": Sample.saveObject(Sample.save(title: "From Chrome, synced")), "files": ["html": "<section></section>"],
        ])))
        #expect(response["ok"] as? Bool == true)
        #expect(library.store().load().items.contains { $0.title == "From Chrome, synced" })
        #expect(!fm.fileExists(atPath: library.root.appendingPathComponent(".creativevault").path))
    }

    @Test("staging order")
    func stagingOrder() {
        typealias Store = LibraryStore
        #expect(Store.stagingOrder(synced: false, replacementAvailable: true, temporaryOnSameVolume: true) == [.itemReplacement, .libraryTmp, .temporaryDirectory])
        #expect(Store.stagingOrder(synced: false, replacementAvailable: true, temporaryOnSameVolume: false) == [.itemReplacement, .libraryTmp, .temporaryDirectory])
        #expect(Store.stagingOrder(synced: true, replacementAvailable: true, temporaryOnSameVolume: true) == [.itemReplacement, .temporaryDirectory, .libraryTmp])
        #expect(Store.stagingOrder(synced: true, replacementAvailable: true, temporaryOnSameVolume: false) == [.itemReplacement, .libraryTmp])
        #expect(Store.stagingOrder(synced: false, replacementAvailable: false, temporaryOnSameVolume: true) == [.libraryTmp, .temporaryDirectory])
        #expect(Store.stagingOrder(synced: true, replacementAvailable: false, temporaryOnSameVolume: true) == [.temporaryDirectory, .libraryTmp])
        #expect(Store.stagingOrder(synced: true, replacementAvailable: false, temporaryOnSameVolume: false) == [.libraryTmp])
    }

    /// Legacy records in `.creativevault/derived` of the library, as earlier builds left them.
    func legacy(_ library: TempLibrary, ids: [String]) throws -> URL {
        let derived = library.root.appendingPathComponent(".creativevault/derived", isDirectory: true)
        try fm.createDirectory(at: derived, withIntermediateDirectories: true)
        for id in ids { try Data("{\"id\":\"\(id)\"}".utf8).write(to: derived.appendingPathComponent("\(id).json")) }
        return derived
    }

    @Test("old records move out of the library, and .creativevault goes only after 30 quiet days")
    func migrate() throws {
        let library = try TempLibrary()
        let probe = FakeCloudProbe()
        let store = library.store(location: LibraryLocation(kind: .iCloudDrive), probe: probe)
        let derived = try legacy(library, ids: ["01M788Y4W0SS6YS3C4DWA7N360", "01M7A1JWP0AWSH8VHTPRE95B9E", "01M79W4Y90P1XPA7Z3DJ8FSSZ5"])
        let recent = derived.appendingPathComponent("01M7A1JWP0AWSH8VHTPRE95B9E.json")
        try SyncSupport.setDate(recent, Date().addingTimeInterval(-24 * 3600))
        let away = derived.appendingPathComponent("01M79W4Y90P1XPA7Z3DJ8FSSZ5.json")
        probe.set(.notDownloaded, for: away)

        let now = Date()
        AppPaths.markLibraryCacheUsed(for: store.root, in: library.support, now: now)
        let indexer = DerivedIndexer(store: store, support: library.support)
        indexer.migrateLegacy(from: store, now: now)

        #expect(fm.fileExists(atPath: indexer.folder.appendingPathComponent("01M788Y4W0SS6YS3C4DWA7N360.json").path))
        #expect(fm.fileExists(atPath: indexer.folder.appendingPathComponent("01M7A1JWP0AWSH8VHTPRE95B9E.json").path))
        #expect(!fm.fileExists(atPath: indexer.folder.appendingPathComponent("01M79W4Y90P1XPA7Z3DJ8FSSZ5.json").path))
        // Copied, never moved: a second Mac on an older version may still use them.
        #expect(fm.fileExists(atPath: recent.path))
        #expect(fm.fileExists(atPath: store.legacyCacheURL.path))
        let note = try String(contentsOf: indexer.folder.deletingLastPathComponent().appendingPathComponent("library.txt"), encoding: .utf8)
        #expect(note.contains("path: "))
        #expect(note.split(separator: "\n").filter { $0.hasPrefix("migrated: ") }.count == 1)

        // Again a day later: nothing new, one migrated line, the folder stays.
        indexer.migrateLegacy(from: store, now: now.addingTimeInterval(24 * 3600))
        let again = try String(contentsOf: indexer.folder.deletingLastPathComponent().appendingPathComponent("library.txt"), encoding: .utf8)
        #expect(again.split(separator: "\n").filter { $0.hasPrefix("migrated: ") }.count == 1)
        #expect(fm.fileExists(atPath: store.legacyCacheURL.path))

        // Nothing in it changed for 31 days: removed.
        indexer.migrateLegacy(from: store, now: now.addingTimeInterval(31 * 24 * 3600))
        #expect(!fm.fileExists(atPath: store.legacyCacheURL.path))
        #expect(fm.fileExists(atPath: indexer.folder.appendingPathComponent("01M788Y4W0SS6YS3C4DWA7N360.json").path))
    }

    @Test("a .creativevault that is a link is never followed or deleted")
    func linkedLegacy() throws {
        let library = try TempLibrary()
        let store = library.store(location: LibraryLocation(kind: .iCloudDrive))
        let elsewhere = library.base.appendingPathComponent("Elsewhere", isDirectory: true)
        try fm.createDirectory(at: elsewhere.appendingPathComponent("derived"), withIntermediateDirectories: true)
        let outside = elsewhere.appendingPathComponent("derived/01M788Y4W0SS6YS3C4DWA7N360.json")
        try Data("{}".utf8).write(to: outside)
        try fm.createSymbolicLink(at: store.legacyCacheURL, withDestinationURL: elsewhere)

        let indexer = DerivedIndexer(store: store, support: library.support)
        indexer.migrateLegacy(from: store, now: Date().addingTimeInterval(400 * 24 * 3600))

        #expect((try? fm.destinationOfSymbolicLink(atPath: store.legacyCacheURL.path)) != nil)
        #expect(fm.fileExists(atPath: outside.path))
        #expect(!fm.fileExists(atPath: indexer.folder.appendingPathComponent("01M788Y4W0SS6YS3C4DWA7N360.json").path))
    }

    @Test("each library has its own cache folder, removed after 90 days unused")
    func oldCaches() throws {
        let library = try TempLibrary(copyFixture: false)
        let support = library.support
        let old = library.base.appendingPathComponent("Old library", isDirectory: true)
        let recent = library.base.appendingPathComponent("Recent library", isDirectory: true)
        for folder in [old, recent] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        let oldCache = AppPaths.libraryCacheDirectory(for: old, in: support)
        let recentCache = AppPaths.libraryCacheDirectory(for: recent, in: support)
        #expect(oldCache != recentCache)

        let now = Date()
        let day: TimeInterval = 24 * 3600
        AppPaths.markLibraryCacheUsed(for: old, in: support, now: now.addingTimeInterval(-91 * day))
        AppPaths.markLibraryCacheUsed(for: recent, in: support, now: now.addingTimeInterval(-89 * day))
        let text = try String(contentsOf: recentCache.appendingPathComponent("library.txt"), encoding: .utf8)
        #expect(text.contains("path: \(recent.standardizedFileURL.path)"))

        // Not a cache folder: never touched, however old.
        let libraries = support.appendingPathComponent("Libraries", isDirectory: true)
        let strangers = ["not-a-cache", "zzzzzzzzzzzzzzzz", "0123456789abcdef0"].map { libraries.appendingPathComponent($0, isDirectory: true) }
        for stranger in strangers {
            try fm.createDirectory(at: stranger, withIntermediateDirectories: true)
            let file = stranger.appendingPathComponent("library.txt")
            try Data("path: /nowhere\n".utf8).write(to: file)
            try SyncSupport.setDate(file, now.addingTimeInterval(-400 * day))
        }

        // The open library is kept, however old.
        AppPaths.removeOldLibraryCaches(in: support, keeping: old, now: now)
        #expect(fm.fileExists(atPath: oldCache.path))

        AppPaths.removeOldLibraryCaches(in: support, keeping: nil, now: now)
        #expect(!fm.fileExists(atPath: oldCache.path))
        #expect(fm.fileExists(atPath: recentCache.path))
        for stranger in strangers { #expect(fm.fileExists(atPath: stranger.path), "\(stranger.lastPathComponent)") }
    }
}

// MARK: Coordinated writes

@Suite("Coordinated writes")
struct CoordinatedWritesTests {
    @Test("a presenter hears an edit of save.json and a move", .timeLimit(.minutes(1)))
    func presenters() async throws {
        let library = try TempLibrary()
        let store = library.store(location: LibraryLocation(kind: .iCloudDrive))
        let item = try #require(store.load().items.first { $0.spaceFolder == "inspiration" && $0.subfolder == nil })

        let folder = FolderPresenter(item.folderURL)
        defer { folder.stop() }
        var save = item.save
        save.title = "Renamed on this Mac"
        let updated = try store.update(item, with: save)
        #expect(await SyncSupport.wait { folder.notes.contains("change save.json") }, "heard: \(folder.notes)")

        let spaces = FolderPresenter(store.spacesURL)
        defer { spaces.stop() }
        _ = try store.move(updated, toSpace: "clients")
        let name = updated.folderURL.lastPathComponent
        #expect(await SyncSupport.wait { spaces.notes.contains("move \(name)") }, "heard: \(spaces.notes)")
    }

    @Test("a save from Chrome is coordinated too", .timeLimit(.minutes(1)))
    func hostSave() async throws {
        let library = try TempLibrary()
        let space = library.root.appendingPathComponent("spaces/inspiration", isDirectory: true)
        let presenter = FolderPresenter(space)
        defer { presenter.stop() }

        let host = library.host(location: LibraryLocation(kind: .iCloudDrive))
        let response = try Sample.jsonObject(host.handle(Sample.request([
            "type": "save", "save": Sample.saveObject(Sample.save(title: "Coordinated from Chrome")), "files": ["html": "<section></section>"],
        ])))
        #expect(response["ok"] as? Bool == true)
        #expect(await SyncSupport.wait { presenter.notes.contains { $0.contains("coordinated-from-chrome") } }, "heard: \(presenter.notes)")
    }

    @Test("an error from the write itself reaches the caller unchanged")
    func diskFull() throws {
        let library = try TempLibrary()
        let url = library.root.appendingPathComponent("library.json")
        #expect(throws: LibraryError.diskFull(needed: 10, free: 1)) {
            try FileCoordination.write(url) { _ in throw LibraryError.diskFull(needed: 10, free: 1) }
        }
        #expect(throws: LibraryError.diskFull(needed: 10, free: 1)) {
            try FileCoordination.move(from: url, to: library.root.appendingPathComponent("moved.json")) { _, _ in
                throw LibraryError.diskFull(needed: 10, free: 1)
            }
        }
    }
}

// MARK: Conflicts

@Suite("Conflicts")
struct ConflictTests {
    let fm = FileManager.default

    struct Setup {
        let library: TempLibrary
        let probe: FakeCloudProbe
        let versions: FakeConflictVersions
        let store: LibraryStore
        let item: SavedItem

        var saveJSON: URL { item.folderURL.appendingPathComponent("save.json") }

        func run() -> SyncRepair.Report {
            SyncRepair(store: store, probe: probe, versions: versions).run(store.load())
        }
    }

    func setup(_ kind: LibraryLocation.Kind = .dropbox) throws -> Setup {
        let library = try TempLibrary()
        let probe = FakeCloudProbe()
        let store = library.store(location: LibraryLocation(kind: kind), probe: probe)
        let item = try #require(store.load().items.first { $0.spaceFolder == "clients" })
        return Setup(library: library, probe: probe, versions: FakeConflictVersions(), store: store, item: item)
    }

    @Test("a newer Dropbox copy becomes save.json and the older one goes to the Trash")
    func newerCopyWins() throws {
        let s = try setup()
        let now = Date()
        try SyncSupport.setDate(s.saveJSON, now.addingTimeInterval(-600))
        let copy = s.item.folderURL.appendingPathComponent("save (Studio Mac's conflicted copy 2026-11-18).json")
        try SyncSupport.saveJSON(from: s.saveJSON, changing: ["title": "Starred on the other Mac", "starred": true]).write(to: copy)
        try SyncSupport.setDate(copy, now)

        let report = s.run()
        #expect(report.promoted == 1)
        #expect(report.trashed == 1)
        #expect(try SyncSupport.title(of: s.saveJSON) == "Starred on the other Mac")
        #expect(!fm.fileExists(atPath: copy.path))
        let trashed = SyncSupport.trashNames(s.library)
        #expect(trashed.count == 1)
        let older = try #require(trashed.first)
        #expect(older.hasPrefix("save (older).json"))
        #expect(try SyncSupport.title(of: s.library.trash.appendingPathComponent(older)) == s.item.title)
        #expect(s.store.load().items.first { $0.id == s.item.id }?.title == "Starred on the other Mac")
    }

    @Test("an older iCloud copy goes to the Trash and save.json is not rewritten")
    func olderCopyLoses() throws {
        let s = try setup(.iCloudDrive)
        let kept = Date(timeIntervalSince1970: 1_794_600_000)
        try SyncSupport.setDate(s.saveJSON, kept)
        let copy = s.item.folderURL.appendingPathComponent("save 2.json")
        try SyncSupport.saveJSON(from: s.saveJSON, changing: ["title": "Older edit"]).write(to: copy)
        try SyncSupport.setDate(copy, kept.addingTimeInterval(-3600))

        let report = s.run()
        #expect(report.promoted == 0)
        #expect(report.trashed == 1)
        #expect(!fm.fileExists(atPath: copy.path))
        #expect(SyncSupport.date(s.saveJSON) == kept)
        #expect(try SyncSupport.title(of: s.saveJSON) == s.item.title)
    }

    @Test("a copy naming another save, or that does not decode, stays")
    func invalidCopiesStay() throws {
        let s = try setup()
        let other = try #require(s.store.load().items.first { $0.id != s.item.id })
        let now = Date()
        try SyncSupport.setDate(s.saveJSON, now.addingTimeInterval(-600))
        let otherID = s.item.folderURL.appendingPathComponent("save 2.json")
        try SyncSupport.saveJSON(from: s.saveJSON, changing: ["id": other.id, "title": "Not this save"]).write(to: otherID)
        let broken = s.item.folderURL.appendingPathComponent("save (1).json")
        try Data("{ broken".utf8).write(to: broken)
        for url in [otherID, broken] { try SyncSupport.setDate(url, now) }

        let report = s.run()
        #expect(report.promoted == 0)
        #expect(report.trashed == 0)
        #expect(fm.fileExists(atPath: otherID.path))
        #expect(fm.fileExists(atPath: broken.path))
        #expect(try SyncSupport.title(of: s.saveJSON) == s.item.title)
    }

    @Test("a copy not downloaded is asked for and left for the next run")
    func copyNotDownloaded() throws {
        let s = try setup()
        let copy = s.item.folderURL.appendingPathComponent("save (conflicted copy).json")
        try Data("not on this Mac yet".utf8).write(to: copy)
        s.probe.set(.notDownloaded, for: copy)

        let report = s.run()
        #expect(report.requested == 1)
        #expect(report.trashed == 0)
        #expect(s.probe.requests(for: copy) == 1)
        #expect(fm.fileExists(atPath: copy.path))
    }

    @Test("space.json and library.json follow the same rule")
    func spaceAndManifest() throws {
        let s = try setup()
        let now = Date()
        let manifest = s.store.manifestURL
        let space = s.store.spacesURL.appendingPathComponent("inspiration/space.json")
        for url in [manifest, space] { try SyncSupport.setDate(url, now.addingTimeInterval(-600)) }

        var settings = try Sample.jsonObject(Data(contentsOf: manifest))
        var capture = (settings["settings"] as? [String: Any])?["capture"] as? [String: Any] ?? [:]
        capture["motionFPS"] = 30
        var inner = settings["settings"] as? [String: Any] ?? [:]
        inner["capture"] = capture
        settings["settings"] = inner
        let manifestCopy = s.store.root.appendingPathComponent("library 2.json")
        try JSONSerialization.data(withJSONObject: settings).write(to: manifestCopy)
        let spaceCopy = space.deletingLastPathComponent().appendingPathComponent("space (1).json")
        try SyncSupport.saveJSON(from: space, changing: ["name": "Inspiration, renamed elsewhere"]).write(to: spaceCopy)
        for url in [manifestCopy, spaceCopy] { try SyncSupport.setDate(url, now) }

        let report = s.run()
        #expect(report.promoted == 2)
        #expect(report.trashed == 2)
        #expect(try JSONFiles.read(LibraryManifest.self, from: manifest).settings.capture.motionFPS == 30)
        #expect(try JSONFiles.read(SpaceInfo.self, from: space).name == "Inspiration, renamed elsewhere")
        #expect(!fm.fileExists(atPath: manifestCopy.path))
        #expect(!fm.fileExists(atPath: spaceCopy.path))
    }

    @Test("iCloud's own conflict versions: the newer one is put in place and all are resolved")
    func versions() throws {
        let s = try setup(.iCloudDrive)
        let now = Date()
        try SyncSupport.setDate(s.saveJSON, now.addingTimeInterval(-600))
        let newer = s.library.base.appendingPathComponent("version-newer.json")
        try SyncSupport.saveJSON(from: s.saveJSON, changing: ["title": "From the other Mac's version"]).write(to: newer)
        let older = s.library.base.appendingPathComponent("version-older.json")
        try SyncSupport.saveJSON(from: s.saveJSON, changing: ["title": "An older version"]).write(to: older)
        s.versions.add(newer, modified: now, for: s.saveJSON)
        s.versions.add(older, modified: now.addingTimeInterval(-3600), for: s.saveJSON)

        let report = s.run()
        #expect(report.versionsResolved == 1)
        #expect(s.versions.resolved.count == 1)
        #expect(s.versions.resolved.first?.chosen == newer)
        #expect(try SyncSupport.title(of: s.saveJSON) == "From the other Mac's version")
    }

    @Test("versions are left alone outside iCloud Drive")
    func versionsOnlyInICloud() throws {
        let s = try setup(.dropbox)
        let newer = s.library.base.appendingPathComponent("version-newer.json")
        try SyncSupport.saveJSON(from: s.saveJSON, changing: ["title": "Version"]).write(to: newer)
        s.versions.add(newer, modified: Date().addingTimeInterval(3600), for: s.saveJSON)
        #expect(s.run().versionsResolved == 0)
        #expect(s.versions.resolved.isEmpty)
    }

    @Test("the same save in two folders: one is shown, an identical copy goes to the Trash")
    func duplicates() throws {
        let s = try setup()
        let original = s.item
        let copy = s.store.spacesURL.appendingPathComponent("motion/\(original.folderURL.lastPathComponent)", isDirectory: true)
        try fm.copyItem(at: original.folderURL, to: copy)
        let now = Date()
        try SyncSupport.setDate(original.folderURL.appendingPathComponent("save.json"), now)
        try SyncSupport.setDate(copy.appendingPathComponent("save.json"), now.addingTimeInterval(-3600))

        let snapshot = s.store.load()
        #expect(snapshot.items.filter { $0.id == original.id }.count == 1)
        #expect(snapshot.items.first { $0.id == original.id }?.spaceFolder == "clients")
        #expect(snapshot.duplicates.map(\.spaceFolder) == ["motion"])

        let report = SyncRepair(store: s.store, probe: s.probe, versions: s.versions).run(snapshot)
        #expect(report.duplicatesTrashed == 1)
        #expect(!fm.fileExists(atPath: copy.path))
        #expect(fm.fileExists(atPath: original.folderURL.path))
        #expect(s.store.load().duplicates.isEmpty)
    }

    @Test("the same save in two folders with different files keeps both")
    func differentDuplicates() throws {
        let s = try setup()
        let original = s.item
        let copy = s.store.spacesURL.appendingPathComponent("motion/\(original.folderURL.lastPathComponent)", isDirectory: true)
        try fm.copyItem(at: original.folderURL, to: copy)
        try Data(Sample.png).write(to: copy.appendingPathComponent("results-extra.png"))
        try SyncSupport.setDate(copy.appendingPathComponent("save.json"), Date().addingTimeInterval(-3600))

        #expect(s.run().duplicatesTrashed == 0)
        #expect(fm.fileExists(atPath: copy.path))
        #expect(fm.fileExists(atPath: original.folderURL.path))
        #expect(s.store.load().duplicates.count == 1)
    }

    @Test("a duplicate with a file not downloaded stays")
    func duplicateNotDownloaded() throws {
        let s = try setup()
        let original = s.item
        let copy = s.store.spacesURL.appendingPathComponent("motion/\(original.folderURL.lastPathComponent)", isDirectory: true)
        try fm.copyItem(at: original.folderURL, to: copy)
        try SyncSupport.setDate(copy.appendingPathComponent("save.json"), Date().addingTimeInterval(-3600))
        s.probe.set(.notDownloaded, for: copy.appendingPathComponent("screenshot.png"))

        #expect(s.run().duplicatesTrashed == 0)
        #expect(fm.fileExists(atPath: copy.path))
    }

    @Test("nothing is repaired in a library on this Mac")
    func notSynced() throws {
        let s = try setup(.thisMac)
        let copy = s.item.folderURL.appendingPathComponent("save 2.json")
        try SyncSupport.saveJSON(from: s.saveJSON, changing: ["title": "Newer"]).write(to: copy)
        try SyncSupport.setDate(copy, Date().addingTimeInterval(3600))

        #expect(s.run() == SyncRepair.Report())
        #expect(fm.fileExists(atPath: copy.path))
        #expect(try SyncSupport.title(of: s.saveJSON) == s.item.title)
    }

    @Test("conflict copies are only the names sync services give")
    func names() throws {
        let library = try TempLibrary(copyFixture: false)
        let folder = library.root.appendingPathComponent("spaces/inspiration/2026-11-13-a-save-01M7A4EEC0M9S346Q3D25VT4F5", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let names = [
            "save.json", "save 2.json", "save (1).json", "save (Studio Mac's conflicted copy 2026-11-18).json",
            "SAVE (CONFLICTED COPY).JSON", "save.json.bak", "saved.json", "save 2.txt", "preview.png", "save-2.json",
        ]
        for name in names { try Data().write(to: folder.appendingPathComponent(name)) }
        let found = SyncRepair.conflictCopies(of: folder.appendingPathComponent("save.json")).map(\.lastPathComponent)
        #expect(Set(found) == ["save 2.json", "save (1).json", "save (Studio Mac's conflicted copy 2026-11-18).json", "SAVE (CONFLICTED COPY).JSON"])
    }
}

// MARK: Second Mac setup

@Suite("Second Mac setup")
struct SecondMacSetupTests {
    let fm = FileManager.default

    func contents(_ url: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
    }

    @Test("an empty folder on this Mac is a new library, made with Inspiration")
    func newLibrary() throws {
        let library = try TempLibrary(copyFixture: false)
        let store = library.store()
        #expect(try store.prepareForSetup() == .new)
        #expect(contents(library.root).isEmpty)
        try store.createLibrary()
        #expect(store.load().spaces.map(\.name) == ["Inspiration"])
        // Made once: a second call adds nothing.
        try store.createLibrary()
        #expect(store.load().spaces.count == 1)
    }

    @Test("a library already there, even not downloaded, is used as it is")
    func existing() throws {
        for marker in ["library.json", ".library.json.icloud", "spaces"] {
            for kind in [LibraryLocation.Kind.thisMac, .iCloudDrive, .dropbox] {
                let library = try TempLibrary(copyFixture: false)
                let url = library.root.appendingPathComponent(marker)
                if marker == "spaces" {
                    try fm.createDirectory(at: url, withIntermediateDirectories: true)
                } else {
                    try Data().write(to: url)
                }
                let before = contents(library.root)
                #expect(try library.store(location: LibraryLocation(kind: kind)).prepareForSetup() == .existing, "\(marker)")
                #expect(contents(library.root) == before, "\(marker)")
            }
        }
    }

    @Test("a synced folder missing or empty may still be on its way, and nothing is written")
    func unknown() throws {
        let library = try TempLibrary(copyFixture: false)
        let synced = LibraryLocation(kind: .iCloudDrive)
        #expect(try library.store(location: synced).prepareForSetup() == .unknown)
        #expect(contents(library.root).isEmpty)

        let missing = library.base.appendingPathComponent("Not here yet", isDirectory: true)
        let store = LibraryStore(root: missing, trasher: library.trasher, probe: AlwaysLocalProbe(), location: LibraryLocation(kind: .dropbox))
        #expect(try store.prepareForSetup() == .unknown)
        #expect(!fm.fileExists(atPath: missing.path))
    }
}

// MARK: Watcher

@Suite("Watcher")
struct SyncWatcherTests {
    @Test("Dropbox's own folders, Finder's icon file and the old cache are ignored")
    func ignored() {
        for path in [
            "/L/.creativevault/derived/a.json", "/L/.creativevault",
            "/L/.dropbox.cache/2026-11-18/x", "/L/.dropbox.cache", "/L/.dropbox/cache",
            "/L/spaces/inspiration/Icon\r", "/L/spaces/.DS_Store",
        ] {
            #expect(FolderWatcher.isIgnored(path), "\(path)")
        }
        for path in [
            "/L/spaces/inspiration/2026-11-13-a-01M7A4EEC0M9S346Q3D25VT4F5/save.json",
            "/L/library.json", "/L/spaces/inspiration/Icons", "/L/spaces/dropbox-notes",
        ] {
            #expect(!FolderWatcher.isIgnored(path), "\(path)")
        }
    }

    @Test("changes in .dropbox.cache and to Icon are never reported", .timeLimit(.minutes(1)))
    func liveIgnored() async throws {
        let library = try TempLibrary()
        let watcher = FolderWatcher(url: library.root, latency: 0.1)
        let changes = AsyncStream<[String]>.makeStream()
        watcher.start { paths in changes.continuation.yield(paths) }
        defer { watcher.stop() }

        try await Task.sleep(for: .milliseconds(400))
        let cache = library.root.appendingPathComponent(".dropbox.cache", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: cache.appendingPathComponent("block"))
        try Data().write(to: library.root.appendingPathComponent("spaces/inspiration/Icon\r"))
        try library.store().write(Sample.save(title: "After the noise"))

        var seen: [String] = []
        for await batch in changes.stream {
            seen += batch
            if seen.contains(where: { $0.contains("after-the-noise") }) { break }
        }
        #expect(!seen.contains { $0.contains("/.dropbox.cache") })
        #expect(!seen.contains { $0.hasSuffix("/Icon\r") })
    }
}
