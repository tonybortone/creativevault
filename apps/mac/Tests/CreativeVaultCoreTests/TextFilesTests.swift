import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Text files of prompts and code")
struct TextFilesTests {
    @Test("the name of a new text follows the format and the language")
    func paths() {
        var save = Sample.save(kind: .prompt)
        #expect(TextFiles.path(for: save) == "prompt.txt")
        save.prompt = .init(format: "markdown")
        #expect(TextFiles.path(for: save) == "prompt.md")
        save.kind = .code
        save.code = .init(language: "typescript")
        #expect(TextFiles.path(for: save) == "code/snippet.ts")
        save.code = .init(language: "brainfuck")
        #expect(TextFiles.path(for: save) == "code/snippet.txt")
        save.code = nil
        #expect(TextFiles.path(for: save) == "code/snippet.txt")
        save.kind = .image
        #expect(TextFiles.path(for: save) == nil)
    }

    @Test("locate reads files.text first, then prompt.md, prompt.txt and the one file in code/")
    func locate() throws {
        let folder = try TempLibrary(copyFixture: false).root.appendingPathComponent("save", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var save = Sample.save(kind: .prompt)
        save.files = .init(text: "prompt.txt")
        #expect(TextFiles.locate(in: folder, save: save) == nil)

        // A rename stopped halfway: files.text names a prompt.txt that is gone.
        try Data("# Notes".utf8).write(to: folder.appendingPathComponent("prompt.md"))
        #expect(TextFiles.locate(in: folder, save: save) == "prompt.md")
        try Data("plain".utf8).write(to: folder.appendingPathComponent("prompt.txt"))
        #expect(TextFiles.locate(in: folder, save: save) == "prompt.txt")
        save.files = nil
        #expect(TextFiles.locate(in: folder, save: save) == "prompt.md")

        let code = try TempLibrary(copyFixture: false).root.appendingPathComponent("code-save", isDirectory: true)
        try fm.createDirectory(at: code.appendingPathComponent("code"), withIntermediateDirectories: true)
        try Data("let a = 1".utf8).write(to: code.appendingPathComponent("code/snippet.swift"))
        var snippet = Sample.save(kind: .code)
        #expect(TextFiles.locate(in: code, save: snippet) == "code/snippet.swift")
        snippet.files = .init(text: "code/snippet.ts")
        #expect(TextFiles.locate(in: code, save: snippet) == "code/snippet.swift")
        try Data("let b = 2".utf8).write(to: code.appendingPathComponent("code/other.swift"))
        #expect(TextFiles.locate(in: code, save: snippet) == nil, "two files in code/ is no single answer")

        let item = SavedItem(save: snippet, folderURL: code, spaceFolder: "inspiration")
        #expect(item.textURL == nil)
        snippet.files = .init(text: "code/snippet.swift")
        #expect(SavedItem(save: snippet, folderURL: code, spaceFolder: "inspiration").textURL?.lastPathComponent == "snippet.swift")
        snippet.files = .init(text: "../escape.txt")
        #expect(SavedItem(save: snippet, folderURL: code, spaceFolder: "inspiration").textURL == nil)
    }

    @Test("line ends become LF and nothing else changes")
    func lineEnds() {
        #expect(TextFiles.normaliseLineEnds("a\r\nb\rc\n\td ") == "a\nb\nc\n\td ")
        #expect(TextFiles.normaliseLineEnds("plain") == "plain")
    }

    @Test("the hash is the same across CR LF and LF and with white space around")
    func contentHash() {
        let hash = TextFiles.contentHash("a {subject} portrait\nin neon")
        #expect(TextFiles.contentHash("a {subject} portrait\r\nin neon") == hash)
        #expect(TextFiles.contentHash("  \n a {subject} portrait\nin neon \n\n") == hash)
        #expect(TextFiles.contentHash("a {subject} portrait in neon") != hash)
        #expect(hash.count == 64)
    }

    @Test("limits by kind")
    func limits() {
        #expect(TextFiles.limit(for: .prompt) == 1_000_000)
        #expect(TextFiles.limit(for: .code) == 2_000_000)
        #expect(TextFiles.tooLong(String(repeating: "a", count: 1_000_001), for: .prompt))
        #expect(!TextFiles.tooLong(String(repeating: "a", count: 1_000_001), for: .code))
        #expect(TextFiles.tooLong(String(repeating: "é", count: 500_001), for: .prompt), "counted in UTF 8 bytes")
    }

    @Test("a detail draws the first 2000 lines")
    func displayManyLines() {
        let text = (1...3000).map { "line \($0)" }.joined(separator: "\n")
        let prefix = TextFiles.displayPrefix(text)
        #expect(prefix.cut)
        #expect(prefix.totalLines == 3000)
        #expect(prefix.shown.split(separator: "\n", omittingEmptySubsequences: false).count == 2000)
        #expect(prefix.shown.hasSuffix("line 2000"))
    }

    @Test("a detail draws 200 KB of one long line, cut on a character")
    func displayLongLine() {
        let text = String(repeating: "é", count: 150_000) // 300 KB
        let prefix = TextFiles.displayPrefix(text)
        #expect(prefix.cut)
        #expect(prefix.totalLines == 1)
        #expect(prefix.shown.utf8.count <= 200 * 1024)
        #expect(prefix.shown.utf8.count > 200 * 1024 - 2)
        #expect(prefix.shown.allSatisfy { $0 == "é" })
    }

    @Test("a short text is drawn whole")
    func displayShort() {
        for text in ["", "one line", "two\nlines\n"] {
            let prefix = TextFiles.displayPrefix(text)
            #expect(!prefix.cut)
            #expect(prefix.shown == Substring(text) || prefix.shown + "\n" == Substring(text))
        }
        #expect(TextFiles.displayPrefix("two\nlines\n").totalLines == 2)
        let exact = (1...2000).map { "l\($0)" }.joined(separator: "\n") + "\n"
        #expect(!TextFiles.displayPrefix(exact).cut, "2000 lines with a final line break is all of it")
    }

    @Test("results are pictures; other types stay in the list and are skipped")
    func resultsArePictures() {
        var save = Sample.save(kind: .prompt)
        save.files = .init(results: ["results/1.png", "results/2.mp4", "results/3.JPG"])
        let item = SavedItem(save: save, folderURL: URL(fileURLWithPath: "/tmp/save"), spaceFolder: "inspiration")
        #expect(item.resultURLs.map(\.lastPathComponent) == ["1.png", "3.JPG"])
    }

    @Test("how a kind reads on a card")
    func kindNames() {
        var save = Sample.save(kind: .prompt)
        save.prompt = .init(tool: "midjourney")
        var item = SavedItem(save: save, folderURL: URL(fileURLWithPath: "/tmp/save"), spaceFolder: "inspiration")
        #expect(item.kindName == "Prompt")
        #expect(item.kindDetail == "Midjourney")
        #expect(!item.isSkill)
        item.save.prompt?.skill = .init(name: "pdf", description: "Reads PDFs")
        #expect(item.isSkill)
        #expect(item.kindName == "Skill")
        #expect(item.kindDetail == nil)
        item.save.kind = .code
        item.save.code = .init(language: "typescript")
        #expect(!item.isSkill)
        #expect(item.kindDetail == "TypeScript")
        item.save.kind = .board
        item.save.board = .init(items: (1...6).map { .init(file: "board/\($0).png") })
        #expect(item.kindName == "Board")
        #expect(item.kindDetail == "6")
        #expect(item.boardImageURLs.count == 6)
    }
}
