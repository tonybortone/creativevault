import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("LibraryStore")
struct LibraryStoreTests {
    @Test("reads the sample library: spaces, folders and saves")
    func readsSampleLibrary() throws {
        let library = try TempLibrary()
        let snapshot = library.store().load()

        #expect(snapshot.problems.isEmpty)
        #expect(snapshot.items.count == 13)
        #expect(snapshot.spaces.map(\.folder) == ["inspiration", "brand-designcheer", "clients", "motion", "type-studies"])
        #expect(snapshot.spaces.map(\.name) == ["Inspiration", "Brand, DesignCheer", "Clients", "Motion", "Type studies"])
        #expect(snapshot.space("brand-designcheer")?.colour == .pink)

        let inspiration = try #require(snapshot.space("inspiration"))
        #expect(inspiration.saveCount == 5)
        #expect(inspiration.folders == [SpaceFolder(name: "heroes", saveCount: 1)])

        let nav = try #require(snapshot.items.first { $0.title == "Floating nav" })
        #expect(nav.spaceFolder == "inspiration")
        #expect(nav.subfolder == "heroes")
        #expect(nav.libraryPath.hasPrefix("spaces/inspiration/heroes/2026-11-13-floating-nav-"))

        // Newest first.
        #expect(snapshot.items.map(\.createdAt) == snapshot.items.map(\.createdAt).sorted(by: >))
    }

    @Test("filters: starred, content, website and space counts")
    func filters() throws {
        let snapshot = try TempLibrary().store().load()
        let now = ISODate.parse("2026-11-13T12:00:00.000Z")!
        #expect(snapshot.count(.starred, now: now) == 2)
        #expect(snapshot.count(.content, now: now) == 3)
        #expect(snapshot.count(.website("vercel.com"), now: now) == 2)
        #expect(snapshot.count(.space("motion"), now: now) == 3)
        #expect(snapshot.count(.folder(space: "inspiration", name: "heroes"), now: now) == 1)
        #expect(snapshot.count(.recent, now: now) == 11)
        let linear = try #require(snapshot.websites.first { $0.domain == "linear.app" })
        #expect(linear.saveCount == 2)
        #expect(linear.faviconURL != nil)
        #expect(!KindFilter.sections.matches(.page))
        #expect(KindFilter.pages.matches(.page))
        #expect(KindFilter.links.matches(.link))
        #expect(KindFilter.shown(counts: [.all: 3, .fonts: 3], chosen: .all) == [.all, .fonts])
        #expect(KindFilter.shown(counts: [.all: 3, .fonts: 3], chosen: .icons) == [.all, .icons, .fonts])
        #expect(!KindFilter.colours.matches(.font))
    }

    @Test("prepare creates library.json and spaces, and never a cache folder in the library")
    func prepareCreatesStructure() throws {
        let library = try TempLibrary(copyFixture: false)
        let store = library.store()
        try store.prepare()
        let fm = FileManager.default
        #expect(fm.fileExists(atPath: library.root.appendingPathComponent("library.json").path))
        #expect(fm.fileExists(atPath: library.root.appendingPathComponent("spaces").path))
        #expect(!fm.fileExists(atPath: library.root.appendingPathComponent(".creativevault").path))
        #expect(store.loadManifest().version == 1)
        #expect(store.loadManifest().settings == LibrarySettings())
    }

