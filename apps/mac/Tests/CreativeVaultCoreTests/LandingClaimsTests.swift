import Foundation
import Testing
@testable import CreativeVaultCore

// The landing's search card shows only what the real search returns (landing-bento.md 6.4).
// These two tests run inside the landing capture (apps/landing/capture), on a temporary library
// made by seed.sh, and are skipped everywhere else, CI included.
//
// prepare (prepare.sh, step 3 of the capture)
//   CREATIVEVAULT_LANDING_PREPARE=1 turns it on.
//   Library: CREATIVEVAULT_LANDING_LIBRARY, else CREATIVEVAULT_LIBRARY (env.sh exports it).
//   Saved targets: CREATIVEVAULT_LANDING_TARGETS, else $CV/targets.saved.json.
//   Gives each saved target the title in apps/landing/capture/targets.json with
//   LibraryStore.update(_:with:), and moves it into its folder (in the space it was saved to) with
//   LibraryStore.move(_:toSpace:subfolder:): the same Core code as Rename and Move to in the app.
//
// claims (claims.sh, step 6)
//   Runs when CREATIVEVAULT_LANDING_LIBRARY, CREATIVEVAULT_LANDING_TARGETS and
//   CREATIVEVAULT_LANDING_RESULT are all set. CREATIVEVAULT_SUPPORT_DIR, when set, must be
//   temporary too. Fails unless every save has a current derived record with its text read.
//   Runs every candidate of apps/landing/capture/claims.json through SearchIndex.search and
//   writes the result file, which build-manifest.mjs reads.
//
// Files read
//   claims.json (committed): { "grid": [target], "phone": [target],
//     "steps": [{ "kind": "colour" | "font" | "text", "candidates": [{ "query", "target" }] }] }
//   targets.json (committed): { "targets": [{ "id", "title", "folder"? }] } (other keys ignored)
//   targets.saved.json (in $CV): { "<target>": { "save": "<save id>", "space", "spaceName" } }
//     ("saveId" or "id" also name the save; a plain string value is the save id)
//
// File written (CREATIVEVAULT_LANDING_RESULT, in $CV, never in the repository)
//   { "version": 1, "saves": n,
//     "steps": [{ "kind", "candidates": [{ "query", "target", "targetId",
//       "hits": [{ "id", "title", "reason": label or null }],   // every hit, in order, limit 200
//       "wordRule": Bool, "wordRuleBreaks": [{ "id", "field", "word" }] }] }],   // text steps only
//     "copyForAI": { "save": "<hero save id>", "lines": [first three Markdown lines] } }
//
// The fence: the library, the result file and the support folder must resolve (links followed)
// inside NSTemporaryDirectory(). Never the real library (AppPaths.defaultLibrary,
// AppPaths.localLibrary), iCloud Drive, the real support folder or Chrome's folder.

@Suite("Landing claims")
struct LandingClaimsTests {
    static func value(_ name: String) -> String? {
        guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else { return nil }
        return value
    }

    static var preparing: Bool { value("CREATIVEVAULT_LANDING_PREPARE") == "1" }

    static var claiming: Bool {
        ["CREATIVEVAULT_LANDING_LIBRARY", "CREATIVEVAULT_LANDING_TARGETS", "CREATIVEVAULT_LANDING_RESULT"]
            .allSatisfy { value($0) != nil }
    }

    /// `apps/landing/capture` in this checkout.
    static let capture = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("landing/capture", isDirectory: true)

    /// Nothing here moves anything to the Trash; if something tried, it stops instead.
    static let refuseTrash: LibraryStore.Trasher = { url in
        throw LandingStop("The landing run never moves anything to the Trash: \(url.path)")
    }

    // MARK: prepare

