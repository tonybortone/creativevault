import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

/// The store's text, results and board work (`save-kinds.md` 4.1 and 7.2), on `KindsLibrary`.
@Suite("Prompt, code and board files in the store")
struct KindStoreTests {
    static let foxID = "01JF3K8V2Q9M4T7B5N1R6C0D8E"
    static let codeID = "01JF3KA1X7M2P9Q4R8S5T6V3W0"
    static let boardID = "01JF3KC4D9E2F7G1H5J8K3M6N0"

    struct Kinds {
        let library: TempLibrary
        let store: LibraryStore

        init() throws {
            library = try TempLibrary(fixture: TempLibrary.kindsFixture)
            store = library.store()
        }

        func item(_ id: String) throws -> SavedItem {
            try #require(store.load().items.first { $0.id == id })
        }

        /// Small PNG files of distinct colours, outside the library.
        func pictures(_ count: Int, name: String = "picture") throws -> [URL] {
            try (1...count).map { index in
                let url = library.base.appendingPathComponent("\(name)-\(index)-\(UUID().uuidString).png")
                try KindStoreTests.png(index).write(to: url)
                return url
            }
        }

        func exists(_ item: SavedItem, _ path: String) -> Bool {
            FileManager.default.fileExists(atPath: item.folderURL.appendingPathComponent(path).path)
        }
    }

    /// A 4 by 4 PNG of one colour, so pictures differ.
    static func png(_ seed: Int) -> Data {
        let width = 4, height = 4
        let colour = [UInt8((seed * 53) % 256), UInt8((seed * 97) % 256), UInt8((seed * 151) % 256), 255]
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: CGFloat(colour[0]) / 255, green: CGFloat(colour[1]) / 255, blue: CGFloat(colour[2]) / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return Canvas.encode(context.makeImage()!, type: "public.png", quality: nil)!
    }

    static func newSave(_ kind: SaveKind, title: String = "New", space: String = "inspiration") -> Save {
        Save(
            id: ULID.make(date: Sample.date.addingTimeInterval(Double.random(in: 0...1000))),
            kind: kind, title: title,
            source: .init(url: "https://www.midjourney.com/jobs/1", domain: "midjourney.com"),
            space: space, createdAt: Sample.date
        )
    }

    // MARK: Writing

    @Test("a prompt is written with its text, numbered results and the first one as preview")
    func writePrompt() throws {
        let kinds = try Kinds()
        var save = Self.newSave(.prompt)
        save.prompt = .init(tool: "midjourney", format: "markdown", nextResult: 9)
        save.files = .init(preview: "../evil.png", text: "../../escape.txt", results: ["somewhere.png"])
        let payload = SaveFilesPayload(text: "# Fox\r\na {subject}\r\n", results: [FileBlob(data: Self.png(1), fileExtension: "png"), FileBlob(data: Self.png(2), fileExtension: "png")])
        let item = try kinds.store.write(save, files: payload)
        #expect(item.save.files?.text == "prompt.md")
        #expect(item.save.files?.results == ["results/1.png", "results/2.png"], "numbered from 1, whatever the caller said")
        #expect(item.save.files?.preview == "results/1.png")
        #expect(item.save.prompt?.nextResult == 3)
        #expect(kinds.store.readSaveText(item) == "# Fox\na {subject}\n", "CR LF becomes LF")
        #expect(kinds.exists(item, "results/2.png"))
        #expect(!kinds.exists(item, "results/somewhere.png"))
    }

    @Test("code is written to code/snippet.<ext> with its line count")
    func writeCode() throws {
        let kinds = try Kinds()
        var save = Self.newSave(.code, space: "snippets")
        save.code = .init(language: "swift", languageFrom: "page")
        let item = try kinds.store.write(save, files: SaveFilesPayload(text: "let a = 1\nlet b = 2\n"))
        #expect(item.save.files?.text == "code/snippet.swift")
        #expect(item.save.code?.lines == 2)
        #expect(kinds.exists(item, "code/snippet.swift"))
    }