    @Test("writes a save exactly as the spec lays it out")
    func writesSave() throws {
        let library = try TempLibrary()
        let store = library.store()
        let files = SaveFilesPayload(
            preview: FileBlob(data: Sample.png, fileExtension: "webp"),
            screenshot: FileBlob(data: Sample.png, fileExtension: "png"),
            html: "<section class=\"hero\"></section>",
            css: ".hero { color: #0A0A0A; }",
            favicon: FileBlob(data: Sample.png, fileExtension: "png")
        )
        let item = try store.write(Sample.save(title: "Linear hero, again"), files: files)

        let name = item.folderURL.lastPathComponent
        #expect(name.hasPrefix(FolderNames.saveFolder(title: "Linear hero, again", id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V", date: Sample.date)))
        #expect(item.folderURL.deletingLastPathComponent().lastPathComponent == "inspiration")
        for file in ["save.json", "preview.webp", "screenshot.png", "favicon.png", "code/index.html", "code/styles.css"] {
            #expect(FileManager.default.fileExists(atPath: item.folderURL.appendingPathComponent(file).path), "missing \(file)")
        }
        let written = try JSONFiles.read(Save.self, from: item.folderURL.appendingPathComponent("save.json"))
        #expect(written.files?.preview == "preview.webp")
        #expect(written.files?.screenshot == "screenshot.png")
        #expect(written.files?.html == "code/index.html")
        #expect(written.files?.css == "code/styles.css")
        #expect(written.source.favicon == "favicon.png")
        #expect(written.id == "01JD8Y3ZQK7V4W2N6P8R0S1T2V")

        // Nothing left in the staging folder, and the new save is read back.
        let staging = library.root.appendingPathComponent(".creativevault/tmp")
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: staging.path)) ?? []).isEmpty)
        #expect(store.load().items.count == 14)
    }

    @Test("refuses a save for a space that does not exist")
    func refusesMissingSpace() throws {
        let store = try TempLibrary().store()
        #expect(throws: LibraryError.spaceNotFound("nowhere")) {
            try store.write(Sample.save(space: "nowhere"))
        }
    }

    @Test("refuses a save that breaks the schema")
    func refusesInvalidSave() throws {
        let store = try TempLibrary().store()
        #expect(throws: SaveValidationError.badColour("red")) {
            try store.write(Sample.save(colours: [.init(hex: "red")]))
        }
        #expect(throws: SaveValidationError.titleTooLong) {
            try store.write(Sample.save(title: String(repeating: "a", count: 201)))
        }
    }

    @Test("stars, moves, duplicates and trashes saves")
    func editsSaves() throws {
        let library = try TempLibrary()
        let store = library.store()
        var item = try #require(store.load().items.first { $0.title == "Dusk poster" })

        item = try store.update(item, with: { var save = item.save; save.starred = false; save.note = "Use for the poster"; return save }())
        let reread = try #require(store.load().item(id: item.id))
        #expect(reread.save.starred == false)
        #expect(reread.save.note == "Use for the poster")

        let moved = try store.move(item, toSpace: "clients")
        #expect(moved.spaceFolder == "clients")
        #expect(moved.save.space == "clients")
        #expect(store.load().item(id: item.id)?.spaceFolder == "clients")
        #expect(try JSONFiles.read(Save.self, from: moved.folderURL.appendingPathComponent("save.json")).space == "clients")

        let copy = try store.duplicate(moved, now: Sample.date)
        #expect(copy.id != moved.id)
        #expect(copy.title == "Dusk poster copy")
        #expect(FileManager.default.fileExists(atPath: copy.folderURL.appendingPathComponent("preview.png").path))

        let trashed = try #require(try store.trash(copy))
        #expect(trashed.path.hasPrefix(library.trash.path))
        #expect(!FileManager.default.fileExists(atPath: copy.folderURL.path))
        #expect(store.load().item(id: copy.id) == nil)
    }

    @Test("creates spaces with safe folder names")
    func createsSpaces() throws {
        let store = try TempLibrary().store()
        let space = try store.createSpace(name: "  Client Work: Q4 / 2026!  ", now: Sample.date)
        #expect(space.folder == "client-work-q4-2026")
        #expect(space.name == "Client Work: Q4 / 2026!")
        #expect(store.spaceExists("client-work-q4-2026"))
        #expect(try JSONFiles.read(SpaceInfo.self, from: space.url.appendingPathComponent("space.json")).name == space.name)
        #expect(throws: LibraryError.spaceExists("inspiration")) { try store.createSpace(name: "inspiration") }
        #expect(throws: LibraryError.invalidName(" ")) { try store.createSpace(name: " ") }
        #expect(!store.spaceExists("../outside"))
    }

    @Test("moves a space to the Trash")
    func trashesSpace() throws {
        let library = try TempLibrary()
        let store = library.store()
        try store.trashSpace("clients")
        #expect(store.load().space("clients") == nil)
        #expect(store.load().items.count == 12)
    }

    @Test("reports a save.json it can't read instead of failing")
    func reportsProblems() throws {
        let library = try TempLibrary()
        let broken = library.root.appendingPathComponent("spaces/motion/2026-11-01-broken-0000")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        try Data("{ \"title\": \"no id\" }".utf8).write(to: broken.appendingPathComponent("save.json"))
        let snapshot = library.store().load()
        #expect(snapshot.items.count == 13)
        #expect(snapshot.problems.count == 1)
        #expect(snapshot.problems.first?.url.lastPathComponent == "2026-11-01-broken-0000")
    }

    @Test("imports dropped images and skips other files")
    func importsFiles() throws {
        let library = try TempLibrary()
        let png = library.base.appendingPathComponent("hero_shot.png")
        // A text file is a prompt now; a file of no kind the app knows is still skipped.
        let text = library.base.appendingPathComponent("notes.pages")
        try Sample.png.write(to: png)
        try Data("hello".utf8).write(to: text)
        let result = try library.store().importFiles([png, text], into: "inspiration", now: Sample.date)
        #expect(result.saved.count == 1)
        #expect(result.skipped == [text])
        let save = try #require(result.saved.first?.save)
        #expect(save.kind == .image)
        #expect(save.title == "Hero shot")
        #expect(save.source.domain == LibraryStore.localDomain)
        #expect(save.files?.screenshot == "screenshot.png")
    }

    @Test("reads text with a size limit and never follows paths out of the save")
    func readsSafely() throws {
        let library = try TempLibrary()
        let store = library.store()
        let hero = try #require(store.load().items.first { $0.title == "Linear hero" })
        let html = try #require(store.readText(hero.htmlURL, limit: 20))
        #expect(html.utf8.count == 20)
        #expect(hero.fileURL("../../../library.json") == nil)
        #expect(hero.fileURL("/etc/hosts") == nil)
        let usage = store.usage()
        #expect(usage.localBytes > 0 && usage.totalBytes > 0)
        #expect(usage.saves == store.load().items.count && usage.savesOnThisMac == usage.saves)
    }
}

