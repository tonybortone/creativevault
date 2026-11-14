import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("save.json")
struct SaveCodingTests {
    let schemaKeys: Set<String> = ["schemaVersion", "id", "kind", "title", "source", "space", "createdAt", "starred", "note", "files", "box", "colours", "fonts", "motion"]

    @Test("decodes what the extension writes, with or without milliseconds")
    func decodesExtensionJSON() throws {
        for date in ["2026-11-13T10:00:00.000Z", "2026-11-13T10:00:00Z"] {
            let json = """
            {"schemaVersion":1,"id":"01JD8","kind":"colours","title":"Arc palette",
             "source":{"url":"https://arc.net","domain":"arc.net"},"space":"inspiration","createdAt":"\(date)",
             "colours":[{"hex":"#FF2D55","coverage":0.4}]}
            """
            let save = try JSONDecoder().decode(Save.self, from: Data(json.utf8))
            #expect(save.createdAt == Sample.date)
            #expect(save.starred == false)
            #expect(save.colours?.first?.hex == "#FF2D55")
            try save.validate()
        }
    }

    @Test("rejects a missing required field or an empty kind, keeps an unknown kind")
    func rejectsInvalid() throws {
        let missing = #"{"schemaVersion":1,"kind":"section","title":"x","source":{"url":"u","domain":"d"},"space":"s","createdAt":"2026-11-13T10:00:00Z"}"#
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Save.self, from: Data(missing.utf8)) }
        let newKind = #"{"schemaVersion":1,"id":"x","kind":"sticker","title":"x","source":{"url":"u","domain":"d"},"space":"s","createdAt":"2026-11-13T10:00:00Z"}"#
        #expect(try JSONDecoder().decode(Save.self, from: Data(newKind.utf8)).kind == .unknown("sticker"))
        let emptyKind = try JSONDecoder().decode(Save.self, from: Data(newKind.replacingOccurrences(of: "sticker", with: "").utf8))
        #expect(throws: SaveValidationError.missingKind) { try emptyKind.validate() }
        var save = Sample.save()
        save.schemaVersion = 2
        #expect(throws: SaveValidationError.schemaVersion(2)) { try save.validate() }
    }

    @Test("writes only keys from the schema and round trips")
    func encodesSchemaKeys() throws {
        let save = Sample.save(
            kind: .motion,
            colours: [.init(name: "Ink", hex: "#0A0A0A", role: "text", coverage: 0.5)],
            fonts: [.init(family: "Inter", weights: [400], usage: "Body")],
            motion: .init(video: "motion.mp4", duration: 400, easing: "ease-out", delay: "0ms", properties: ["opacity"], trigger: "hover")
        )
        let data = try JSONEncoder().encode(save)
        let object = try Sample.jsonObject(data)
        #expect(Set(object.keys).isSubset(of: schemaKeys))
        #expect(object["createdAt"] as? String == "2026-11-13T10:00:00.000Z")
        #expect(object["files"] == nil, "empty files are left out")
        #expect(try JSONDecoder().decode(Save.self, from: data) == save)
    }

    @Test("every save in the sample library matches the schema")
    func fixturesMatchSchema() throws {
        let snapshot = try TempLibrary().store().load()
        for item in snapshot.items {
            try item.save.validate()
            let object = try Sample.jsonObject(Data(contentsOf: item.folderURL.appendingPathComponent("save.json")))
            #expect(Set(object.keys).isSubset(of: schemaKeys), "\(item.title)")
            #expect(item.save.space == item.spaceFolder)
            #expect(ULID.isValid(item.id))
        }
    }

    @Test("hex colours and their luminance")
    func hexColours() {
        #expect(HexColour.isValid("#5856D6"))
        #expect(!HexColour.isValid("5856D6"))
        #expect(!HexColour.isValid("#5856D"))
        #expect(!HexColour.isValid("#GG56D6"))
        #expect(HexColour.luminance("#FFFFFF") > 0.99)
        #expect(HexColour.luminance("#000000") < 0.01)
    }
}

