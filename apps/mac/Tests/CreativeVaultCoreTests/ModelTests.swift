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
        let home = AppPaths.homeDirectory.standardizedFileURL.path
        #expect(LibraryLocation.pathKind(local.standardizedFileURL.path, home: home) != .iCloudDrive)
        #expect(local.deletingLastPathComponent().standardizedFileURL.path == URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path)
        #expect(local.lastPathComponent == "CreativeVault")
        #expect(LibraryLocation.pathKind(AppPaths.defaultLibrary.standardizedFileURL.path, home: home) == .iCloudDrive)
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

@Suite("Prompt, code and board saves")
struct KindModelTests {
    static let prompt = """
    {"schemaVersion":1,"id":"01JF3K8V2Q9M4T7B5N1R6C0D8E","kind":"prompt","title":"Neon fox portrait",
     "source":{"url":"https://www.midjourney.com/jobs/7c1e","domain":"midjourney.com","pageTitle":"Midjourney","favicon":"favicon.png"},
     "space":"inspiration","createdAt":"2026-11-15T10:04:00.000Z","starred":false,
     "files":{"text":"prompt.txt","results":["results/1.png","results/2.png"],"preview":"results/1.png"},
     "prompt":{"tool":"midjourney","format":"text","settings":[{"key":"aspect ratio","value":"16:9"},{"key":"seed","value":"1234"}],
               "variables":[{"name":"subject","default":"fox"}],"nextResult":3}}
    """
    static let code = """
    {"schemaVersion":1,"id":"01JF3KA1X7M2P9Q4R8S5T6V3W0","kind":"code","title":"useDebounce",
     "source":{"url":"https://github.com/acme/hooks/blob/main/src/useDebounce.ts#L1-L24","domain":"github.com","pageTitle":"hooks/src/useDebounce.ts at main","favicon":"favicon.png"},
     "space":"snippets","createdAt":"2026-11-15T10:06:00.000Z","starred":false,
     "files":{"text":"code/snippet.ts"},
     "code":{"language":"typescript","languageFrom":"file","fileName":"useDebounce.ts","lines":24}}
    """
    static let board = """
    {"schemaVersion":1,"id":"01JF3KC4D9E2F7G1H5J8K3M6N0","kind":"board","title":"Mira character sheet",
     "source":{"url":"file:board","domain":"This Mac"},"space":"characters","createdAt":"2026-11-15T10:09:00.000Z","starred":false,
     "note":"Mira, 24. Always the yellow scarf.","files":{"preview":"preview.jpg"},
     "board":{"items":[{"file":"board/1.jpg","caption":"Front view","sourceURL":"https://www.artstation.com/artwork/abc","from":"01JF2ZQ8R4S6T1V3W5X7Y9Z0A2","width":1600,"height":2000},
                       {"file":"board/2.png","caption":"Side view","from":"01JF2ZR1B3C5D7E9F2G4H6J8K0","width":1200,"height":1500}],
              "nextNumber":3}}
    """