@Suite("Folder watching")
struct FolderWatcherTests {
    @Test("reports a save written by someone else", .timeLimit(.minutes(1)))
    func reportsChanges() async throws {
        let library = try TempLibrary()
        let watcher = FolderWatcher(url: library.root, latency: 0.1)
        let changes = AsyncStream<[String]>.makeStream()
        watcher.start { paths in changes.continuation.yield(paths) }
        defer { watcher.stop() }

        // Give FSEvents a moment to start, then write like the messaging host would.
        try await Task.sleep(for: .milliseconds(400))
        let other = LibraryStore(root: library.root, trasher: library.trasher)
        try other.write(Sample.save(title: "Written elsewhere"))

        var seen: [String] = []
        for await batch in changes.stream {
            seen += batch
            if seen.contains(where: { $0.contains("written-elsewhere") }) { break }
        }
        #expect(seen.contains { $0.contains("/spaces/inspiration/") })
        #expect(!seen.contains { $0.contains("/.creativevault/") })
    }
}

/// X4: a save from a newer app or extension keeps what this app does not know.
@Suite("Unknown fields")
struct UnknownFieldsTests {
    static let newerSave = """
    {
      "schemaVersion": 1,
      "id": "01JD8Y3ZQK7V4W2N6P8R0S9ZZZ",
      "kind": "sticker",
      "title": "From a newer app",
      "source": { "url": "https://example.com", "domain": "example.com", "capturedBy": "v2" },
      "space": "inspiration",
      "createdAt": "2026-11-13T10:00:00.000Z",
      "colours": [{ "hex": "#112233", "contrast": 7.5 }],
      "motion": { "duration": 300, "spring": { "stiffness": 300, "damping": 30 } },
      "futureField": true,
      "tags": ["a", "b"],
      "updatedAt": "2026-11-14T10:00:00.000Z"
    }
    """

    func object(at folder: URL) throws -> [String: Any] {
        try Sample.jsonObject(Data(contentsOf: folder.appendingPathComponent("save.json")))
    }

