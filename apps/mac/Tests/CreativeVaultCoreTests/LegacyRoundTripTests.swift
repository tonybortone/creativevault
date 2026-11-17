import Foundation
import Testing
@testable import CreativeVaultCore

/// An older app keeps every new field and file when it edits a new save (`save-kinds.md` 1.6):
/// each `KindsLibrary` save goes through `Save` unchanged, and star, move and duplicate keep
/// the text, results and board files.
@Suite("Prompt, code and board saves round trip")
struct LegacyRoundTripTests {
    @Test("each save decodes and encodes back to the same JSON")
    func jsonRoundTrip() throws {
        let library = try TempLibrary(fixture: TempLibrary.kindsFixture)
        let snapshot = library.store().load()
        #expect(snapshot.problems.isEmpty)
        #expect(snapshot.items.count == 5)
        for item in snapshot.items {
            let url = item.folderURL.appendingPathComponent("save.json")
            let before = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))
            let after = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(item.save))
            #expect(before == after, "\(item.title)")
            try item.save.validate()
        }
    }

    @Test("update, move and duplicate keep the text, results and board files")
    func storeOperations() throws {
        let library = try TempLibrary(fixture: TempLibrary.kindsFixture)
        let store = library.store()
        for item in store.load().items {
            let text = store.readSaveText(item)
            #expect((text != nil) == (item.kind == .prompt || item.kind == .code), "\(item.title)")
            var save = item.save
            save.starred = true
            let updated = try store.update(item, with: save)
            let moved = try store.move(updated, toSpace: item.spaceFolder == "inspiration" ? "characters" : "inspiration")
            let copy = try store.duplicate(moved, now: Sample.date)
            for saved in [moved, copy] {
                let reloaded = try #require(store.load().items.first { $0.id == saved.id }, "\(item.title)")
                #expect(reloaded.save.prompt == item.save.prompt, "\(item.title)")
                #expect(reloaded.save.code == item.save.code, "\(item.title)")
                #expect(reloaded.save.board == item.save.board, "\(item.title)")
                #expect(reloaded.save.files == item.save.files, "\(item.title)")
                if item.kind == .prompt || item.kind == .code {
                    #expect(store.readSaveText(reloaded) == text, "\(item.title)")
                    #expect(reloaded.textURL != nil, "\(item.title)")
                }
                for url in reloaded.resultURLs + reloaded.boardImageURLs {
                    #expect(FileManager.default.fileExists(atPath: url.path), "\(item.title): \(url.lastPathComponent)")
                }
                #expect(reloaded.resultURLs.count == item.resultURLs.count)
                #expect(reloaded.boardImageURLs.count == item.boardImageURLs.count)
            }
        }
    }
}