    @Test(
        "prepare: titles and folders from targets.json",
        .enabled(if: LandingClaimsTests.preparing, "Runs only in the landing capture (CREATIVEVAULT_LANDING_PREPARE=1)")
    )
    func prepare() throws {
        let library = try LandingFence.library(Self.value("CREATIVEVAULT_LANDING_LIBRARY") ?? Self.value("CREATIVEVAULT_LIBRARY"))
        guard let savedPath = Self.value("CREATIVEVAULT_LANDING_TARGETS") ?? Self.value("CV").map({ $0 + "/targets.saved.json" }) else {
            throw LandingStop("Set CREATIVEVAULT_LANDING_TARGETS, or CV with targets.saved.json in it")
        }
        let saved = try LandingFiles.read([String: SavedTarget].self, at: URL(fileURLWithPath: savedPath), what: "targets.saved.json")
        let list = try LandingFiles.read(TargetList.self, at: Self.capture.appendingPathComponent("targets.json"), what: "targets.json")
        let store = LibraryStore(root: library, trasher: Self.refuseTrash)
        let snapshot = store.load()
        #expect(snapshot.problems.isEmpty, "Save folders that cannot be read: \(snapshot.problems)")

        var expected: [String: (title: String, folder: String?)] = [:]
        for (target, entry) in saved.sorted(by: { $0.key < $1.key }) {
            guard let spec = list.targets.first(where: { $0.id == target }), let title = spec.title, !title.isEmpty else {
                throw LandingStop("Target \(target) was saved but has no title in targets.json")
            }
            guard var item = snapshot.item(id: entry.save) else {
                throw LandingStop("Target \(target): save \(entry.save) is not in the library")
            }
            if item.save.title != title {
                var save = item.save
                save.title = title
                item = try store.update(item, with: save)
            }
            var folder: String?
            if let wanted = spec.folder, !wanted.isEmpty {
                let url = store.spacesURL.appendingPathComponent(item.spaceFolder, isDirectory: true).appendingPathComponent(wanted, isDirectory: true)
                var isFolder: ObjCBool = false
                var name = wanted
                if !(FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue) {
                    // Made the way New Folder makes it; its folder name is the one used.
                    name = try store.createFolder(named: wanted, inSpace: item.spaceFolder)
                }
                item = try store.move(item, toSpace: item.spaceFolder, subfolder: name)
                folder = name
            }
            expected[entry.save] = (title, folder)
        }

        let after = store.load()
        for (id, want) in expected {
            let item = after.item(id: id)
            #expect(item?.save.title == want.title, "Save \(id) should be titled \(want.title)")
            #expect(item?.subfolder == want.folder, "Save \(id) should be in folder \(want.folder ?? "none")")
        }
    }

    // MARK: claims