    func checkExtras(_ json: [String: Any]) {
        #expect(json["kind"] as? String == "sticker")
        #expect(json["futureField"] as? Bool == true)
        #expect(json["tags"] as? [String] == ["a", "b"])
        #expect(json["updatedAt"] as? String == "2026-11-14T10:00:00.000Z")
        #expect((json["source"] as? [String: Any])?["capturedBy"] as? String == "v2")
        #expect(((json["colours"] as? [[String: Any]])?.first)?["contrast"] as? Double == 7.5)
        let spring = (json["motion"] as? [String: Any])?["spring"] as? [String: Any]
        #expect(spring?["stiffness"] as? Int == 300)
    }

    @Test("update, move and duplicate keep unknown fields, and an unknown kind loads as a plain save")
    func roundTrip() throws {
        let library = try TempLibrary()
        let folder = library.root.appendingPathComponent("spaces/inspiration/2026-11-13-from-a-newer-app-01JD8Y3ZQK7V4W2N6P8R0S9ZZZ", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(Self.newerSave.utf8).write(to: folder.appendingPathComponent("save.json"))

        let store = library.store()
        let snapshot = store.load()
        #expect(snapshot.problems.isEmpty)
        let item = try #require(snapshot.item(id: "01JD8Y3ZQK7V4W2N6P8R0S9ZZZ"))
        #expect(item.kind == .unknown("sticker"))
        #expect(item.kind.displayName == "Save")
        #expect(KindFilter.all.matches(item.kind))
        #expect(!KindFilter.sections.matches(item.kind))

        var starred = item.save
        starred.starred = true
        starred.title = "Renamed"
        let updated = try store.update(item, with: starred)
        let afterUpdate = try object(at: updated.folderURL)
        checkExtras(afterUpdate)
        #expect(afterUpdate["starred"] as? Bool == true)
        #expect(afterUpdate["title"] as? String == "Renamed")

        let moved = try store.move(updated, toSpace: "clients")
        checkExtras(try object(at: moved.folderURL))

        let copy = try store.duplicate(moved)
        let copied = try object(at: copy.folderURL)
        checkExtras(copied)
        #expect(copied["id"] as? String != "01JD8Y3ZQK7V4W2N6P8R0S9ZZZ")
    }

    @Test("the host keeps unknown fields and kinds it receives")
    func hostKeepsExtras() throws {
        let library = try TempLibrary()
        var incoming = try Sample.jsonObject(Data(Self.newerSave.utf8))
        incoming["id"] = "01JD8Y3ZQK7V4W2N6P8R0S9YYY"
        let reply = try Sample.jsonObject(library.host().handle(Sample.request(["type": "save", "save": incoming])))
        #expect(reply["ok"] as? Bool == true, "\(reply)")
        let path = try #require(reply["path"] as? String)
        checkExtras(try object(at: library.root.appendingPathComponent(path)))
    }

    @Test("JSON values survive a round trip")
    func jsonValue() throws {
        let text = #"{"a":null,"b":true,"c":12,"d":1.5,"e":"x","f":[1,"y"],"g":{"h":false}}"#
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        let again = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
        #expect(value == again)
        guard case .object(let fields) = value else { Issue.record("not an object"); return }
        #expect(fields["c"] == .int(12))
        #expect(fields["d"] == .double(1.5))
        #expect(fields["b"] == .bool(true))
    }
}

/// M3, M4, M6: every way the app adds a save is checked and counted like a save from Chrome.
@Suite("Counted writes")
struct CountedWritesTests {
    /// Reads fine, refuses to store the new count.
    struct FailingVault: LicenceVault {
        struct Refused: Error {}
        func read() throws -> Data? { nil }
        func write(_ data: Data) throws { throw Refused() }
    }

    func ids(_ store: LibraryStore) -> [String] { store.load().items.map(\.id) }