    @Test("a board is written with its pictures, captions, counter and cover")
    func writeBoard() throws {
        let kinds = try Kinds()
        var save = Self.newSave(.board, space: "characters")
        save.board = .init(items: [.init(file: "../../outside.png")], nextNumber: 40)
        let images = try kinds.pictures(3).enumerated().map { index, url in
            BoardImage(blob: FileBlob(copying: url, fileExtension: "png"), caption: index == 0 ? "  Front view " : nil,
                       sourceURL: index == 1 ? "javascript:alert(1)" : "https://www.artstation.com/a", from: "01JF2ZQ8R4S6T1V3W5X7Y9Z0A2")
        }
        let item = try kinds.store.write(save, files: SaveFilesPayload(board: images))
        let board = try #require(item.save.board)
        #expect(board.items.map(\.file) == ["board/1.png", "board/2.png", "board/3.png"])
        #expect(board.items.first?.caption == "Front view")
        #expect(board.items[1].sourceURL == nil, "http and https only")
        #expect(board.items.first?.width == 4)
        #expect(board.nextNumber == 4)
        #expect(item.save.files?.preview == "preview.jpg")
        #expect(kinds.exists(item, "preview.jpg"))
    }

    @Test("a prompt or code save without text is not written")
    func missingText() throws {
        let kinds = try Kinds()
        #expect(throws: LibraryError.missingText) { try kinds.store.write(Self.newSave(.prompt)) }
        #expect(throws: LibraryError.missingText) { try kinds.store.write(Self.newSave(.code), files: SaveFilesPayload(text: "  \n")) }
        #expect(LibraryError.missingText.localizedDescription.hasPrefix("There\u{2019}s no text in this save"))
    }

    @Test("readSaveText reads 1.5 MB of code whole")
    func largeCode() throws {
        let kinds = try Kinds()
        let text = String(repeating: "let value = 12345678901234567890\n", count: 46_000) // about 1.5 MB
        #expect(text.utf8.count > 1_500_000)
        var save = Self.newSave(.code, space: "snippets")
        save.code = .init(language: "swift")
        let item = try kinds.store.write(save, files: SaveFilesPayload(text: text))
        #expect(kinds.store.readSaveText(item) == text)
        #expect(kinds.store.readText(item.textURL)?.utf8.count == 512 * 1024, "readText's default stops at 512 KB")
    }

    // MARK: Editing

    @Test("updateText writes the new text and renames to prompt.md when the format changes")
    func updateText() throws {
        let kinds = try Kinds()
        let item = try kinds.item(Self.foxID)
        let expected = kinds.store.textModificationDate(item)
        var save = item.save
        save.prompt?.format = "markdown"
        save.prompt?.settings = [.init(key: "seed", value: "42")]
        save.files = nil // the store keeps its own paths
        let updated = try kinds.store.updateText(item, text: "# Fox\nin neon", with: save, expected: expected)
        #expect(updated.save.files?.text == "prompt.md")
        #expect(updated.save.files?.results == item.save.files?.results)
        #expect(updated.save.prompt?.nextResult == 3)
        #expect(updated.save.prompt?.settings?.first?.value == "42")
        #expect(kinds.exists(updated, "prompt.md"))
        #expect(!kinds.exists(updated, "prompt.txt"), "the old file goes")
        #expect(kinds.store.readSaveText(updated) == "# Fox\nin neon")
        // Nothing is left over in the save folder.
        let names = try FileManager.default.contentsOfDirectory(atPath: updated.folderURL.path).sorted()
        #expect(names == ["prompt.md", "results", "save.json"])
    }