    @Test(
        "claims: what the real search finds for each candidate",
        .enabled(if: LandingClaimsTests.claiming, "Runs only in the landing capture (CREATIVEVAULT_LANDING_LIBRARY, _TARGETS and _RESULT)")
    )
    func claims() throws {
        let library = try LandingFence.library(Self.value("CREATIVEVAULT_LANDING_LIBRARY"))
        let output = try LandingFence.output(Self.value("CREATIVEVAULT_LANDING_RESULT"), what: "CREATIVEVAULT_LANDING_RESULT")
        if let support = Self.value("CREATIVEVAULT_SUPPORT_DIR") {
            _ = try LandingFence.inside(support, what: "CREATIVEVAULT_SUPPORT_DIR")
        }
        let savedURL = URL(fileURLWithPath: try #require(Self.value("CREATIVEVAULT_LANDING_TARGETS")))
        let saved = try LandingFiles.read([String: SavedTarget].self, at: savedURL, what: "targets.saved.json")
        let claims = try LandingFiles.read(ClaimsFile.self, at: Self.capture.appendingPathComponent("claims.json"), what: "claims.json")

        let store = LibraryStore(root: library, trasher: Self.refuseTrash)
        let snapshot = store.load()
        guard !snapshot.items.isEmpty else { throw LandingStop("The library has no saves") }
        guard snapshot.problems.isEmpty, snapshot.pending.isEmpty else {
            throw LandingStop("Every save must be readable: \(snapshot.problems.count) cannot be read, \(snapshot.pending.count) still arriving")
        }

        // Every save looked at and its text read, from its current files.
        // The records are in the support folder the capture's app used, never in the library.
        guard let supportPath = Self.value("CREATIVEVAULT_SUPPORT_DIR") else {
            throw LandingStop("Set CREATIVEVAULT_SUPPORT_DIR to the support folder the capture's app used")
        }
        let indexer = DerivedIndexer(store: store, support: URL(fileURLWithPath: supportPath, isDirectory: true))
        indexer.loadFromDisk()
        let unread = snapshot.items.filter { item in
            guard let record = indexer.record(id: item.id), let stamp = DerivedIndexer.stamp(for: item) else { return true }
            return record.stamp != stamp || !record.textRead
        }
        guard unread.isEmpty else {
            throw LandingStop("Saves without a current record with their text read: \(unread.map(\.id).joined(separator: ", "))")
        }

        // Every target the card names is a save in this library.
        let kinds: Set<String> = ["colour", "font", "text"]
        var needed = Set(claims.grid + claims.phone + ["hero"])
        for step in claims.steps {
            guard kinds.contains(step.kind) else { throw LandingStop("claims.json: unknown step kind \(step.kind)") }
            needed.formUnion(step.candidates.map(\.target))
        }
        var ids: [String: String] = [:]
        for target in needed.sorted() {
            guard let entry = saved[target] else { throw LandingStop("Target \(target) is not in targets.saved.json") }
            guard snapshot.item(id: entry.save) != nil else { throw LandingStop("Target \(target): save \(entry.save) is not in the library") }
            ids[target] = entry.save
        }

        // The index the app builds, from the same parts.
        let cache = CodeTextCache()
        let index = SearchIndex(
            snapshot: snapshot,
            codeText: { cache.text(for: $0, store: store) },
            derived: { indexer.record(id: $0.id) }
        )

        var steps: [ClaimsResult.Step] = []
        for step in claims.steps {
            var candidates: [ClaimsResult.Candidate] = []
            for candidate in step.candidates {
                let hits = index.search(candidate.query, limit: 200).map {
                    ClaimsResult.Hit(id: $0.id, title: $0.item.title, reason: $0.reason?.label)
                }
                var result = ClaimsResult.Candidate(query: candidate.query, target: candidate.target, targetId: ids[candidate.target] ?? "", hits: hits)
                if step.kind == "text" {
                    let breaks = Self.wordRuleBreaks(candidate.query, in: snapshot)
                    result.wordRule = breaks.isEmpty
                    result.wordRuleBreaks = breaks
                }
                candidates.append(result)
            }
            steps.append(ClaimsResult.Step(kind: step.kind, candidates: candidates))
        }

        // Card C: the first three lines of the hero's Copy for AI, with this library's settings,
        // built as AppModel.copyForAIInput builds them.
        let hero = try #require(ids["hero"].flatMap { snapshot.item(id: $0) })
        let settings = store.loadManifest().settings.copyForAI
        let input = CopyForAI.Input(
            save: hero.save,
            html: settings.code ? store.readText(hero.htmlURL) : nil,
            css: settings.code ? store.readText(hero.cssURL) : nil,
            hasScreenshot: hero.previewURL != nil,
            hasImage: hero.imageURL != nil
        )
        let lines = Array(CopyForAI.markdown(input, settings: settings).components(separatedBy: "\n").prefix(3))

        let result = ClaimsResult(saves: snapshot.items.count, steps: steps, copyForAI: .init(save: hero.id, lines: lines))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(result).write(to: output, options: .atomic)
    }

    /// The word rule of the words step: no word of the query is in the title, kind, space, domain
    /// or note of any save, so the target can only be found by the text in its picture. Fields are
    /// the ones `SearchIndex` matches, normalised the same way.
    static func wordRuleBreaks(_ query: String, in snapshot: LibrarySnapshot) -> [ClaimsResult.Break] {
        let words = SearchText.words(query)
        var breaks: [ClaimsResult.Break] = []
        for item in snapshot.items {
            let spaceName = snapshot.space(item.spaceFolder)?.name ?? item.spaceFolder
            let fields = [
                ("title", item.title),
                ("kind", "\(item.kind.rawValue) \(item.kind.displayName)"),
                ("space", "\(spaceName) \(item.subfolder ?? "")"),
                ("domain", item.domain),
                ("note", item.save.note ?? ""),
            ]
            for (field, text) in fields {
                let normalised = SearchText.normalise(text)
                for word in words where normalised.contains(word) {
                    breaks.append(ClaimsResult.Break(id: item.id, field: field, word: word))
                }
            }
        }
        return breaks
    }
}

// MARK: The fence

/// Why a landing run stopped.
struct LandingStop: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Where a landing run may read and write: inside `NSTemporaryDirectory()` only.
enum LandingFence {
    /// Real folders a landing run never uses, whatever the temporary folder is. Built from the user's real home, never
    /// from `AppPaths`: the capture's env.sh sets CREATIVEVAULT_HOME to a temporary home, which `AppPaths` follows in
    /// debug builds, so its libraries would be the temporary ones and the real folders would go unguarded.
    static var forbidden: [String] {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let mobileDocuments = home.appendingPathComponent("Library/Mobile Documents", isDirectory: true)
        var urls = [
            // The real AppPaths.defaultLibrary and AppPaths.localLibrary.
            mobileDocuments.appendingPathComponent("com~apple~CloudDocs/CreativeVault", isDirectory: true),
            home.appendingPathComponent("CreativeVault", isDirectory: true),
            // iCloud Drive and every other synced app folder, and Dropbox and the other cloud storage folders.
            mobileDocuments,
            home.appendingPathComponent("Library/CloudStorage", isDirectory: true),
        ]
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            urls.append(support.appendingPathComponent("CreativeVault", isDirectory: true))
            urls.append(support.appendingPathComponent("Google/Chrome", isDirectory: true))
        }
        return urls.map(\.standardizedFileURL.path)
    }