@Suite("Folder names")
struct FolderNameTests {
    @Test("slugs are lowercase ASCII words", arguments: [
        ("Linear hero", "linear-hero"),
        ("Brand, DesignCheer", "brand-designcheer"),
        ("Café Über ✨ 2026", "cafe-uber-2026"),
        ("  --Hello--World--  ", "hello-world"),
        ("../../etc/passwd", "etc-passwd"),
        ("日本", ""),
    ])
    func slugs(input: String, expected: String) {
        #expect(FolderNames.slug(input) == expected)
    }

    @Test("long titles are cut without a trailing hyphen")
    func longSlug() {
        let slug = FolderNames.slug(String(repeating: "word ", count: 30))
        #expect(slug.count <= FolderNames.maxSlugLength)
        #expect(!slug.hasSuffix("-"))
    }

    @Test("save folders start with the date and a slug, then the id")
    func saveFolder() {
        let name = FolderNames.saveFolder(title: "Linear hero", id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V", date: Sample.date, timeZone: TimeZone(identifier: "UTC")!)
        #expect(name == "2026-11-13-linear-hero-01JD8Y3ZQK7V4W2N6P8R0S1T2V")
        let untitled = FolderNames.saveFolder(title: "✨", id: "abc/../x", date: Sample.date, timeZone: TimeZone(identifier: "UTC")!)
        #expect(untitled == "2026-11-13-save-ABC-X")
        #expect(FolderNames.isSafeComponent(untitled))
    }

    @Test("new space folders never clash")
    func uniqueSpaces() {
        #expect(FolderNames.spaceFolder(for: "Motion", existing: ["motion", "motion-2"]) == "motion-3")
        #expect(FolderNames.spaceFolder(for: "!!!", existing: []) == "space")
    }

    @Test("unsafe path components are refused", arguments: ["", ".", "..", ".hidden", "a/b", "a:b"])
    func unsafe(name: String) {
        #expect(!FolderNames.isSafeComponent(name))
    }

    @Test("ULIDs sort by time")
    func ulids() {
        let early = ULID.make(date: Date(timeIntervalSince1970: 1_700_000_000))
        let late = ULID.make(date: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(ULID.isValid(early))
        #expect(early.count == 26)
        #expect(early < late)
    }
}

@Suite("Search")
struct SearchTests {
    func index() throws -> (SearchIndex, LibrarySnapshot) {
        let library = try TempLibrary()
        let store = library.store()
        let snapshot = store.load()
        let index = SearchIndex(snapshot: snapshot) { item in
            (store.readText(item.htmlURL) ?? "") + (store.readText(item.cssURL) ?? "")
        }
        return (index, snapshot)
    }

    @Test("title matches rank first")
    func titleFirst() throws {
        let (index, _) = try index()
        let hits = index.search("linear")
        #expect(hits.first?.item.title == "Linear hero")
        #expect(hits.first?.field == .title)
        #expect(hits.contains { $0.item.title == "Floating nav" && $0.field == .domain })
    }

    @Test("finds text in code, notes and spaces")
    func otherFields() throws {
        let (index, _) = try index()
        #expect(index.search("hero__title").map(\.item.title) == ["Linear hero"])
        #expect(index.search("poster", kind: .all).first?.item.title == "Dusk poster")
        #expect(index.search("button easing").map(\.item.title) == ["Linear hero"])
        #expect(index.search("type studies").map(\.item.title) == ["Geist"])
    }

    @Test("every word must match, accents and case don't matter")
    func allWords() throws {
        let (index, _) = try index()
        // "hero" also matches the heroes folder that holds Floating nav.
        #expect(index.search("LINEAR hero").map(\.item.title) == ["Linear hero", "Floating nav"])
        #expect(index.search("linear zebra").isEmpty)
        #expect(index.search("   ").isEmpty)
        #expect(index.search("pricing", kind: .fonts).isEmpty)
        #expect(index.search("vercel", site: "vercel.com").count == 2)
        #expect(index.search("vercel", space: "clients").map(\.item.title) == ["Pricing table"])
    }

    @Test("websites by domain")
    func websites() throws {
        let (index, _) = try index()
        #expect(index.websites(matching: "lin").map(\.domain) == ["linear.app"])
        #expect(SearchText.matchRanges(in: "Floating nav from linear.app", query: "linear").count == 1)
    }
}

/// Contract: space colours are only the nine accent names; anything else is kept and shown neutral.
@Suite("Space colours")
struct SpaceColourTests {
    @Test("the app offers exactly the nine accent names from the tokens")
    func nineNames() {
        #expect(Set(SpaceColour.allCases.map(\.rawValue)) == ["blue", "green", "orange", "pink", "purple", "red", "teal", "yellow", "indigo"])
        #expect(!SpaceColour.allCases.map(\.rawValue).contains("grey"))
    }

    @Test("an old grey or unknown colour is kept as written and is not offered")
    func unknownKept() throws {
        let library = try TempLibrary()
        let store = library.store()
        let url = library.root.appendingPathComponent("spaces/clients/space.json")
        var object = try Sample.jsonObject(Data(contentsOf: url))
        object["colour"] = "grey"
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let space = try #require(store.load().space("clients"))
        #expect(space.colour == .other("grey"))
        #expect(space.colour.displayName == "Neutral")
        var info = space.info
        info.name = "Clients renamed"
        try store.updateSpace("clients", info: info)
        #expect(try Sample.jsonObject(Data(contentsOf: url))["colour"] as? String == "grey")
        #expect(SpaceColour(rawValue: "Teal") == .teal)
    }
}

@Suite("Library names")
struct LibraryNameTests {
    @Test("a long library path shows only its last two folders, iCloud Drive › CreativeVault stays whole")
    func shortNames() {
        #expect(AppPaths.shortDisplayName(for: AppPaths.defaultLibrary) == "iCloud Drive › CreativeVault")
        #expect(AppPaths.shortDisplayName(for: URL(fileURLWithPath: "/private/tmp/scratchpad/onb-light/library")) == "… › onb-light › library")
        #expect(AppPaths.shortDisplayName(for: URL(fileURLWithPath: "/Volumes/Work")) == "Volumes › Work")
    }

    @Test("the library that stays on this Mac is outside iCloud Drive and outside Documents")
    func localLibrary() {
        let local = AppPaths.localLibrary
        #expect(!AppPaths.isInICloudDrive(local))
        #expect(local.deletingLastPathComponent().standardizedFileURL.path == URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path)
        #expect(local.lastPathComponent == "CreativeVault")
        #expect(AppPaths.isInICloudDrive(AppPaths.defaultLibrary))
    }

    @Test("an email left in an old config.json is dropped, never written again")
    func noProfileEmail() throws {
        let old = Data(#"{"setupComplete":true,"profileName":"Ada","profileEmail":"ada@example.com"}"#.utf8)
        let config = try JSONDecoder().decode(AppConfig.self, from: old)
        #expect(config.profileName == "Ada")
        let written = String(decoding: try JSONEncoder().encode(config), as: UTF8.self)
        #expect(!written.contains("profileEmail"))
        #expect(!written.contains("ada@example.com"))
    }
}

@Suite("Brand glyphs")
struct BrandGlyphTests {
    func close(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.05 }

    @Test("SVG paths: lines, relative moves, curves and arcs")
    func parser() {
        let square = SVGPath.parse("M0 0h24v24H0z").boundingBoxOfPath
        #expect(square == CGRect(x: 0, y: 0, width: 24, height: 24))
        let circle = SVGPath.parse("M12 0a12 12 0 1 1 0 24a12 12 0 1 1 0-24z").boundingBoxOfPath
        #expect(close(circle.minX, 0) && close(circle.maxX, 24) && close(circle.minY, 0) && close(circle.maxY, 24))
        let compact = SVGPath.parse("M2 2l.5.5-.5.5c1 0 1 1 1 1s1 1 2 1a1 1 0 011 1z").boundingBoxOfPath
        #expect(compact.width > 0 && compact.height > 0)
    }

    @Test("every brand glyph from Simple Icons draws inside its 24 by 24 box")
    func glyphs() {
        #expect(BrandGlyphs.version == "16.37.0")
        #expect(BrandGlyphs.all.count == 15)
        for (slug, glyph) in BrandGlyphs.all {
            let box = SVGPath.parse(glyph.path).boundingBoxOfPath
            #expect(box.width > 10 && box.height > 10, "\(slug) is too small: \(box)")
            #expect(box.minX > -0.5 && box.minY > -0.5 && box.maxX < 24.5 && box.maxY < 24.5, "\(slug) leaves its box: \(box)")
            #expect(HexColour.isValid("#" + glyph.hex), "\(slug) colour \(glyph.hex)")
        }
    }
}