    /// Decoded through `Save` and encoded again, the JSON is the same, every field kept.
    static func roundTrips(_ json: String) throws -> Save {
        let save = try JSONDecoder().decode(Save.self, from: Data(json.utf8))
        let before = try JSONDecoder().decode([String: JSONValue].self, from: Data(json.utf8))
        let after = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(save))
        #expect(before == after)
        try save.validate()
        return save
    }

    @Test("the spec's three examples decode, validate and encode back the same")
    func examplesRoundTrip() throws {
        let prompt = try Self.roundTrips(Self.prompt)
        #expect(prompt.kind == .prompt)
        #expect(prompt.files?.text == "prompt.txt")
        #expect(prompt.files?.results == ["results/1.png", "results/2.png"])
        #expect(prompt.prompt?.tool == "midjourney")
        #expect(prompt.prompt?.textFormat == .text)
        #expect(prompt.prompt?.settings?.map(\.key) == ["aspect ratio", "seed"])
        #expect(prompt.prompt?.variables == [.init(name: "subject", defaultValue: "fox")])
        #expect(prompt.prompt?.nextResult == 3)

        let code = try Self.roundTrips(Self.code)
        #expect(code.kind == .code)
        #expect(code.code?.language == "typescript")
        #expect(code.code?.languageFrom == "file")
        #expect(code.code?.lines == 24)

        let board = try Self.roundTrips(Self.board)
        #expect(board.kind == .board)
        #expect(board.board?.items.map(\.file) == ["board/1.jpg", "board/2.png"])
        #expect(board.board?.items.first?.width == 1600)
        #expect(board.board?.nextNumber == 3)
    }

    @Test("board: {} decodes with no pictures and encodes as board: {}")
    func emptyBoard() throws {
        let json = Self.board.replacingOccurrences(
            of: #""board":{"items":[{"file":"board/1.jpg","caption":"Front view","sourceURL":"https://www.artstation.com/artwork/abc","from":"01JF2ZQ8R4S6T1V3W5X7Y9Z0A2","width":1600,"height":2000},"#,
            with: #""board":{},"unused":{"items":[{"file":"board/1.jpg"},"#
        )
        let save = try Self.roundTrips(json)
        #expect(save.board?.items.isEmpty == true)
        let object = try Sample.saveObject(save)
        #expect((object["board"] as? [String: Any])?.isEmpty == true)
    }

    @Test("unknown tools, formats and fields inside prompt, code and board are kept")
    func unknownsKept() throws {
        let prompt = Self.prompt
            .replacingOccurrences(of: #""tool":"midjourney","format":"text""#, with: #""tool":"leonardo","format":"rtf","mood":"calm""#)
            .replacingOccurrences(of: #"{"key":"seed","value":"1234"}"#, with: #"{"key":"seed","value":"1234","locked":true}"#)
            .replacingOccurrences(of: #"{"name":"subject","default":"fox"}"#, with: #"{"name":"subject","default":"fox","hint":"an animal"}"#)
        let save = try Self.roundTrips(prompt)
        #expect(save.prompt?.tool == "leonardo")
        #expect(save.prompt?.format == "rtf")
        #expect(save.prompt?.textFormat == .text, "a format it does not know reads as plain text")
        #expect(save.prompt?.extras["mood"] == .string("calm"))
        #expect(PromptTool.name(of: save.prompt) == "Leonardo")

        let code = Self.code.replacingOccurrences(of: #""lines":24"#, with: #""lines":24,"theme":"dark""#)
        #expect(try Self.roundTrips(code).code?.extras["theme"] == .string("dark"))

        let board = Self.board
            .replacingOccurrences(of: #""nextNumber":3"#, with: #""nextNumber":3,"layout":"grid""#)
            .replacingOccurrences(of: #""caption":"Side view""#, with: #""caption":"Side view","pinned":true"#)
        let decoded = try Self.roundTrips(board)
        #expect(decoded.board?.extras["layout"] == .string("grid"))
        #expect(decoded.board?.items.last?.extras["pinned"] == .bool(true))
    }

    @Test("an older kind keeps prompt and code objects it does not use")
    func otherKindKeepsObjects() throws {
        let json = Self.code
            .replacingOccurrences(of: #""kind":"code""#, with: #""kind":"prompt""#)
            .replacingOccurrences(of: #""files":{"text":"code/snippet.ts"}"#, with: #""files":{"text":"prompt.txt"},"prompt":{"format":"text"}"#)
        let save = try Self.roundTrips(json)
        #expect(save.kind == .prompt)
        #expect(save.code?.language == "typescript", "kept, unused, so Change to Code brings it back")
    }

    @Test("the kinds by name, the host's kinds and the chip order")
    func kinds() {
        #expect(SaveKind(rawValue: "prompt") == .prompt)
        #expect(SaveKind(rawValue: "code") == .code)
        #expect(SaveKind(rawValue: "board") == .board)
        #expect(SaveKind.prompt.displayName == "Prompt")
        #expect(SaveKind.board.displayName == "Board")
        #expect(SaveKind.hostWritable.contains(.prompt))
        #expect(SaveKind.hostWritable.contains(.code))
        #expect(!SaveKind.hostWritable.contains(.board))
        #expect(KindFilter.allCases.map(\.title) == [
            "All", "Notes", "Books", "Sections", "Pages", "Animations", "Images", "Boards", "Icons", "Fonts", "Colours", "Prompts", "Code", "Links",
        ])
        #expect(KindFilter.prompts.matches(.prompt) && KindFilter.code.matches(.code) && KindFilter.boards.matches(.board))
        let sorted = [SaveKind.link, .code, .board, .prompt, .section].sorted { SaveSort.kindRank($0) < SaveSort.kindRank($1) }
        #expect(sorted == [.section, .board, .prompt, .code, .link])
    }

    @Test("the new validation rules")
    func validation() throws {
        var save = Sample.save(kind: .prompt)
        save.prompt = .init(settings: (0...40).map { .init(key: "k\($0)", value: "v") })
        #expect(throws: SaveValidationError.tooManySettings) { try save.validate() }
        save.prompt = .init(settings: [.init(key: "", value: "v")])
        #expect(throws: SaveValidationError.badSetting) { try save.validate() }
        save.prompt = .init(settings: [.init(key: String(repeating: "k", count: 61), value: "v")])
        #expect(throws: SaveValidationError.badSetting) { try save.validate() }
        save.prompt = .init(settings: [.init(key: "seed", value: String(repeating: "1", count: 4001))])
        #expect(throws: SaveValidationError.badSetting) { try save.validate() }
        save.prompt = .init(settings: [.init(key: "seed", value: String(repeating: "1", count: 4000))])
        try save.validate()
        save.prompt = .init(variables: (0...40).map { .init(name: "v\($0)", defaultValue: "x") })
        #expect(throws: SaveValidationError.tooManyVariables) { try save.validate() }
        save.prompt = nil

        save.files = .init(results: (1...13).map { "results/\($0).png" })
        #expect(throws: SaveValidationError.tooManyResults) { try save.validate() }
        save.files = .init(results: (1...12).map { "results/\($0).png" })
        try save.validate()

        save.kind = .code
        save.code = .init(language: "TypeScript")
        #expect(throws: SaveValidationError.badLanguage("TypeScript")) { try save.validate() }
        save.code = .init(language: String(repeating: "a", count: 25))
        #expect(throws: SaveValidationError.badLanguage(String(repeating: "a", count: 25))) { try save.validate() }
        save.code = .init(language: "cpp")
        try save.validate()

        save.kind = .board
        save.board = .init(items: (1...61).map { .init(file: "board/\($0).png") })
        #expect(throws: SaveValidationError.tooManyBoardItems) { try save.validate() }
        save.board = .init(items: [.init(file: "board/1.png", caption: String(repeating: "c", count: 501))])
        #expect(throws: SaveValidationError.captionTooLong) { try save.validate() }
        save.board = .init(items: [.init(file: "board/1.png", caption: String(repeating: "🦊", count: 500))])
        try save.validate()
    }

    @Test("tools by domain and by name")
    func tools() {
        #expect(PromptTool.forDomain("midjourney.com") == .midjourney)
        #expect(PromptTool.forDomain("www.midjourney.com") == .midjourney)
        #expect(PromptTool.forDomain("sora.chatgpt.com") == .sora)
        #expect(PromptTool.forDomain("chatgpt.com") == .chatgpt)
        #expect(PromptTool.forDomain("chat.openai.com") == .chatgpt)
        #expect(PromptTool.forDomain("labs.google") == .veo)
        #expect(PromptTool.forDomain("claude.ai") == .claude)
        #expect(PromptTool.forDomain("notclaude.ai") == nil)
        #expect(PromptTool.forDomain("github.com") == nil)
        #expect(PromptTool.name(of: .init(tool: "chatgpt")) == "ChatGPT")
        #expect(PromptTool.name(of: .init(tool: "other", toolName: "Ideogram")) == "Ideogram")
        #expect(PromptTool.name(of: .init(tool: "flux")) == "Flux")
        #expect(PromptTool.name(of: .init()) == nil)
        #expect(PromptTool.name(of: nil) == nil)
    }
}