    @Test("a duplicate counts one save, and is refused after the trial with nothing written")
    func duplicateCounts() throws {
        let library = try TempLibrary()
        let store = library.store()
        let writes = CountedWrites(store: store, licence: library.licence)
        let original = try #require(store.load().items.first)
        let copy = try writes.duplicate(original)
        #expect(copy.id != original.id)
        #expect(library.licence.load().savesMade == 1)
        #expect(store.load().items.filter { $0.id == original.id }.count == 1)

        for _ in 0..<19 { try library.licence.recordSave() }
        let before = store.load().items.count
        #expect(throws: LicenceError.trialEnded) { try writes.duplicate(original) }
        #expect(store.load().items.count == before)
    }

    @Test("an import that reads nothing counts nothing")
    func unreadableImport() throws {
        let library = try TempLibrary()
        let file = library.base.appendingPathComponent("locked.png")
        try Sample.png.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        let writes = CountedWrites(store: library.store(), licence: library.licence)
        #expect(try writes.importFile(file, into: "inspiration") == nil)
        #expect(try writes.importFile(library.base.appendingPathComponent("notes.txt"), into: "inspiration") == nil)
        #expect(library.licence.load().savesMade == 0)

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        #expect(try writes.importFile(file, into: "inspiration") != nil)
        #expect(library.licence.load().savesMade == 1)
    }

    @Test("a save whose count cannot be stored goes to the Trash again")
    func undoWhenCountFails() throws {
        let library = try TempLibrary()
        let store = library.store()
        let licence = LicenceStore(vault: FailingVault(), lockURL: library.support.appendingPathComponent("licence.lock"))
        let writes = CountedWrites(store: store, licence: licence)
        let before = Set(ids(store))
        var save = Sample.save(title: "Not counted")
        save.id = "01JD8Y3ZQK7V4W2N6P8R0S1UUU"
        #expect(throws: FailingVault.Refused.self) { try writes.write(save) }
        #expect(throws: FailingVault.Refused.self) { try writes.duplicate(try #require(store.load().items.first)) }
        #expect(Set(ids(store)) == before)

        let host = NativeHost(environment: HostEnvironment(
            libraryURL: { library.root }, licence: licence,
            extensionStatusURL: library.support.appendingPathComponent("extension.json"), trasher: library.trasher
        ))
        let reply = try Sample.jsonObject(host.handle(Sample.request(["type": "save", "save": Sample.saveObject(save)])))
        #expect((reply["error"] as? [String: Any])?["code"] as? String == "write_failed")
        #expect(Set(ids(store)) == before)
    }
}

/// M1, M2, M5, M7, M8.
@Suite("Library hygiene")
struct LibraryHygieneTests {
    let fm = FileManager.default

    @Test("a save folder without its save.json yet is a pending save, not a folder")
    func pendingSave() throws {
        let library = try TempLibrary()
        let space = library.root.appendingPathComponent("spaces/inspiration", isDirectory: true)
        try fm.createDirectory(at: space.appendingPathComponent("2026-11-13-linear-hero-01M7BTZCM2RCTG20EMRN4N5DDW"), withIntermediateDirectories: true)
        let evicted = space.appendingPathComponent("my-moodboard", isDirectory: true)
        try fm.createDirectory(at: evicted, withIntermediateDirectories: true)
        try Data().write(to: evicted.appendingPathComponent(".save.json.icloud"))
        let before = try TempLibrary().store().load().space("inspiration")?.folders.map(\.name)

        let snapshot = library.store().load()
        #expect(snapshot.pending.count == 2)
        #expect(snapshot.pending(in: .space("inspiration")).count == 2)
        #expect(snapshot.pending(in: .space("clients")).isEmpty)
        #expect(snapshot.space("inspiration")?.folders.map(\.name) == before)
    }

    @Test("code is read again only for saves whose files changed")
    func codeCache() throws {
        let library = try TempLibrary()
        let store = library.store()
        let cache = CodeTextCache()
        let withCode = store.load().items.filter { $0.htmlURL != nil || $0.cssURL != nil }
        #expect(!withCode.isEmpty)
        _ = SearchIndex(snapshot: store.load()) { cache.text(for: $0, store: store) }
        let first = cache.reads
        _ = SearchIndex(snapshot: store.load()) { cache.text(for: $0, store: store) }
        #expect(cache.reads == first)

        let item = try #require(withCode.first { $0.htmlURL != nil })
        let html = try #require(item.htmlURL)
        try Data("<p>changed words here</p>".utf8).write(to: html)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: html.path)
        #expect(cache.text(for: item, store: store).contains("changed words here"))
        #expect(cache.reads == first + 1)
    }

