import Foundation
import Testing
@testable import CreativeVaultCore

/// Search and duplicates for prompts, code and boards (`save-kinds.md` 5.1 and 4.1).
@Suite("Search in the new kinds")
struct KindSearchTests {
    let library: TempLibrary
    let store: LibraryStore

    init() throws {
        library = try TempLibrary(fixture: TempLibrary.kindsFixture)
        store = library.store()
    }

    func makeIndex(records: [String: DerivedRecord] = [:]) -> SearchIndex {
        let cache = BodyTextCache()
        return SearchIndex(snapshot: store.load(), bodyText: { cache.body(for: $0, store: store) }, derived: { records[$0.id] })
    }

    func titles(_ hits: [SearchHit]) -> [String] { hits.map(\.item.title) }

    @Test("a word in a prompt, a tool, a seed, a code name, a language and a caption")
    func words() throws {
        let index = makeIndex()
        let lantern = index.search("lantern")
        #expect(titles(lantern) == ["Neon fox portrait"])
        #expect(lantern.first?.reason == .inPrompt)
        #expect(titles(index.search("midjourney")) == ["Neon fox portrait"])
        #expect(titles(index.search("1234")) == ["Neon fox portrait"], "a seed value finds its prompt")
        #expect(titles(index.search("usedebounce")) == ["useDebounce"])
        #expect(titles(index.search("typescript")) == ["useDebounce"])
        #expect(titles(index.search("skill")).contains("brand-voice"))
        let scarf = index.search("side view")
        #expect(titles(scarf) == ["Mira character sheet"])
        #expect(scarf.first?.reason == .inCaption)
        #expect(index.search("cleartimeout").first?.reason == .code)
    }

    @Test("swift finds Swift code")
    func swiftCode() throws {
        var save = Save(id: ULID.make(), kind: .code, title: "Card", source: .init(url: "https://a.com", domain: "a.com"), space: "snippets", createdAt: Sample.date)
        save.code = .init(language: "swift")
        try store.write(save, files: SaveFilesPayload(text: "struct Card: View {}"))
        #expect(titles(makeIndex().search("swift")) == ["Card"])
    }

    @Test("a note keeps its 20 when the text holds the word too")
    func noteFirst() throws {
        let index = makeIndex()
        let hit = try #require(index.search("march").first)
        #expect(hit.score == 20)
        #expect(hit.reason == .note)
    }

    @Test("a colour in a CSS snippet finds it, and not once it is edited away")
    func cssColour() throws {
        var save = Save(id: ULID.make(), kind: .code, title: "Button", source: .init(url: "https://a.com", domain: "a.com"), space: "snippets", createdAt: Sample.date)
        save.code = .init(language: "css")
        let item = try store.write(save, files: SaveFilesPayload(text: ".button {\n  background: #5E6AD2;\n}\n"))
        func record(_ item: SavedItem) throws -> DerivedRecord {
            let stamp = try #require(DerivedIndexer.stamp(for: item))
            return DerivedIndexer.makeRecord(for: item, store: store, stamp: stamp, readingText: false)
        }
        let first = try record(item)
        #expect(titles(makeIndex(records: [item.id: first]).search("#5E6AD2")).contains("Button"))

        let edited = try store.updateText(item, text: ".button {\n  color: #E5484D;\n  padding: 8px;\n}\n", with: item.save, expected: nil)
        #expect(DerivedIndexer.stamp(for: edited) != first.stamp, "the text is an input of the record")
        let second = try record(edited)
        let index = makeIndex(records: [edited.id: second])
        #expect(!titles(index.search("#5E6AD2")).contains("Button"))
        #expect(titles(index.search("#E5484D")).contains("Button"))
    }

    // MARK: Duplicates

    func duplicate(_ item: SavedItem, among items: [SavedItem]) throws -> DuplicateGuard.Match? {
        var records: [String: DerivedRecord] = [:]
        for other in items + [item] {
            let stamp = try #require(DerivedIndexer.stamp(for: other))
            records[other.id] = DerivedIndexer.makeRecord(for: other, store: store, stamp: stamp, readingText: false)
        }
        return DuplicateGuard.match(for: item, among: items + [item], records: records)
    }

    func newSave(_ kind: SaveKind, minutes: Double) -> Save {
        Save(id: ULID.make(date: Sample.date.addingTimeInterval(minutes * 60)), kind: kind, title: "\(kind.rawValue) \(minutes)",
             source: .init(url: "https://a.com", domain: "a.com"), space: "inspiration", createdAt: Sample.date.addingTimeInterval(minutes * 60))
    }

    @Test("a prompt whose first result is an image save's picture is not its duplicate")
    func promptAndImage() throws {
        let prompt = try #require(store.load().items.first { $0.title == "Neon fox portrait" })
        let picture = try #require(prompt.resultURLs.first)
        let image = try store.write(newSave(.image, minutes: 1), files: SaveFilesPayload(preview: FileBlob(copying: picture, fileExtension: "png")))
        #expect(try duplicate(image, among: [prompt]) == nil)
    }

    @Test("two prompts with the same text are exact duplicates, even across CR LF; code with that text is not")
    func sameText() throws {
        let first = try store.write(newSave(.prompt, minutes: 1), files: SaveFilesPayload(text: "a calm sea\nat dawn"))
        let second = try store.write(newSave(.prompt, minutes: 2), files: SaveFilesPayload(text: "  a calm sea\r\nat dawn\n"))
        let match = try duplicate(second, among: [first])
        #expect(match?.existingID == first.id)
        #expect(match?.exact == true)
        let code = try store.write(newSave(.code, minutes: 3), files: SaveFilesPayload(text: "a calm sea\nat dawn"))
        #expect(try duplicate(code, among: [first, second]) == nil)
    }
}
