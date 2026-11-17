import Foundation
import Testing
@testable import CreativeVaultCore

/// The native messaging host and the new kinds (`save-kinds.md` 2.5 and 7.2).
@Suite("Host and the new kinds")
struct KindHostTests {
    func send(_ host: NativeHost, _ object: [String: Any]) throws -> [String: Any] {
        try Sample.jsonObject(host.handle(Sample.request(object)))
    }

    func code(_ reply: [String: Any]) -> String? { (reply["error"] as? [String: Any])?["code"] as? String }
    func message(_ reply: [String: Any]) -> String? { (reply["error"] as? [String: Any])?["message"] as? String }

    static func dataURL(_ type: String, _ data: Data) -> String { "data:\(type);base64," + data.base64EncodedString() }

    static func saveObject(_ kind: SaveKind, id: String = "01JF3K8V2Q9M4T7B5N1R6C0D8E", configure: (inout Save) -> Void = { _ in }) throws -> [String: Any] {
        var save = Sample.save(kind: kind, title: "Neon fox portrait")
        save.id = id
        configure(&save)
        return try Sample.saveObject(save)
    }

    func saveRequest(_ kind: SaveKind, files: [String: Any], configure: (inout Save) -> Void = { _ in }) throws -> [String: Any] {
        ["type": "save", "save": try Self.saveObject(kind, configure: configure), "files": files]
    }

    @Test("ping lists the kinds the host writes, without board")
    func pingKinds() throws {
        let library = try TempLibrary()
        let kinds = try #require(try send(library.host(), ["type": "ping"])["kinds"] as? [String])
        #expect(kinds == ["section", "image", "icon", "font", "colours", "link", "page", "motion", "post", "video", "prompt", "code"])
    }

    @Test("a prompt save writes prompt.txt and its results")
    func promptSave() throws {
        let library = try TempLibrary()
        let reply = try send(library.host(), saveRequest(.prompt, files: [
            "text": "a {subject} portrait\r\n",
            "results": [Self.dataURL("image/png", Sample.png), Self.dataURL("image/png", Sample.png)],
        ]) { $0.prompt = .init(tool: "midjourney", format: "text") })
        #expect(reply["ok"] as? Bool == true, "\(reply)")
        let item = try #require(library.store().existingSave(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", inSpace: "inspiration"))
        #expect(item.save.files?.text == "prompt.txt")
        #expect(item.save.files?.results == ["results/1.png", "results/2.png"])
        #expect(item.save.files?.preview == "results/1.png")
        #expect(item.save.prompt?.nextResult == 3)
        #expect(library.store().readSaveText(item) == "a {subject} portrait\n")
    }

    @Test("a code save in Swift writes code/snippet.swift")
    func codeSave() throws {
        let library = try TempLibrary()
        let reply = try send(library.host(), saveRequest(.code, files: ["text": "struct Card {}\n"]) { $0.code = .init(language: "swift", languageFrom: "page") })
        #expect(reply["ok"] as? Bool == true, "\(reply)")
        let item = try #require(library.store().existingSave(id: "01JF3K8V2Q9M4T7B5N1R6C0D8E", inSpace: "inspiration"))
        #expect(item.save.files?.text == "code/snippet.swift")
        #expect(FileManager.default.fileExists(atPath: item.folderURL.appendingPathComponent("code/snippet.swift").path))
    }

    @Test("a prompt without text and a board are bad_request")
    func refusedKinds() throws {
        let library = try TempLibrary()
        let host = library.host()
        let noText = try send(host, saveRequest(.prompt, files: [:]))
        #expect(code(noText) == "bad_request")
        #expect(message(noText) == "A prompt or code save needs its text.")
        #expect(code(try send(host, saveRequest(.code, files: ["text": "  "]))) == "bad_request")
        let board = try send(host, saveRequest(.board, files: [:]) { $0.board = .init() })
        #expect(code(board) == "bad_request")
        #expect(message(board) == "Boards are made in the CreativeVault app.")
        #expect(library.store().load().items.count == 13, "nothing was written")
    }

    @Test("results must be images of 20 MB or less, at most 12")
    func resultLimits() throws {
        let library = try TempLibrary()
        let host = library.host()
        func send(results: [String]) throws -> [String: Any] {
            try self.send(host, saveRequest(.prompt, files: ["text": "fox", "results": results]))
        }
        #expect(code(try send(results: [Self.dataURL("text/html", Data("<p>".utf8))])) == "bad_request")
        #expect(code(try send(results: [Self.dataURL("video/mp4", Data([0, 0, 0, 0x18]) + Data("ftypmp42".utf8))])) == "bad_request", "videos come later")
        #expect(code(try send(results: [Self.dataURL("image/png", Sample.png + Data(count: 20_000_000))])) == "too_big")
        let big = try send(results: [Self.dataURL("image/png", Sample.png + Data(count: 21_000_000))])
        #expect(code(big) == "too_big")
        #expect(message(big) == "A result is over 20 MB.", "the string save-kinds.md 6.1 fixes")
        let thirteen = try send(results: Array(repeating: Self.dataURL("image/png", Sample.png), count: 13))
        #expect(code(thirteen) == "too_big")
        #expect(message(thirteen) == "A save can carry at most 12 results.")
    }

    @Test("text over its limit is too_big")
    func textLimits() throws {
        let library = try TempLibrary()
        let host = library.host()
        let prompt = try send(host, saveRequest(.prompt, files: ["text": String(repeating: "a", count: 1_000_001)]))
        #expect(code(prompt) == "too_big")
        #expect(message(prompt) == "The prompt is over 1 MB.")
        let codeReply = try send(host, saveRequest(.code, files: ["text": String(repeating: "a", count: 2_000_001)]))
        #expect(code(codeReply) == "too_big")
        #expect(message(codeReply) == "The code is over 2 MB.")
        #expect(code(try send(host, saveRequest(.prompt, files: ["text": 3]))) == "bad_request")
    }

    @Test("the same id twice writes once, and a files key the host does not know is ignored")
    func idempotentAndUnknownKeys() throws {
        let library = try TempLibrary()
        let host = library.host()
        let request = try saveRequest(.prompt, files: ["text": "fox", "sparkles": "data:image/png;base64,AAAA"])
        let first = try send(host, request)
        let second = try send(host, request)
        #expect(first["ok"] as? Bool == true, "\(first)")
        #expect(second["path"] as? String == first["path"] as? String)
        #expect(library.store().load().items.count == 14)
    }
}