    @Test("a symbolic link cannot make a save read outside its folder, and linked folders are ignored")
    func symlinks() throws {
        let library = try TempLibrary()
        let store = library.store()
        let secret = library.base.appendingPathComponent("secret.txt")
        try Data("private".utf8).write(to: secret)
        let item = try store.write(Sample.save(title: "Linked"), files: SaveFilesPayload(html: "<p></p>"))
        let html = item.folderURL.appendingPathComponent("code/index.html")
        try fm.removeItem(at: html)
        try fm.createSymbolicLink(at: html, withDestinationURL: secret)
        #expect(item.htmlURL == nil)
        #expect(item.fileURL("code/index.html") == nil)

        let outside = library.base.appendingPathComponent("Elsewhere", isDirectory: true)
        try fm.copyItem(at: item.folderURL, to: outside)
        try fm.createSymbolicLink(at: library.root.appendingPathComponent("spaces/linked"), withDestinationURL: library.root.appendingPathComponent("spaces/clients"))
        #expect(store.load().space("linked") == nil)
    }

    @Test("saves are staged outside the library, and old staging folders are removed")
    func staging() throws {
        let library = try TempLibrary()
        let store = library.store()
        try store.write(Sample.save(title: "Staged elsewhere"), files: SaveFilesPayload(html: "<p></p>"))
        try store.duplicate(try #require(store.load().items.first))
        let tmp = store.stagingFallbackURL
        #expect(((try? fm.contentsOfDirectory(atPath: tmp.path)) ?? []).isEmpty)

        // A synced library stages the same way, and never makes a cache folder in the library.
        let synced = library.store(location: LibraryLocation(kind: .iCloudDrive))
        try synced.write(Sample.save(title: "Staged for iCloud"), files: SaveFilesPayload(html: "<p></p>"))
        try synced.duplicate(try #require(synced.load().items.first))
        #expect(!fm.fileExists(atPath: synced.legacyCacheURL.path))

        let old = tmp.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fresh = tmp.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let notOurs = tmp.appendingPathComponent("notes", isDirectory: true)
        for folder in [old, fresh, notOurs] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        for folder in [old, notOurs] { try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-2 * 24 * 3600)], ofItemAtPath: folder.path) }
        try store.prepare()
        #expect(!fm.fileExists(atPath: old.path))
        #expect(fm.fileExists(atPath: fresh.path))
        #expect(fm.fileExists(atPath: notOurs.path))
    }

    @Test("imports keep only the file name, copy the file, and refuse files over the limit")
    func imports() throws {
        let library = try TempLibrary()
        let store = library.store()
        let folder = library.base.appendingPathComponent("Users/someone/Desktop", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("hero shot.png")
        try Sample.png.write(to: file)
        let result = try store.importFiles([file], into: "inspiration")
        let item = try #require(result.saved.first)
        #expect(item.save.source.url == "file:hero%20shot.png")
        #expect(item.save.source.domain == "This Mac")
        #expect(!item.save.source.url.contains("someone"))
        #expect(try Data(contentsOf: try #require(item.screenshotURL)) == Sample.png)

        let big = folder.appendingPathComponent("huge.mov")
        #expect(fm.createFile(atPath: big.path, contents: nil))
        let handle = try FileHandle(forWritingTo: big)
        try handle.truncate(atOffset: UInt64(LibraryStore.maxImportBytes + 1))
        try handle.close()
        #expect(throws: LibraryError.fileTooBig("huge.mov")) { try store.importFiles([big], into: "inspiration") }
    }
}