    static func realPath(_ path: String) -> String? {
        guard let pointer = realpath(path, nil) else { return nil }
        defer { free(pointer) }
        return String(cString: pointer)
    }

    /// The real path of `path`, links followed; for a path that does not exist yet, the real
    /// path of its nearest existing parent with the rest added.
    static func resolved(_ path: String) -> String? {
        var url = URL(fileURLWithPath: path).standardizedFileURL
        var rest: [String] = []
        while true {
            if let real = realPath(url.path) {
                return rest.reversed().reduce(real) { ($0 as NSString).appendingPathComponent($1) }
            }
            if url.path == "/" { return nil }
            rest.append(url.lastPathComponent)
            url = url.deletingLastPathComponent()
        }
    }

    static func isInside(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    /// `NSTemporaryDirectory()`, resolved. Refused when it is `/` or overlaps a real folder.
    static func temporaryRoot() throws -> String {
        guard let root = realPath(NSTemporaryDirectory()), root != "/" else {
            throw LandingStop("NSTemporaryDirectory() cannot be used: \(NSTemporaryDirectory())")
        }
        if let real = forbidden.first(where: { isInside($0, root) || isInside(root, $0) }) {
            throw LandingStop("NSTemporaryDirectory() (\(root)) overlaps \(real)")
        }
        return root
    }

    /// The resolved path of `path`, which must be inside the temporary folder and never in or
    /// at a real folder.
    @discardableResult
    static func inside(_ path: String, what: String) throws -> String {
        let plain = URL(fileURLWithPath: path).standardizedFileURL.path
        if let real = forbidden.first(where: { isInside(plain, $0) }) {
            throw LandingStop("\(what) is \(plain), inside \(real), which a landing run never uses")
        }
        guard let target = Self.resolved(plain) else { throw LandingStop("\(what) cannot be resolved: \(plain)") }
        if let real = forbidden.first(where: { isInside(target, $0) }) {
            throw LandingStop("\(what) leads to \(target), inside \(real), which a landing run never uses")
        }
        let root = try temporaryRoot()
        guard isInside(target, root), target != root else {
            throw LandingStop("\(what) must be inside NSTemporaryDirectory() (\(root)), not \(target)")
        }
        return target
    }

    /// The library to read or change: an existing library folder inside the temporary folder.
    static func library(_ path: String?) throws -> URL {
        guard let path, !path.isEmpty else { throw LandingStop("No library given") }
        let folder = try inside(path, what: "The library")
        var isFolder: ObjCBool = false
        guard realPath(folder) == folder, FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
            throw LandingStop("The library \(folder) is not a folder")
        }
        guard FileManager.default.fileExists(atPath: (folder as NSString).appendingPathComponent("library.json")) else {
            throw LandingStop("The library \(folder) has no library.json")
        }
        return URL(fileURLWithPath: folder, isDirectory: true)
    }