    @Test("updateText refuses a text that changed meanwhile")
    func changedElsewhere() throws {
        let kinds = try Kinds()
        let item = try kinds.item(Self.foxID)
        #expect(throws: LibraryError.changedElsewhere) {
            try kinds.store.updateText(item, text: "mine", with: item.save, expected: Date(timeIntervalSince1970: 0))
        }
        #expect(kinds.store.readSaveText(item)?.hasPrefix("a {subject}") == true)
    }

    @Test("a save whose files.text names a removed prompt.txt still opens prompt.md, and the next edit cleans up")
    func halfwayRename() throws {
        let kinds = try Kinds()
        let item = try kinds.item(Self.foxID)
        try FileManager.default.moveItem(at: item.folderURL.appendingPathComponent("prompt.txt"), to: item.folderURL.appendingPathComponent("prompt.md"))
        let reloaded = try kinds.item(Self.foxID)
        #expect(reloaded.textURL?.lastPathComponent == "prompt.md")
        #expect(kinds.store.readSaveText(reloaded)?.isEmpty == false)
        // A stray prompt.txt next to the real one goes on the next edit.
        try Data("stray".utf8).write(to: item.folderURL.appendingPathComponent("prompt.txt"))
        let edited = try kinds.store.updateText(kinds.item(Self.foxID), text: "edited", with: reloaded.save, expected: nil)
        #expect(edited.save.files?.text == "prompt.txt")
        #expect(!kinds.exists(edited, "prompt.md"))
        #expect(kinds.store.readSaveText(edited) == "edited")
    }

    @Test("setLanguage renames the snippet; setFormat swaps prompt.txt and prompt.md")
    func renames() throws {
        let kinds = try Kinds()
        let code = try kinds.store.setLanguage(kinds.item(Self.codeID), to: "swift")
        #expect(code.save.files?.text == "code/snippet.swift")
        #expect(code.save.code?.language == "swift")
        #expect(code.save.code?.languageFrom == "user")
        #expect(code.save.code?.fileName == "useDebounce.ts")
        #expect(kinds.exists(code, "code/snippet.swift"))
        #expect(!kinds.exists(code, "code/snippet.ts"))
        #expect(throws: SaveValidationError.badLanguage("Swift")) { try kinds.store.setLanguage(code, to: "Swift") }

        let markdown = try kinds.store.setFormat(kinds.item(Self.foxID), to: .markdown)
        #expect(markdown.save.files?.text == "prompt.md")
        #expect(kinds.exists(markdown, "prompt.md") && !kinds.exists(markdown, "prompt.txt"))
        let plain = try kinds.store.setFormat(markdown, to: .text)
        #expect(plain.save.files?.text == "prompt.txt")
        #expect(kinds.exists(plain, "prompt.txt") && !kinds.exists(plain, "prompt.md"))
    }

    // MARK: Results

    @Test("results stop at 12, and Undo puts a removed one back at its place")
    func results() throws {
        let kinds = try Kinds()
        let item = try kinds.item(Self.foxID)
        let full = try kinds.store.addResults(item, files: kinds.pictures(11) + [URL(fileURLWithPath: "/tmp/notes.txt")])
        #expect(full.save.files?.results?.count == 12)
        #expect(full.save.prompt?.nextResult == 13)

        let (removed, file) = try kinds.store.removeResult(full, path: "results/1.png")
        #expect(file.index == 0)
        #expect(removed.save.files?.preview == "results/2.png", "the preview moves to the first result left")
        #expect(!kinds.exists(removed, "results/1.png"))
        let restored = try kinds.store.restoreResult(removed, removed: file)
        #expect(restored.save.files?.results?.first == "results/1.png")
        #expect(restored.save.files?.preview == "results/1.png")
        #expect(kinds.exists(restored, "results/1.png"))
    }

    @Test("a number is never used twice: add, remove the last, add again, then Undo")
    func numbering() throws {
        let kinds = try Kinds()
        let item = try kinds.item(Self.foxID) // results 1 and 2, next 3
        let three = try kinds.store.addResults(item, files: kinds.pictures(1))
        #expect(three.save.files?.results?.last == "results/3.png")
        let (removed, file) = try kinds.store.removeResult(three, path: "results/3.png")
        let again = try kinds.store.addResults(removed, files: kinds.pictures(1, name: "again"))
        #expect(again.save.files?.results?.last == "results/4.png", "number 4, not 3")
        let undone = try kinds.store.restoreResult(again, removed: file)
        #expect(undone.save.files?.results == ["results/1.png", "results/2.png", "results/3.png", "results/4.png"])
        #expect(kinds.exists(undone, "results/3.png") && kinds.exists(undone, "results/4.png"))
    }

    @Test("Undo at 12 results leaves the picture in the Trash and the save as it is")
    func restoreAtTheLimit() throws {
        let kinds = try Kinds()
        let full = try kinds.store.addResults(kinds.item(Self.foxID), files: kinds.pictures(10))
        #expect(full.save.files?.results?.count == 12)
        let (removed, file) = try kinds.store.removeResult(full, path: "results/1.png")
        let refilled = try kinds.store.addResults(removed, files: kinds.pictures(1, name: "again"))
        #expect(refilled.save.files?.results?.count == 12)
        #expect(throws: SaveValidationError.tooManyResults) { try kinds.store.restoreResult(refilled, removed: file) }
        let trashed = try #require(file.trashed)
        #expect(FileManager.default.fileExists(atPath: trashed.path), "the picture is still in the Trash")
        #expect(!kinds.exists(refilled, "results/1.png"))
        #expect(try kinds.item(Self.foxID).save.files?.results == refilled.save.files?.results)
    }

    @Test("a result number whose file is already on disk is skipped, never replaced")
    func skipsTakenNumbers() throws {
        let kinds = try Kinds()
        let item = try kinds.item(Self.foxID) // results 1 and 2, next 3
        // Another Mac's result 3, synced before its save.json.
        let theirs = item.folderURL.appendingPathComponent("results/3.png")
        let data = Self.png(99)
        try data.write(to: theirs)
        let added = try kinds.store.addResults(item, files: kinds.pictures(1))
        #expect(added.save.files?.results?.last == "results/4.png")
        #expect(added.save.prompt?.nextResult == 5)
        #expect(try Data(contentsOf: theirs) == data, "the other Mac's file is as it was")
    }

    @Test("a result whose file is gone still comes off, and Undo puts back the entry")
    func removeMissingResult() throws {
        let kinds = try Kinds()
        let item = try kinds.item(Self.foxID)
        try FileManager.default.removeItem(at: item.folderURL.appendingPathComponent("results/2.png"))
        let (removed, file) = try kinds.store.removeResult(item, path: "results/2.png")
        #expect(file.trashed == nil)
        #expect(removed.save.files?.results == ["results/1.png"])
        let undone = try kinds.store.restoreResult(removed, removed: file)
        #expect(undone.save.files?.results == ["results/1.png", "results/2.png"])
        #expect(undone.save.prompt?.nextResult == 3, "the counter never goes down")
    }

    @Test("a save that would not be written leaves the text file as it was")
    func updateTextValidatesFirst() throws {
        let kinds = try Kinds()
        let item = try kinds.item(Self.foxID)
        let before = try #require(kinds.store.readSaveText(item))
        var save = item.save
        save.prompt?.settings = (0...Save.Limits.settings).map { Save.PromptInfo.Setting(key: "k\($0)", value: "v") }
        #expect(throws: SaveValidationError.tooManySettings) { try kinds.store.updateText(item, text: "new text", with: save, expected: nil) }
        #expect(kinds.store.readSaveText(item) == before)
    }

    // MARK: Boards

    @Test("board pictures stop at 60, and Undo puts the caption, source and place back")
    func boardPictures() throws {
        let kinds = try Kinds()
        let board = try kinds.item(Self.boardID) // three pictures
        let images = try kinds.pictures(58).map { BoardImage(blob: FileBlob(copying: $0, fileExtension: "png")) }
        let full = try kinds.store.addBoardImages(board, images: images)
        #expect(full.save.board?.items.count == 60)
        #expect(full.save.board?.nextNumber == 61)

        let (removed, entry) = try kinds.store.removeBoardImage(full, path: "board/1.png")
        #expect(entry.entry.caption == "Front view")
        #expect(entry.entry.sourceURL == "https://www.artstation.com/artwork/abc")
        #expect(removed.save.board?.items.count == 59)
        let restored = try kinds.store.restoreBoardImage(removed, removed: entry)
        #expect(restored.save.board?.items.first == entry.entry)
        #expect(kinds.exists(restored, "board/1.png"))

        let captioned = try kinds.store.setCaption(restored, path: "board/2.png", caption: "  " + String(repeating: "c", count: 600))
        #expect(captioned.save.board?.items[1].caption?.count == 500)
        #expect(try kinds.store.setCaption(captioned, path: "board/2.png", caption: " ").save.board?.items[1].caption == nil)
    }

    @Test("a board picture number is never used twice: add, remove the last, add again, then Undo")
    func boardNumbering() throws {
        let kinds = try Kinds()
        func images(_ urls: [URL]) -> [BoardImage] { urls.map { BoardImage(blob: FileBlob(copying: $0, fileExtension: "png")) } }
        let four = try kinds.store.addBoardImages(kinds.item(Self.boardID), images: images(kinds.pictures(1))) // three pictures, next 4
        #expect(four.save.board?.items.last?.file == "board/4.png")
        let (removed, entry) = try kinds.store.removeBoardImage(four, path: "board/4.png")
        let again = try kinds.store.addBoardImages(removed, images: images(kinds.pictures(1, name: "again")))
        #expect(again.save.board?.items.last?.file == "board/5.png", "number 5, not 4")
        let undone = try kinds.store.restoreBoardImage(again, removed: entry)
        #expect(undone.save.board?.items.map(\.file) == ["board/1.png", "board/2.png", "board/3.png", "board/4.png", "board/5.png"])
        #expect(kinds.exists(undone, "board/4.png") && kinds.exists(undone, "board/5.png"), "nothing overwritten")
    }

    @Test("Undo at 60 board pictures leaves the picture in the Trash")
    func restoreBoardAtTheLimit() throws {
        let kinds = try Kinds()
        func images(_ urls: [URL]) -> [BoardImage] { urls.map { BoardImage(blob: FileBlob(copying: $0, fileExtension: "png")) } }
        let full = try kinds.store.addBoardImages(kinds.item(Self.boardID), images: images(kinds.pictures(57)))
        #expect(full.save.board?.items.count == 60)
        let (removed, entry) = try kinds.store.removeBoardImage(full, path: "board/2.png")
        let refilled = try kinds.store.addBoardImages(removed, images: images(kinds.pictures(1, name: "again")))
        #expect(throws: SaveValidationError.tooManyBoardItems) { try kinds.store.restoreBoardImage(refilled, removed: entry) }
        let trashed = try #require(entry.trashed)
        #expect(FileManager.default.fileExists(atPath: trashed.path), "the picture is still in the Trash")
        #expect(!kinds.exists(refilled, "board/2.png"))
    }

    @Test("the cover is drawn again only when the first four pictures change")
    func cover() throws {
        let kinds = try Kinds()
        let board = try kinds.store.addBoardImages(kinds.item(Self.boardID), images: kinds.pictures(3).map { BoardImage(blob: FileBlob(copying: $0, fileExtension: "png")) })
        let coverURL = board.folderURL.appendingPathComponent("preview.jpg")
        let first = try Data(contentsOf: coverURL)
        let (fifthGone, _) = try kinds.store.removeBoardImage(board, path: "board/5.png")
        #expect(try Data(contentsOf: coverURL) == first, "the fifth picture is not on the cover")
        let (firstGone, _) = try kinds.store.removeBoardImage(fifthGone, path: "board/1.png")
        #expect(try Data(contentsOf: coverURL) != first)
        #expect(firstGone.save.files?.preview == "preview.jpg")
    }

    @Test("createBoard copies the pictures and leaves the saves as they are")
    func createBoard() throws {
        let kinds = try Kinds()
        let imported = try kinds.store.importFiles(kinds.pictures(3), into: "inspiration", now: Sample.date).saved
        #expect(imported.count == 3)
        let skill = try kinds.item("01JF3KB7N2P4Q6R8S0T1V3W5X7")
        let before = kinds.store.load().items
        let board = try kinds.store.createBoard(from: imported + [skill, kinds.item(Self.boardID)], inSpace: "characters", title: "New board", now: Sample.date)
        #expect(board.kind == .board)
        #expect(board.save.board?.items.map(\.from) == imported.map(\.id), "a save without a picture and a board are left out")
        #expect(board.save.board?.items.allSatisfy { $0.sourceURL == nil } == true, "imports come from this Mac")
        #expect(board.save.source.url == "file:board")
        #expect(board.save.files?.preview == "preview.jpg")
        for item in before {
            #expect(kinds.store.load().items.first { $0.id == item.id }?.save == item.save)
        }
    }

    @Test("a board of pictures from one main site takes that site, even from two writers")
    func createBoardOneSite() throws {
        let kinds = try Kinds()
        let imported = try kinds.store.importFiles(kinds.pictures(3), into: "inspiration", now: Sample.date).saved
        func from(_ item: SavedItem, _ url: String, _ host: String) throws -> SavedItem {
            var save = item.save
            save.source = Save.Source(url: url, domain: host)
            return try kinds.store.rewrite(item, save)
        }
        let andrea = try from(imported[0], "https://designnotes.substack.com/p/one", "designnotes.substack.com")
        let andreaAgain = try from(imported[1], "https://designnotes.substack.com/p/two", "designnotes.substack.com")
        let jules = try from(imported[2], "https://otherwriter.substack.com/p/three", "otherwriter.substack.com")

        // Two writers on one site: the board is from that site, so it sits on its website page.
        let both = try kinds.store.createBoard(from: [andrea, jules], inSpace: "inspiration", title: "Two writers", now: Sample.date)
        #expect(both.save.source.domain == "substack.com")
        #expect(both.save.source.url == "https://substack.com/")
        #expect(both.site == "substack.com")

        // One writer only: the board keeps that writer's host and page, as before.
        let one = try kinds.store.createBoard(from: [andrea, andreaAgain], inSpace: "inspiration", title: "One writer", now: Sample.date)
        #expect(one.save.source.domain == "designnotes.substack.com")
        #expect(one.save.source.url == "https://designnotes.substack.com/p/one")

        // Pictures from two sites, or from this Mac too, make a board from this Mac.
        let x = try from(andreaAgain, "https://x.com/someone/status/1", "x.com")
        let mixed = try kinds.store.createBoard(from: [andrea, x], inSpace: "inspiration", title: "Mixed", now: Sample.date)
        #expect(mixed.save.source.domain == LibraryStore.localDomain)
    }

    // MARK: Change to Code and back

    @Test("convertText to code and back keeps the tool, settings, variables and results")
    func convert() throws {
        let kinds = try Kinds()
        let prompt = try kinds.item(Self.foxID)
        let text = kinds.store.readSaveText(prompt)
        let code = try kinds.store.convertText(prompt, to: .code)
        #expect(code.kind == .code)
        #expect(code.save.files?.text?.hasPrefix("code/snippet.") == true)
        #expect(code.save.files?.preview == nil)
        #expect(code.save.files?.results == prompt.save.files?.results, "results stay")
        #expect(code.save.prompt == prompt.save.prompt, "kept, unused")
        #expect(code.previewURL == nil)
        #expect(!kinds.exists(code, "prompt.txt"))
        let back = try kinds.store.convertText(code, to: .prompt)
        #expect(back.kind == .prompt)
        #expect(back.save.prompt == prompt.save.prompt)
        #expect(back.save.files?.text == "prompt.txt")
        #expect(back.save.files?.preview == "results/1.png")
        #expect(kinds.store.readSaveText(code) == text)
        #expect(kinds.store.readSaveText(back) == text)
        #expect(!kinds.exists(back, "code"), "the empty code folder goes")
    }

    // MARK: Importing

    @Test("text and code files become prompts and code saves")
    func importText() throws {
        let kinds = try Kinds()
        let folder = kinds.library.base.appendingPathComponent("drop", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func file(_ name: String, _ text: String) throws -> URL {
            let url = folder.appendingPathComponent(name)
            try Data(text.utf8).write(to: url)
            return url
        }
        let skill = try file("SKILL.md", "---\nname: \(String(repeating: "n", count: 150))\ndescription: >\n  Reads PDFs\n  and fills forms.\n---\n# PDF\n")
        let notes = try file("notes.txt", "Buy film\nCall the lab")
        let json = try file("theme.json", ##"{"accent": "#5E6AD2"}"##)
        let swift = try file("Card.swift", "struct Card {}\n")
        let result = try kinds.store.importFiles([skill, notes, json, swift], into: "inspiration", now: Sample.date)
        #expect(result.skipped.isEmpty)
        let saved = result.saved
        #expect(saved.map(\.kind) == [SaveKind.prompt, .prompt, .code, .code])
        #expect(saved[0].save.prompt?.skill?.name?.count == 100)
        #expect(saved[0].save.prompt?.skill?.description == "Reads PDFs and fills forms.")
        #expect(saved[0].save.prompt?.tool == "claude")
        #expect(saved[0].save.prompt?.format == "markdown")
        #expect(saved[0].save.files?.text == "prompt.md")
        #expect(saved[1].save.prompt?.format == "text")
        #expect(saved[1].title == "Buy film")
        #expect(saved[2].save.code?.language == "json")
        #expect(saved[2].save.code?.languageFrom == "file")
        #expect(saved[2].title == "theme.json")
        #expect(saved[3].save.files?.text == "code/snippet.swift")
        #expect(saved[3].save.code?.fileName == "Card.swift")
        #expect(saved.allSatisfy { $0.save.source.domain == "This Mac" })
    }

    @Test("files that are not text are skipped, at any size; text over its limit throws")
    func importNotText() throws {
        let kinds = try Kinds()
        let folder = kinds.library.base.appendingPathComponent("drop", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let binaryText = folder.appendingPathComponent("photo.txt")
        try Self.png(1).write(to: binaryText)
        // An MPEG transport stream: 0x47 sync bytes and NULs, 3 MB, named .ts.
        let video = folder.appendingPathComponent("clip.ts")
        var packet = Data([0x47, 0x40, 0x00, 0x10]) + Data(count: 184)
        packet[5] = 0xFF
        try Data((0..<16_000).flatMap { _ in packet }).write(to: video)
        let sqlite = folder.appendingPathComponent("library.sqlite")
        try Data("SQLite format 3\0".utf8).write(to: sqlite)
        let result = try kinds.store.importFiles([binaryText, video, sqlite], into: "inspiration", now: Sample.date)
        #expect(result.saved.isEmpty)
        #expect(Set(result.skipped) == [binaryText, video, sqlite])

        let large = folder.appendingPathComponent("huge.ts")
        try Data(String(repeating: "export const value: number = 1234567890;\n", count: 62_000).utf8).write(to: large) // about 2.5 MB
        #expect(throws: LibraryError.textTooLong(name: "huge.ts", limitMB: 2)) {
            try kinds.store.importFiles([large], into: "inspiration", now: Sample.date)
        }
        #expect(LibraryError.textTooLong(name: "Notes.md", limitMB: 1).localizedDescription
            == "Notes.md is over 1 MB, too long for one save. Split it into smaller files, then import them.")
    }

    @Test("a dropped folder with a SKILL.md gives that skill")
    func skillFolder() throws {
        let kinds = try Kinds()
        let folder = kinds.library.base.appendingPathComponent("pdf-skill", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("scripts"), withIntermediateDirectories: true)
        try Data("---\nname: pdf\ndescription: Reads PDFs\n---\nBody".utf8).write(to: folder.appendingPathComponent("SKILL.md"))
        try Data("print(1)".utf8).write(to: folder.appendingPathComponent("scripts/run.py"))
        let saved = try kinds.store.importFiles([folder], into: "inspiration", now: Sample.date).saved
        #expect(saved.count == 1)
        #expect(saved.first?.isSkill == true)
        #expect(saved.first?.title == "pdf")
    }

    @Test("import kinds by extension")
    func importKinds() {
        func kind(_ name: String) -> LibraryStore.ImportKind? { LibraryStore.ImportKind.of(URL(fileURLWithPath: "/tmp/\(name)")) }
        #expect(kind("a.md") == .text && kind("a.markdown") == .text && kind("a.txt") == .text)
        #expect(kind("a.ts") == .code && kind("a.tsx") == .code && kind("a.glsl") == .code && kind("a.yml") == .code)
        #expect(kind("a.svg") == .icon)
        #expect(kind("a.plist") == nil && kind("a.sqlite") == nil && kind("Makefile") == nil)
    }
}
