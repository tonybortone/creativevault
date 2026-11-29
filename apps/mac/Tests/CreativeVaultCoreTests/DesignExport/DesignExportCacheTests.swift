import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("The cache of design exports")
struct DesignExportCacheTests {
    /// A section with code in its own temporary folder, and a cache in another.
    private func section(title: String = "Northwind hero") throws -> (item: SavedItem, cache: DesignExportCache) {
        let folder = try DesignFixtures.tempFolder()
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("code"), withIntermediateDirectories: true)
        try "<section class=\"hero\"><h1>Northwind</h1></section>".write(to: folder.appendingPathComponent("code/index.html"), atomically: true, encoding: .utf8)
        try "body { margin: 0 }".write(to: folder.appendingPathComponent("code/styles.css"), atomically: true, encoding: .utf8)
        let item = DesignFixtures.save(kind: .section, folder: folder, files: Save.Files(html: "code/index.html", css: "code/styles.css"), title: title)
        return (item, DesignExportCache(support: try DesignFixtures.tempFolder()))
    }

    private func names(_ dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }

    private func date(_ url: URL) -> Date? {
        try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }

    @Test("a stored entry is found again, with its drag file named after the save")
    func storeAndRead() throws {
        let (item, cache) = try section()
        #expect(cache.entry(for: item) == nil)
        let stored = try cache.store(.init(drag: .svg("<svg xmlns=\"http://www.w3.org/2000/svg\"/>"), webflow: "{}", truncated: true, placeholders: 2), for: item)
        #expect(stored.dragFile.lastPathComponent == "Northwind hero.svg")
        let entry = try #require(cache.entry(for: item))
        #expect(entry.manifest == stored.manifest)
        #expect(entry.manifest.source == .layers && entry.manifest.truncated && entry.manifest.placeholders == 2)
        #expect(entry.figmaSVG() == "<svg xmlns=\"http://www.w3.org/2000/svg\"/>")
        #expect(entry.webflowJSON() == "{}")
        #expect(cache.readyDragFile(for: item) == entry.dragFile)
        // The folder holds the drag file, the Webflow copy and the manifest, and no temporary file.
        #expect(names(entry.dragFile.deletingLastPathComponent()) == ["Northwind hero.svg", "manifest.json", "webflow.json"])
    }

    @Test("the fingerprint changes with a file's date, and a stale entry is never used")
    func stale() throws {
        let (item, cache) = try section()
        let before = try #require(DesignExportCache.fingerprint(item))
        try cache.store(.init(drag: .svg("<svg/>")), for: item)
        #expect(cache.readyDragFile(for: item) != nil)
        let html = try #require(item.htmlURL)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: html.path)
        #expect(DesignExportCache.fingerprint(item) != before)
        #expect(cache.entry(for: item) == nil)
        #expect(cache.readyDragFile(for: item) == nil)

        // A new title is stale too, and the next write drops the file of the old one.
        try cache.store(.init(drag: .svg("<svg/>")), for: item)
        var renamed = item.save
        renamed.title = "Northwind hero, wide"
        let wide = SavedItem(save: renamed, folderURL: item.folderURL, spaceFolder: item.spaceFolder)
        #expect(cache.entry(for: wide) == nil)
        let entry = try cache.store(.init(drag: .svg("<svg/>")), for: wide)
        #expect(names(entry.dragFile.deletingLastPathComponent()) == ["Northwind hero, wide.svg", "manifest.json"])
        // A manifest from another generator is stale.
        let manifestURL = entry.dragFile.deletingLastPathComponent().appendingPathComponent("manifest.json")
        let text = try String(contentsOf: manifestURL, encoding: .utf8).replacingOccurrences(of: "\"generator\":\(DesignExportCache.generator)", with: "\"generator\":0")
        try text.write(to: manifestURL, atomically: true, encoding: .utf8)
        #expect(cache.entry(for: wide) == nil)
    }

    @Test("a colours save's fingerprint follows its colours")
    func coloursFingerprint() throws {
        let folder = try DesignFixtures.tempFolder()
        var save = DesignFixtures.save(kind: .colours, folder: folder, files: Save.Files()).save
        save.colours = [Save.Colour(name: "Ink", hex: "#0A0A0A")]
        let first = DesignExportCache.fingerprint(SavedItem(save: save, folderURL: folder, spaceFolder: "inspiration"))
        save.colours = [Save.Colour(name: "Ink", hex: "#111111")]
        #expect(DesignExportCache.fingerprint(SavedItem(save: save, folderURL: folder, spaceFolder: "inspiration")) != first)
    }

    @Test("readyDragFile writes nothing but the folder's date")
    func readOnly() throws {
        let (item, cache) = try section()
        let entry = try cache.store(.init(drag: .svg("<svg/>"), webflow: "{}"), for: item)
        let dir = entry.dragFile.deletingLastPathComponent()
        let old = Date(timeIntervalSinceNow: -86_400)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: dir.path)
        let files = names(dir).map { name in
            (name, (try? Data(contentsOf: dir.appendingPathComponent(name))) ?? Data(), date(dir.appendingPathComponent(name)))
        }
        #expect(cache.readyDragFile(for: item) == entry.dragFile)
        let after = names(dir).map { name in
            (name, (try? Data(contentsOf: dir.appendingPathComponent(name))) ?? Data(), date(dir.appendingPathComponent(name)))
        }
        #expect(files.map(\.0) == after.map(\.0))
        #expect(files.map(\.1) == after.map(\.1))
        #expect(files.map(\.2) == after.map(\.2))
        #expect((date(dir) ?? old) > old.addingTimeInterval(60))
        // Nothing for a save that was never made, and nothing is created for it.
        let (other, otherCache) = try section()
        #expect(otherCache.readyDragFile(for: other) == nil)
        #expect(!FileManager.default.fileExists(atPath: otherCache.folder.path))
    }

    @Test("prune keeps the folders used last, within the byte cap, and always the one used last")
    func prune() throws {
        let support = try DesignFixtures.tempFolder()
        let cache = DesignExportCache(support: support, keep: 60, maxBytes: 1_000_000)
        let fm = FileManager.default
        func make(_ name: String, bytes: Int, age: TimeInterval) throws {
            let dir = cache.folder.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(count: bytes).write(to: dir.appendingPathComponent("Layers.svg"))
            try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: dir.path)
        }
        for index in 0..<65 { try make("save\(index)", bytes: 10, age: Double(index) * 10 + 100) }
        cache.prune()
        let left = names(cache.folder)
        #expect(left.count == 60)
        #expect(left.contains("save0") && left.contains("save59") && !left.contains("save60") && !left.contains("save64"))

        // The byte cap: a large folder used last stays, the older ones over the cap go.
        try make("big", bytes: 1_500_000, age: 1)
        cache.prune()
        #expect(names(cache.folder) == ["big"])
        // The folder named to keep stays as well.
        try make("old", bytes: 10, age: 5000)
        cache.prune(keeping: "old")
        #expect(names(cache.folder) == ["big", "old"])
    }

    @Test("remove takes away one save's folder")
    func remove() throws {
        let (item, cache) = try section()
        let entry = try cache.store(.init(drag: .svg("<svg/>")), for: item)
        cache.remove(id: item.id)
        #expect(!FileManager.default.fileExists(atPath: entry.dragFile.deletingLastPathComponent().path))
        #expect(cache.entry(for: item) == nil)
        #expect(cache.directory(for: "../up") == nil && cache.directory(for: "") == nil && cache.directory(for: "a/b") == nil)
    }

    @Test("icons, SVG images, colours and other images are made without a render")
    func withoutRender() throws {
        let cache = DesignExportCache(support: try DesignFixtures.tempFolder())
        let read: (URL, Int) -> String? = { url, limit in
            (try? FileHandle(forReadingFrom: url)).flatMap { handle in
                defer { try? handle.close() }
                return (try? handle.read(upToCount: limit)).map { String(decoding: $0, as: UTF8.self) }
            }
        }

        let icon = try DesignFixtures.item("design/2026-11-20-plus-icon-01M73E28JT97KB6CQ643DZVMXX")
        let iconEntry = try cache.store(DesignExportCache.output(for: icon, read: read), for: icon)
        #expect(iconEntry.dragFile.lastPathComponent == "Plus icon.svg")
        let iconSVG = try #require(iconEntry.figmaSVG())
        #expect(!iconSVG.contains("script") && !iconSVG.contains("onload") && !iconSVG.contains("example.com"))
        let webflow = try #require(iconEntry.webflowJSON())
        #expect(WebflowXscp.validate(Data(webflow.utf8)).isEmpty)
        #expect(webflow.contains("HtmlEmbed"))

        let badge = try DesignFixtures.item("design/2026-11-20-northwind-badge-01M7QKFBF5KZNWJ47TAN9ZT24M")
        let badgeEntry = try cache.store(DesignExportCache.output(for: badge, read: read), for: badge)
        #expect(badgeEntry.dragFile.lastPathComponent == "Northwind badge.svg")
        #expect(badgeEntry.webflowFile == nil)
        #expect(try ParsedSVG(try #require(badgeEntry.figmaSVG())).root[attribute: "id"] == "Northwind badge")

        let folder = try DesignFixtures.tempFolder()
        var save = DesignFixtures.save(kind: .colours, folder: folder, files: Save.Files(), title: "Arc palette").save
        save.colours = [Save.Colour(name: "Ink", hex: "#0A0A0A"), Save.Colour(hex: "#5856D6")]
        let palette = SavedItem(save: save, folderURL: folder, spaceFolder: "inspiration")
        let paletteEntry = try cache.store(DesignExportCache.output(for: palette, read: read), for: palette)
        #expect(paletteEntry.dragFile.lastPathComponent == "Arc palette.svg")
        #expect(try ParsedSVG(try #require(paletteEntry.figmaSVG())).all("rect").count == 2)

        let original = folder.appendingPathComponent("image.png")
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 8, height: 8), to: original)
        let photo = SavedItem(save: Save(id: "01M7TEST0000000000000000PH", kind: .image, title: "Dusk / poster", source: .init(url: "https://example.com", domain: "example.com"),
                                         space: "inspiration", createdAt: Date(), files: Save.Files(preview: "image.png", image: "image.png")),
                              folderURL: folder, spaceFolder: "inspiration")
        let photoEntry = try cache.store(DesignExportCache.output(for: photo, read: read), for: photo)
        #expect(photoEntry.dragFile.lastPathComponent == "Dusk poster.png")
        #expect(try Data(contentsOf: photoEntry.dragFile) == Data(contentsOf: original))
        #expect(photoEntry.figmaSVG() == nil)

        // An icon whose code is gone has nothing to make.
        let missing = DesignFixtures.save(kind: .icon, folder: folder, files: Save.Files(html: "nothing.html"))
        #expect(throws: DesignExportError.noCode) { try DesignExportCache.output(for: missing, read: read) }
    }

    @Test("layers come with their Webflow copy, from one layout")
    func layers() throws {
        let (item, cache) = try section(title: "Card")
        let output = try DesignExportCache.output(for: item, layout: try DesignFixtures.layout("card"))
        let entry = try cache.store(output, for: item)
        let svg = try #require(entry.figmaSVG())
        #expect((try? SafeXML.parse(svg)) != nil)
        let json = try #require(entry.webflowJSON())
        #expect(WebflowXscp.validate(Data(json.utf8)).isEmpty)
        #expect(entry.manifest.source == .layers)
    }

    @Test("the toasts say what the copy holds")
    func messages() throws {
        let (item, cache) = try section()
        func manifest(_ output: DesignExportCache.Output) throws -> DesignExportCache.Manifest {
            try cache.store(output, for: item).manifest
        }
        #expect(try manifest(.init(drag: .svg("<svg/>"))).figmaMessage == "Layers copied for Figma")
        #expect(try manifest(.init(drag: .svg("<svg/>"), truncated: true, placeholders: 1)).figmaMessage == "Layers copied for Figma. The save is large, so only its first part is there.")
        #expect(try manifest(.init(drag: .svg("<svg/>"), placeholders: 2)).figmaMessage == "Layers copied for Figma. Images not in the screenshot are grey boxes.")
        #expect(try manifest(.init(drag: .svg("<svg/>"), placeholders: 2, cropsUntrusted: true)).figmaMessage == "Layers copied. The layout differs from the screenshot, so images are grey boxes.")
        #expect(try manifest(.init(drag: .svg("<svg/>"), cropsUntrusted: true)).figmaMessage == "Layers copied for Figma")
        #expect(try manifest(.init(drag: .svg("<svg/>"), picture: .media)).figmaMessage == "Picture copied for Figma. This save is mostly images, video or embeds, which can\u{2019}t become layers.")
        #expect(try manifest(.init(drag: .svg("<svg/>"), truncated: true, cropsUntrusted: true, picture: .layout)).figmaMessage == "Picture copied for Figma. Away from its website this code lays out differently, so its layers would be wrong.")
        // The reason is kept in the manifest a later copy reads.
        #expect(cache.entry(for: item)?.manifest.picture == .layout)
        #expect(try manifest(.init(drag: .svg("<svg/>"), webflow: "{}")).webflowMessage == "Copied for Webflow. Paste it in the Webflow Designer in Chrome, Arc, Dia or Edge.")
        #expect(try manifest(.init(drag: .svg("<svg/>"), webflow: "{}", webflowTruncated: true)).webflowMessage == "Copied for Webflow. The save is large, so only its first part is there.")
    }
}