    /// A file the run writes, inside the temporary folder.
    static func output(_ path: String?, what: String) throws -> URL {
        guard let path, !path.isEmpty else { throw LandingStop("\(what) is not set") }
        return URL(fileURLWithPath: try inside(path, what: what))
    }
}

// MARK: Files

enum LandingFiles {
    static func read<T: Decodable>(_ type: T.Type, at url: URL, what: String) throws -> T {
        guard let data = FileManager.default.contents(atPath: url.path) else {
            throw LandingStop("\(what) is missing: \(url.path)")
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw LandingStop("\(what) cannot be read (\(url.path)): \(error)")
        }
    }
}

/// `capture/claims.json`.
struct ClaimsFile: Decodable {
    struct Step: Decodable {
        var kind: String
        var candidates: [Candidate]
    }

    struct Candidate: Decodable {
        var query: String
        var target: String
    }

    var grid: [String]
    var phone: [String]
    var steps: [Step]
}

/// `capture/targets.json`: only the parts `prepare` uses.
struct TargetList: Decodable {
    struct Target: Decodable {
        var id: String
        var title: String?
        var folder: String?
    }

    var targets: [Target]

    enum CodingKeys: String, CodingKey { case targets }

    init(from decoder: Decoder) throws {
        if let list = try? decoder.singleValueContainer().decode([Target].self) {
            targets = list
            return
        }
        targets = try decoder.container(keyedBy: CodingKeys.self).decode([Target].self, forKey: .targets)
    }
}

/// One entry of `targets.saved.json`: the save a target became, and where it was saved.
struct SavedTarget: Decodable {
    var save: String
    var space: String?
    var spaceName: String?

    enum CodingKeys: String, CodingKey { case save, saveId, id, space, spaceName }

    init(from decoder: Decoder) throws {
        if let id = try? decoder.singleValueContainer().decode(String.self) {
            save = id
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = try c.decodeIfPresent(String.self, forKey: .save)
            ?? c.decodeIfPresent(String.self, forKey: .saveId)
            ?? c.decodeIfPresent(String.self, forKey: .id)
        else {
            throw DecodingError.keyNotFound(CodingKeys.save, .init(codingPath: c.codingPath, debugDescription: "No save id"))
        }
        save = id
        space = try c.decodeIfPresent(String.self, forKey: .space)
        spaceName = try c.decodeIfPresent(String.self, forKey: .spaceName)
    }
}

/// What `claims` writes for build-manifest.mjs.
struct ClaimsResult: Encodable {
    struct Step: Encodable {
        var kind: String
        var candidates: [Candidate]
    }

