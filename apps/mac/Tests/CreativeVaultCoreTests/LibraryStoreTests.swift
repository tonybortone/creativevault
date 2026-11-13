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
        #expect(KindFilter.sections.matches(.page))
        #expect(!KindFilter.colours.matches(.font))
    }

    @Test("prepare creates library.json, spaces and the cache folder")
    func prepareCreatesStructure() throws {
        let library = try TempLibrary(copyFixture: false)
        let store = library.store()
        try store.prepare()
        let fm = FileManager.default
        #expect(fm.fileExists(atPath: library.root.appendingPathComponent("library.json").path))
        #expect(fm.fileExists(atPath: library.root.appendingPathComponent("spaces").path))
        #expect(fm.fileExists(atPath: library.root.appendingPathComponent(".creativevault").path))
        #expect(store.loadManifest().version == 1)
        #expect(store.loadManifest().settings.storageLimitGB == 2)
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
        let text = library.base.appendingPathComponent("notes.txt")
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
        #expect(store.diskUsage() > 0)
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