@Suite("Pending saves")
struct PendingSaveTests {
    @Test("title and date come from the folder name and its id")
    func parse() throws {
        let id = ULID.make(date: Date(timeIntervalSince1970: 1_794_600_000))
        let save = PendingSave(folderURL: URL(fileURLWithPath: "/l/spaces/inspiration/2026-11-14-linear-hero-\(id)"), spaceFolder: "inspiration")
        #expect(save.title == "Linear hero")
        #expect(abs(save.createdAt.timeIntervalSince1970 - 1_794_600_000) < 1)
        let second = PendingSave(folderURL: URL(fileURLWithPath: "/l/2026-11-14-linear-hero-\(id)-2"), spaceFolder: "inspiration")
        #expect(second.title == "Linear hero")
        let plain = PendingSave(folderURL: URL(fileURLWithPath: "/l/my-moodboard"), spaceFolder: "inspiration", fallbackDate: Sample.date)
        #expect(plain.title == "My moodboard")
        #expect(plain.createdAt == Sample.date)
        #expect(ULID.date(of: "not an id") == nil)
    }
}


/// Security audit finding 1: a library with symbolic links must never reach outside itself.
@Suite("Symbolic links in a library")
struct LibrarySymlinkTests {
    let fm = FileManager.default

    /// A folder outside the library with old files that must survive.
    func outsideFolder(_ library: TempLibrary) throws -> URL {
        let outside = library.base.appendingPathComponent("Documents", isDirectory: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        let uuidFolder = outside.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: uuidFolder, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: outside.appendingPathComponent("thesis.txt"))
        for url in [uuidFolder, outside.appendingPathComponent("thesis.txt")] {
            try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-30 * 24 * 3600)], ofItemAtPath: url.path)
        }
        return outside
    }

    @Test("a linked .creativevault/tmp is never cleaned, nothing outside is deleted")
    func linkedTmp() throws {
        let library = try TempLibrary()
        let outside = try outsideFolder(library)
        let store = library.store()
        try store.prepare()
        try fm.createDirectory(at: store.legacyCacheURL, withIntermediateDirectories: true)
        try? fm.removeItem(at: store.stagingFallbackURL)
        try fm.createSymbolicLink(at: store.stagingFallbackURL, withDestinationURL: outside)
        try store.prepare()
        let host = library.host()
        _ = host.handle(try Sample.request(["type": "listSpaces"]))
        #expect(try fm.contentsOfDirectory(atPath: outside.path).count == 2)

        // The same when the whole .creativevault folder is a link.
        try fm.removeItem(at: store.legacyCacheURL)
        try fm.createSymbolicLink(at: store.legacyCacheURL, withDestinationURL: outside)
        try fm.createDirectory(at: outside.appendingPathComponent("tmp"), withIntermediateDirectories: true)
        try store.prepare()
        #expect(try fm.contentsOfDirectory(atPath: outside.path).count == 3)
    }

    @Test("a linked space is not a space: saves are refused and nothing is written outside")
    func linkedSpace() throws {
        let library = try TempLibrary()
        let outside = try outsideFolder(library)
        try fm.createSymbolicLink(at: library.root.appendingPathComponent("spaces/elsewhere"), withDestinationURL: outside)
        let store = library.store()
        #expect(!store.spaceExists("elsewhere"))
        #expect(store.load().space("elsewhere") == nil)
        #expect(throws: LibraryError.spaceNotFound("elsewhere")) { try store.write(Sample.save(space: "elsewhere")) }
        let reply = try Sample.jsonObject(library.host().handle(Sample.request(["type": "save", "save": Sample.saveObject(Sample.save(space: "elsewhere"))])))
        #expect((reply["error"] as? [String: Any])?["code"] as? String == "no_space")
        #expect(try fm.contentsOfDirectory(atPath: outside.path).count == 2)
        #expect(library.licence.load().savesMade == 0)
    }

    @Test("a linked spaces folder is not read or written")
    func linkedSpacesFolder() throws {
        let library = try TempLibrary()
        let outside = library.base.appendingPathComponent("Elsewhere", isDirectory: true)
        try fm.moveItem(at: library.root.appendingPathComponent("spaces"), to: outside)
        try fm.createSymbolicLink(at: library.root.appendingPathComponent("spaces"), withDestinationURL: outside)
        let store = library.store()
        #expect(store.load().spaces.isEmpty)
        #expect(!store.spaceExists("inspiration"))
        #expect(throws: LibraryError.spaceNotFound("inspiration")) { try store.write(Sample.save(title: "Sent away")) }
    }
}
