import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Folders inside spaces")
struct FolderTests {
    @Test("a folder is made from a name, shows in the space, and saves move into it")
    func create() throws {
        let library = try TempLibrary()
        let store = library.store()
        let name = try store.createFolder(named: "  Dark heroes ", inSpace: "clients")
        #expect(name == "dark-heroes")
        let space = try #require(store.load().spaces.first { $0.folder == "clients" })
        #expect(space.folders.contains { $0.name == "dark-heroes" && $0.displayName == "Dark heroes" })
        let item = try #require(store.load().items.first { $0.spaceFolder == "clients" })
        let moved = try store.move(item, toSpace: "clients", subfolder: name)
        #expect(moved.subfolder == "dark-heroes")
    }

    @Test("a name in use, an empty name or a missing space is refused")
    func refused() throws {
        let library = try TempLibrary()
        let store = library.store()
        #expect(throws: LibraryError.folderExists("Heroes")) { try store.createFolder(named: "Heroes", inSpace: "inspiration") }
        #expect(throws: LibraryError.self) { try store.createFolder(named: "   ", inSpace: "inspiration") }
        #expect(throws: LibraryError.self) { try store.createFolder(named: "!!!", inSpace: "inspiration") }
        #expect(throws: LibraryError.spaceNotFound("nope")) { try store.createFolder(named: "A", inSpace: "nope") }
    }

    @Test("renaming keeps the saves inside, and refuses a name in use or a save folder")
    func rename() throws {
        let library = try TempLibrary()
        let store = library.store()
        let before = store.load().items.filter { $0.subfolder == "heroes" }.map(\.id)
        let renamed = try store.renameFolder("heroes", inSpace: "inspiration", to: "Hero sections")
        #expect(renamed == "hero-sections")
        let after = store.load().items.filter { $0.subfolder == "hero-sections" }.map(\.id)
        #expect(Set(after) == Set(before))
        #expect(try store.renameFolder("hero-sections", inSpace: "inspiration", to: "Hero Sections") == "hero-sections")
        try store.createFolder(named: "Other", inSpace: "inspiration")
        #expect(throws: LibraryError.folderExists("Other")) { try store.renameFolder("hero-sections", inSpace: "inspiration", to: "Other") }
        let saveFolder = try #require(store.load().items.first { $0.spaceFolder == "inspiration" && $0.subfolder == nil }).folderURL.lastPathComponent
        #expect(throws: LibraryError.self) { try store.renameFolder(saveFolder, inSpace: "inspiration", to: "Hijack") }
        #expect(throws: LibraryError.self) { try store.renameFolder("../clients", inSpace: "inspiration", to: "X") }
    }

    @Test("a folder goes to the Trash with its saves")
    func trash() throws {
        let library = try TempLibrary()
        let store = library.store()
        let inside = store.load().items.filter { $0.subfolder == "heroes" }.count
        let trashed = try #require(try store.trashFolder("heroes", inSpace: "inspiration"))
        #expect(FileManager.default.fileExists(atPath: trashed.path))
        #expect(store.load().items.filter { $0.subfolder == "heroes" }.isEmpty)
        #expect(inside > 0)
        #expect(throws: LibraryError.self) { try store.trashFolder("heroes", inSpace: "inspiration") }
    }
}
