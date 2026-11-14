import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Moving into folders and Undo")
struct MoveAndRestoreTests {
    @Test("a save moves into a folder of a space, and back out to the space")
    func intoFolder() throws {
        let library = try TempLibrary()
        let store = library.store()
        let item = try #require(store.load().items.first { $0.spaceFolder == "clients" })
        let inFolder = try store.move(item, toSpace: "inspiration", subfolder: "heroes")
        #expect(inFolder.spaceFolder == "inspiration" && inFolder.subfolder == "heroes")
        #expect(inFolder.folderURL.deletingLastPathComponent().lastPathComponent == "heroes")
        let reloaded = try #require(store.load().item(id: item.id))
        #expect(reloaded.subfolder == "heroes" && reloaded.save.space == "inspiration")
        let back = try store.move(reloaded, toSpace: "inspiration")
        #expect(back.subfolder == nil)
        #expect(try store.move(back, toSpace: "inspiration") == back)
    }

    @Test("a folder that is missing or not a plain name is refused, and nothing moves")
    func badFolder() throws {
        let library = try TempLibrary()
        let store = library.store()
        let item = try #require(store.load().items.first)
        #expect(throws: LibraryError.self) { try store.move(item, toSpace: "inspiration", subfolder: "nope") }
        #expect(throws: LibraryError.self) { try store.move(item, toSpace: "inspiration", subfolder: "../clients") }
        #expect(FileManager.default.fileExists(atPath: item.folderURL.path))
    }

    @Test("Undo puts a trashed save back where it was, or next to what took its place")
    func restore() throws {
        let library = try TempLibrary()
        let store = library.store()
        let item = try #require(store.load().items.first)
        let original = item.folderURL
        let trashed = try #require(try store.trash(item))
        #expect(!FileManager.default.fileExists(atPath: original.path))
        let back = try store.restore(trashed: trashed, to: original)
        func real(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }
        #expect(real(back) == real(original))
        #expect(store.load().item(id: item.id) != nil)

        let restored = try #require(store.load().item(id: item.id))
        let again = try #require(try store.trash(restored))
        try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
        let beside = try store.restore(trashed: again, to: original)
        #expect(real(beside) != real(original))
        #expect(real(beside.deletingLastPathComponent()) == real(original.deletingLastPathComponent()))
    }

    @Test("Undo never puts anything outside the library's spaces")
    func outside() throws {
        let library = try TempLibrary()
        let store = library.store()
        let item = try #require(store.load().items.first)
        let trashed = try #require(try store.trash(item))
        #expect(throws: LibraryError.self) { try store.restore(trashed: trashed, to: library.base.appendingPathComponent("elsewhere")) }
        #expect(throws: LibraryError.self) { try store.restore(trashed: trashed, to: library.root.appendingPathComponent("spaces/../../escape")) }
    }
}