    struct Candidate: Encodable {
        var query: String
        var target: String
        var targetId: String
        var hits: [Hit]
        /// Text steps only.
        var wordRule: Bool?
        var wordRuleBreaks: [Break]?
    }

    struct Hit: Encodable {
        var id: String
        var title: String
        /// `SearchReason.label`, or null when the hit has no reason chip.
        var reason: String?

        enum CodingKeys: String, CodingKey { case id, title, reason }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(title, forKey: .title)
            try c.encode(reason, forKey: .reason)
        }
    }

    /// A word of a words query found in a field it must not be in.
    struct Break: Encodable {
        var id: String
        var field: String
        var word: String
    }

    struct Lines: Encodable {
        var save: String
        var lines: [String]
    }

    var version = 1
    var saves: Int
    var steps: [Step]
    var copyForAI: Lines
}

// MARK: The fence, checked everywhere

/// These run on every machine: they only resolve paths and read temporary folders.
@Suite("Landing claims fence")
struct LandingFenceTests {
    @Test("refuses the real libraries")
    func refusesRealLibraries() {
        for url in [AppPaths.defaultLibrary, AppPaths.localLibrary] {
            #expect(throws: LandingStop.self) { try LandingFence.library(url.path) }
        }
    }

    @Test("refuses a folder outside the temporary folder, and a link that leads out of it")
    func refusesOutside() throws {
        #expect(throws: LandingStop.self) { try LandingFence.library("/usr") }
        let lib = try TempLibrary(copyFixture: false)
        let link = lib.base.appendingPathComponent("link-out")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: "/usr"))
        #expect(throws: LandingStop.self) { try LandingFence.library(link.path) }
    }

    @Test("refuses the temporary folder itself, a missing folder and a folder with no library.json")
    func refusesNonLibraries() throws {
        #expect(throws: LandingStop.self) { try LandingFence.library(NSTemporaryDirectory()) }
        #expect(throws: LandingStop.self) { try LandingFence.library(nil) }
        let empty = try TempLibrary(copyFixture: false)
        #expect(throws: LandingStop.self) { try LandingFence.library(empty.root.path) }
        #expect(throws: LandingStop.self) { try LandingFence.library(empty.base.appendingPathComponent("missing").path) }
    }

    @Test("accepts a temporary library, also through a link inside the temporary folder")
    func acceptsTemporaryLibrary() throws {
        let lib = try TempLibrary()
        let real = try #require(LandingFence.realPath(lib.root.path))
        #expect(try LandingFence.library(lib.root.path).path == real)
        let link = lib.base.appendingPathComponent("link-in")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: lib.root)
        #expect(try LandingFence.library(link.path).path == real)
    }

    @Test("writes the result only inside the temporary folder")
    func outputStaysTemporary() throws {
        #expect(throws: LandingStop.self) { try LandingFence.output("/usr/claims.result.json", what: "result") }
        #expect(throws: LandingStop.self) { try LandingFence.output(AppPaths.localLibrary.appendingPathComponent("claims.result.json").path, what: "result") }
        #expect(throws: LandingStop.self) { try LandingFence.output(nil, what: "result") }
        let lib = try TempLibrary(copyFixture: false)
        let url = try LandingFence.output(lib.base.appendingPathComponent("out/claims.result.json").path, what: "result")
        #expect(url.lastPathComponent == "claims.result.json")
    }

    @Test("the word rule names every field a query word is in")
    func wordRule() throws {
        let lib = try TempLibrary()
        let snapshot = lib.store().load()
        let item = try #require(snapshot.items.first)
        let word = try #require(SearchText.words(item.title).first)
        let breaks = LandingClaimsTests.wordRuleBreaks(word, in: snapshot)
        #expect(breaks.contains { $0.id == item.id && $0.field == "title" && $0.word == word })
        #expect(LandingClaimsTests.wordRuleBreaks("zqxjv", in: snapshot).isEmpty)
    }
}
