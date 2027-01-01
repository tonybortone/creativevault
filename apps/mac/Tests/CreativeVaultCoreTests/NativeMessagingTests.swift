import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Native messaging framing")
struct FramingTests {
    /// Reads from an in memory buffer in small chunks, like a pipe would.
    final class Buffer {
        var data: Data
        let chunk: Int
        init(_ data: Data, chunk: Int = 3) { self.data = data; self.chunk = chunk }
        func read(_ count: Int) -> Data {
            let n = min(count, chunk, data.count)
            defer { data.removeFirst(n) }
            return data.prefix(n)
        }
    }

    @Test("length is a 32 bit little endian prefix")
    func frame() {
        let framed = MessageFraming.frame(Data(#"{"type":"ping"}"#.utf8))
        #expect([UInt8](framed.prefix(4)) == [15, 0, 0, 0])
        #expect(MessageFraming.length(fromHeader: Data([0x00, 0x01, 0x00, 0x00])) == 256)
    }

    @Test("reads several messages from one stream, then a clean end")
    func readsStream() throws {
        let stream = MessageFraming.frame(Data(#"{"type":"ping"}"#.utf8)) + MessageFraming.frame(Data(#"{"type":"listSpaces"}"#.utf8))
        let buffer = Buffer(stream)
        let reader = MessageReader { buffer.read($0) }
        #expect(try reader.next() == Data(#"{"type":"ping"}"#.utf8))
        #expect(try reader.next() == Data(#"{"type":"listSpaces"}"#.utf8))
        #expect(try reader.next() == nil)
    }

    @Test("a message cut short is an error")
    func truncated() {
        let buffer = Buffer(MessageFraming.frame(Data("{\"type\":\"ping\"}".utf8)).dropLast(3))
        let reader = MessageReader { buffer.read($0) }
        #expect(throws: MessageFramingError.truncated) { try reader.next() }
    }

    @Test("a message over 64 MiB is refused before it is read, and can be skipped")
    func tooBig() throws {
        var header = UInt32(MessageFraming.maxIncomingBytes + 1).littleEndian
        let buffer = Buffer(Data(bytes: &header, count: 4) + Data(count: 10) + MessageFraming.frame(Data("{}".utf8)), chunk: 1 << 20)
        let reader = MessageReader { buffer.read($0) }
        #expect(throws: MessageFramingError.tooBig(MessageFraming.maxIncomingBytes + 1)) { try reader.next() }
        #expect(throws: MessageFramingError.truncated) { try reader.discard(MessageFraming.maxIncomingBytes + 1) }
    }

    @Test("responses over 1 MB are refused, smaller ones are framed")
    func writer() throws {
        var out = Data()
        let writer = MessageWriter { out.append($0) }
        try writer.write(Data("{\"ok\":true}".utf8))
        #expect(out == MessageFraming.frame(Data("{\"ok\":true}".utf8)))
        #expect(throws: MessageFramingError.responseTooBig(MessageFraming.maxOutgoingBytes + 1)) {
            try writer.write(Data(count: MessageFraming.maxOutgoingBytes + 1))
        }
    }
}

@Suite("Native messaging host")
struct NativeHostTests {
    func send(_ host: NativeHost, _ object: [String: Any]) throws -> [String: Any] {
        try Sample.jsonObject(host.handle(Sample.request(object)))
    }

    func errorCode(_ response: [String: Any]) -> String? {
        (response["error"] as? [String: Any])?["code"] as? String
    }

    @Test("ping answers with the protocol version and records the extension")
    func ping() throws {
        let library = try TempLibrary()
        let response = try send(library.host(), ["type": "ping"])
        #expect(response["ok"] as? Bool == true)
        #expect(response["version"] as? String == "1")
        // Saving has no limit, so there is no count to report.
        #expect(response["freeSavesLeft"] == nil)
        let status = try #require(ExtensionStatus.load(from: library.support.appendingPathComponent("extension.json")))
        #expect(status.origin == "chrome-extension://abcdefghijklmnopabcdefghijklmnop/")
    }

    @Test("ping works before a library is chosen")
    func pingWithoutLibrary() throws {
        let library = try TempLibrary()
        let host = NativeHost(environment: HostEnvironment(
            libraryURL: { nil },
            saveLock: library.saveLock,
            extensionStatusURL: library.support.appendingPathComponent("extension.json")
        ))
        #expect(try send(host, ["type": "ping"])["ok"] as? Bool == true)
    }

    @Test("ping keeps the picker shortcut Chrome reports, and a ping without one keeps it")
    func pingShortcut() throws {
        let library = try TempLibrary()
        let url = library.support.appendingPathComponent("extension.json")
        _ = try send(library.host(), ["type": "ping", "shortcut": "⌥⇧S"])
        #expect(ExtensionStatus.load(from: url)?.shortcut == "⌥⇧S")
        _ = try send(library.host(), ["type": "ping"])
        #expect(ExtensionStatus.load(from: url)?.shortcut == "⌥⇧S")
        // Over 32 characters, or with a control character: ignored, and never an error.
        for ignored in [String(repeating: "x", count: 33), "⌥\u{0007}S", "⌃\n⇧C", "\u{007F}"] {
            let reply = try send(library.host(), ["type": "ping", "shortcut": ignored])
            #expect(reply["ok"] as? Bool == true)
            #expect(reply["error"] == nil)
            #expect(ExtensionStatus.load(from: url)?.shortcut == "⌥⇧S")
        }
        #expect(try send(library.host(), ["type": "ping", "shortcut": String(repeating: "x", count: 32)])["ok"] as? Bool == true)
        #expect(ExtensionStatus.load(from: url)?.shortcut == String(repeating: "x", count: 32))
    }

    @Test("an empty shortcut means none is set in Chrome, so the stored one is cleared")
    func pingClearsShortcut() throws {
        let library = try TempLibrary()
        let url = library.support.appendingPathComponent("extension.json")
        _ = try send(library.host(), ["type": "ping", "shortcut": "⌃⇧C"])
        #expect(ExtensionStatus.load(from: url)?.shortcut == "⌃⇧C")
        let reply = try send(library.host(), ["type": "ping", "shortcut": ""])
        #expect(reply["ok"] as? Bool == true)
        let status = try #require(ExtensionStatus.load(from: url))
        #expect(status.shortcut == nil)
        // Still recorded as seen, and the stored file has no shortcut key at all.
        #expect(status.origin == "chrome-extension://abcdefghijklmnopabcdefghijklmnop/")
        #expect(try !String(contentsOf: url, encoding: .utf8).contains("shortcut"))
        _ = try send(library.host(), ["type": "ping"])
        #expect(ExtensionStatus.load(from: url)?.shortcut == nil)
        _ = try send(library.host(), ["type": "ping", "shortcut": "⌃⇧C"])
        _ = try send(library.host(), ["type": "ping", "shortcut": "   "])
        #expect(ExtensionStatus.load(from: url)?.shortcut == nil)
    }

    @Test("createSpace makes a space like the app, with the next colour, never twice")
    func createSpace() throws {
        let library = try TempLibrary()
        let before = library.store().load().spaces
        let made = try send(library.host(), ["type": "createSpace", "name": "  Moodboard  "])
        #expect(made["ok"] as? Bool == true)
        #expect(made["created"] as? Bool == true)
        let space = try #require(made["space"] as? [String: Any])
        #expect(space["name"] as? String == "Moodboard")
        #expect(space["count"] as? Int == 0)
        #expect(space["colour"] as? String == SpaceColour.next(after: before.map(\.colour)).rawValue)
        let folder = try #require(space["folder"] as? String)
        #expect(library.store().spaceExists(folder))

        let again = try send(library.host(), ["type": "createSpace", "name": "moodboard"])
        #expect(again["created"] as? Bool == false)
        #expect((again["space"] as? [String: Any])?["folder"] as? String == folder)
        #expect(library.store().load().spaces.count == before.count + 1)
    }

    @Test("createSpace refuses an empty, long or control character name, and needs a library")
    func createSpaceRefuses() throws {
        let library = try TempLibrary()
        for name: Any in ["   ", String(repeating: "a", count: 101), "Mood\u{0007}board", 42] {
            #expect(errorCode(try send(library.host(), ["type": "createSpace", "name": name])) == "bad_request")
        }
        #expect(try send(library.host(), ["type": "createSpace", "name": String(repeating: "é", count: 100)])["created"] as? Bool == true)
        let host = NativeHost(environment: HostEnvironment(libraryURL: { nil }, saveLock: library.saveLock, extensionStatusURL: library.support.appendingPathComponent("extension.json")))
        #expect(errorCode(try send(host, ["type": "createSpace", "name": "Moodboard"])) == "library_missing")
    }

    @Test("open opens only the app's own links, exactly as the app writes them")
    func openLinks() throws {
        let library = try TempLibrary()
        let opened = Recorder()
        let host = NativeHost(environment: HostEnvironment(
            libraryURL: { library.root },
            saveLock: library.saveLock,
            extensionStatusURL: library.support.appendingPathComponent("extension.json"),
            openURL: { opened.add($0.absoluteString); return true }
        ))
        for link in ["creativevault://open", "creativevault://settings", "creativevault://save/01JD8ZK3Q2W4E5R6T7Y8V9M0PP"] {
            #expect(try send(host, ["type": "open", "url": link])["ok"] as? Bool == true)
        }
        #expect(opened.values.count == 3)
        // The host accepts exactly the three links in docs/messaging.md.
        for bad in ["https://example.com", "creativevault://save/not-a-ulid", "creativevault://open/extra", "CREATIVEVAULT://OPEN", "javascript:alert(1)", "creativevault://licence"] {
            #expect(errorCode(try send(host, ["type": "open", "url": bad])) == "bad_request")
        }
        #expect(errorCode(try send(host, ["type": "open"])) == "bad_request")
        #expect(opened.values.count == 3)
    }

    @Test("a valid link macOS does not take is write_failed; only a malformed request is bad_request")
    func openRefused() throws {
        let library = try TempLibrary()
        let refused = Recorder()
        let host = NativeHost(environment: HostEnvironment(
            libraryURL: { library.root },
            saveLock: library.saveLock,
            extensionStatusURL: library.support.appendingPathComponent("extension.json"),
            openURL: { refused.add($0.absoluteString); return false }
        ))
        for link in ["creativevault://open", "creativevault://settings", "creativevault://save/01JD8Z6Q4M3T9V2B7K5N1R8C0F"] {
            let reply = try send(host, ["type": "open", "url": link])
            #expect(reply["ok"] as? Bool == false)
            #expect(errorCode(reply) == "write_failed")
        }
        #expect(refused.values.count == 3)
        // Malformed: never handed to macOS.
        for bad in ["creativevault://save/01jd8z6q4m3t9v2b7k5n1r8c0f", "creativevault://open?x=1", "creativevault://open#top", "https://example.com"] {
            #expect(errorCode(try send(host, ["type": "open", "url": bad])) == "bad_request")
        }
        #expect(errorCode(try send(host, ["type": "open", "url": 42])) == "bad_request")
        #expect(refused.values.count == 3)
    }

    @Test("the same save sent twice gives one folder")
    func saveIsIdempotent() throws {
        let library = try TempLibrary()
        let request: [String: Any] = ["type": "save", "save": try Sample.saveObject(Sample.save(title: "Retried")), "files": ["html": "<section></section>"]]
        let first = try send(library.host(), request)
        let second = try send(library.host(), request)
        #expect(first["ok"] as? Bool == true)
        #expect(second["ok"] as? Bool == true)
        #expect(second["path"] as? String == first["path"] as? String)
        #expect(second["id"] as? String == "01JD8Y3ZQK7V4W2N6P8R0S1T2V")
        let matches = library.store().load().items.filter { $0.id == "01JD8Y3ZQK7V4W2N6P8R0S1T2V" }
        #expect(matches.count == 1)
        #expect(library.store().load().items.count == 14)
    }

    @Test("a save moved into a folder of its space is still found by id")
    func idempotentInsideFolder() throws {
        let library = try TempLibrary()
        let store = library.store()
        let item = try store.write(Sample.save(title: "Moved"))
        let folder = item.folderURL.deletingLastPathComponent().appendingPathComponent("heroes", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: item.folderURL, to: folder.appendingPathComponent(item.folderURL.lastPathComponent))
        let found = try #require(store.existingSave(id: item.id, inSpace: "inspiration"))
        #expect(found.subfolder == "heroes")
        #expect(store.existingSave(id: item.id, inSpace: "brand") == nil)
    }

    @Test("listSpaces returns name, folder, colour and count")
    func listSpaces() throws {
        let response = try send(TempLibrary().host(), ["type": "listSpaces"])
        #expect(response["ok"] as? Bool == true)
        let spaces = try #require(response["spaces"] as? [[String: Any]])
        #expect(spaces.count == 5)
        let first = try #require(spaces.first)
        #expect(first["name"] as? String == "Inspiration")
        #expect(first["folder"] as? String == "inspiration")
        #expect(first["colour"] as? String == "blue")
        #expect(first["count"] as? Int == 5)
        #expect(Set(first.keys) == ["name", "folder", "colour", "count"])
    }

    @Test("save writes the folder with its files")
    func save() throws {
        let library = try TempLibrary()
        let png = "data:image/png;base64," + Sample.png.base64EncodedString()
        let response = try send(library.host(), [
            "type": "save",
            "save": Sample.saveObject(Sample.save(title: "Hero from Chrome")),
            "files": ["screenshot": png, "preview": Sample.webpDataURL, "html": "<section></section>", "css": "section{}"],
        ])
        #expect(response["ok"] as? Bool == true, "\(response)")
        #expect(response["id"] as? String == "01JD8Y3ZQK7V4W2N6P8R0S1T2V")
        let path = try #require(response["path"] as? String)
        #expect(path.hasPrefix("spaces/inspiration/2026-11-13-hero-from-chrome-01JD8Y3ZQK7V4W2N6P8R0S1T2V") || path.hasPrefix("spaces/inspiration/2026-11-1"))
        let folder = library.root.appendingPathComponent(path)
        for file in ["save.json", "screenshot.png", "preview.webp", "code/index.html", "code/styles.css"] {
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent(file).path), "missing \(file)")
        }
        #expect(library.store().load().items.count == 14)
    }

    @Test("no_space for a space that is not in the library")
    func noSpace() throws {
        let library = try TempLibrary()
        let response = try send(library.host(), ["type": "save", "save": Sample.saveObject(Sample.save(space: "gone"))])
        #expect(errorCode(response) == "no_space")
        #expect(library.store().load().items.count == 13)
    }

    @Test("library_missing from listSpaces and save, before setup or when the folder is gone")
    func libraryMissing() throws {
        let library = try TempLibrary()
        for url in [nil, library.base.appendingPathComponent("does-not-exist")] as [URL?] {
            let host = NativeHost(environment: HostEnvironment(
                libraryURL: { url },
                saveLock: library.saveLock,
                extensionStatusURL: library.support.appendingPathComponent("extension.json")
            ))
            #expect(errorCode(try send(host, ["type": "listSpaces"])) == "library_missing")
            #expect(errorCode(try send(host, ["type": "save", "save": Sample.saveObject(Sample.save())])) == "library_missing")
        }
        #expect(library.store().load().items.count == 13)
    }

    @Test("too_big when the files are larger than the limit")
    func tooBig() throws {
        let library = try TempLibrary()
        let big = "data:image/png;base64," + (Sample.png + Data(count: 2048)).base64EncodedString()
        let response = try send(library.host(maxSaveBytes: 1024), ["type": "save", "save": Sample.saveObject(Sample.save()), "files": ["screenshot": big]])
        #expect(errorCode(response) == "too_big")
        #expect(library.store().load().items.count == 13)
    }

    @Test("write_failed when the disk refuses the write")
    func writeFailed() throws {
        let library = try TempLibrary()
        let space = library.root.appendingPathComponent("spaces/clients")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: space.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: space.path) }
        let response = try send(library.host(), ["type": "save", "save": Sample.saveObject(Sample.save(space: "clients"))])
        #expect(errorCode(response) == "write_failed")
    }

    @Test("bad_request for messages that are not part of the contract")
    func badRequests() throws {
        let host = try TempLibrary().host()
        #expect(errorCode(try Sample.jsonObject(host.handle(Data("nope".utf8)))) == "bad_request")
        #expect(errorCode(try send(host, ["type": "dance"])) == "bad_request")
        #expect(errorCode(try send(host, ["kind": "ping"])) == "bad_request")
        #expect(errorCode(try send(host, ["type": "save", "save": ["title": "missing fields"]])) == "bad_request")
        #expect(errorCode(try send(host, ["type": "save", "save": Sample.saveObject(Sample.save()), "files": ["screenshot": "not a data url"]])) == "bad_request")
    }

    @Test("data URLs, base64 or plain")
    func dataURLs() throws {
        let png = try DataURL.decode("data:image/png;base64," + Sample.png.base64EncodedString())
        #expect(png.mimeType == "image/png")
        #expect(png.blob.fileExtension == "png")
        #expect(png.data == Sample.png)
        let svg = try DataURL.decode("data:image/svg+xml,%3Csvg%3E%3C/svg%3E")
        #expect(String(decoding: svg.data, as: UTF8.self) == "<svg></svg>")
        #expect(svg.blob.fileExtension == "svg")
        #expect(throws: DataURL.DecodeError.notADataURL) { try DataURL.decode("https://example.com/a.png") }
    }

    @Test("each slot accepts only its own types, sizes and real file bytes")
    func strictSlots() throws {
        let png64 = Sample.png.base64EncodedString()
        // Scheme and base64 flag in any case.
        #expect(try DataURL.decode("DATA:image/PNG;BASE64," + png64, as: .screenshot).data == Sample.png)
        // Percent encoding decodes to the exact bytes, not to UTF8 text.
        let percent = "data:image/png," + Sample.png.map { String(format: "%%%02X", $0) }.joined()
        #expect(try DataURL.decode(percent, as: .favicon).data == Sample.png)
        #expect(throws: DataURL.DecodeError.badPercentEncoding) { try DataURL.decode("data:image/png,%8", as: .favicon) }
        // Stray characters in base64 are refused.
        #expect(throws: DataURL.DecodeError.badBase64) { try DataURL.decode("data:image/png;base64,iVBOR w0K!", as: .screenshot) }
        // A type the slot does not take.
        #expect(throws: DataURL.DecodeError.wrongType(slot: "screenshot", mimeType: "text/html")) {
            try DataURL.decode("data:text/html;base64," + Data("<script>".utf8).base64EncodedString(), as: .screenshot)
        }
        #expect(throws: DataURL.DecodeError.wrongType(slot: "favicon", mimeType: "image/svg+xml")) {
            try DataURL.decode("data:image/svg+xml,%3Csvg%3E%3C/svg%3E", as: .favicon)
        }
        #expect(throws: DataURL.DecodeError.wrongType(slot: "video", mimeType: "image/png")) { try DataURL.decode("data:image/png;base64," + png64, as: .video) }
        // Bytes that are not the declared type.
        #expect(throws: DataURL.DecodeError.contentMismatch(slot: "preview", mimeType: "image/webp")) {
            try DataURL.decode("data:image/webp;base64," + png64, as: .preview)
        }
        // Over the slot's size, refused from the encoded length.
        let bigIcon = "data:image/png;base64," + (Sample.png + Data(count: DataURL.Slot.favicon.maxBytes)).base64EncodedString()
        #expect(throws: DataURL.DecodeError.tooBig(slot: "favicon", limit: DataURL.Slot.favicon.maxBytes)) { try DataURL.decode(bigIcon, as: .favicon) }
        #expect(try DataURL.decode(Sample.webpDataURL, as: .preview).blob.fileExtension == "webp")
        #expect(try DataURL.decode("data:video/webm;base64," + Data([0x1A, 0x45, 0xDF, 0xA3, 0, 0]).base64EncodedString(), as: .video).blob.fileExtension == "webm")
    }

    @Test("bad files reply bad_request or too_big and write nothing")
    func badFiles() throws {
        let library = try TempLibrary()
        let host = library.host()
        func reply(_ files: Any) throws -> String? {
            try errorCode(send(host, ["type": "save", "save": Sample.saveObject(Sample.save()), "files": files]))
        }
        #expect(try reply(["screenshot": "data:text/html;base64,PHNjcmlwdD4="]) == "bad_request")
        #expect(try reply(["preview": "data:image/webp;base64," + Sample.png.base64EncodedString()]) == "bad_request")
        #expect(try reply(["screenshot": 42]) == "bad_request")
        #expect(try reply(["html": ["not": "text"]]) == "bad_request")
        #expect(try reply("not an object") == "bad_request")
        let bigIcon = "data:image/png;base64," + (Sample.png + Data(count: DataURL.Slot.favicon.maxBytes)).base64EncodedString()
        #expect(try reply(["favicon": bigIcon]) == "too_big")
        #expect(library.store().load().items.count == 13)
        #expect(library.store().load().items.count == 13)
    }

    @Test("file paths the client sends are ignored; the host sets its own")
    func clientPathsIgnored() throws {
        let library = try TempLibrary()
        var object = try Sample.saveObject(Sample.save(title: "Paths"))
        var source = object["source"] as? [String: Any] ?? [:]
        source["favicon"] = "../../../../etc/passwd"
        object["source"] = source
        object["files"] = ["preview": "/Users/someone/secret.png", "html": "../outside.html"]
        object["motion"] = ["video": "/Users/someone/movie.mp4"]
        let reply = try send(library.host(), ["type": "save", "save": object, "files": ["preview": Sample.webpDataURL]])
        let path = try #require(reply["path"] as? String)
        let json = try Sample.jsonObject(Data(contentsOf: library.root.appendingPathComponent(path).appendingPathComponent("save.json")))
        #expect((json["source"] as? [String: Any])?["favicon"] == nil)
        #expect((json["motion"] as? [String: Any])?["video"] == nil)
        #expect(json["files"] as? [String: String] == ["preview": "preview.webp"])
    }

    @Test("the host manifest Chrome reads")
    func manifest() throws {
        let library = try TempLibrary(copyFixture: false)
        let manifest = HostManifest(executable: URL(fileURLWithPath: "/Applications/CreativeVault.app/Contents/MacOS/creativevault-host"), extensionIDs: ["abcdefghijklmnopabcdefghijklmnop"])
        let object = try Sample.jsonObject(JSONEncoder().encode(manifest))
        #expect(object["name"] as? String == "com.designcheer.creativevault")
        #expect(object["type"] as? String == "stdio")
        #expect(object["path"] as? String == "/Applications/CreativeVault.app/Contents/MacOS/creativevault-host")
        #expect(object["allowed_origins"] as? [String] == ["chrome-extension://abcdefghijklmnopabcdefghijklmnop/"])

        let written = try manifest.install(home: library.base)
        #expect(written.first == HostManifest.chromeManifestURL(home: library.base))
        #expect(HostManifest.installed(home: library.base) == manifest)
        #expect(HostManifest.isValidExtensionID("abcdefghijklmnopabcdefghijklmnop"))
        #expect(!HostManifest.isValidExtensionID("ABCDEFGHIJKLMNOPABCDEFGHIJKLMNOP"))
    }

    @Test("the app lets in the unpacked extension, and the Chrome Web Store copy once its id is set")
    func extensionIDs() {
        let ids = HostInstaller.extensionIDs
        #expect(ids.first == HostInstaller.unpackedExtensionID)
        #expect(ids.allSatisfy(HostManifest.isValidExtensionID))
        #expect(Set(ids).count == ids.count)
        if let store = HostInstaller.storeExtensionID {
            #expect(ids == [HostInstaller.unpackedExtensionID, store])
        } else {
            #expect(ids == [HostInstaller.unpackedExtensionID])
        }
    }

    @Test("Dia gets the manifest in its own folder when that folder exists, and nothing when it does not")
    func diaManifest() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let manifest = HostManifest(executable: URL(fileURLWithPath: "/Applications/CreativeVault.app/Contents/MacOS/creativevault-host"), extensionIDs: ["mlpepodlbdlfobmbcnfmamochhhnohgg"])
        let dia = home.appendingPathComponent("Library/Application Support/Dia/User Data/NativeMessagingHosts/com.designcheer.creativevault.json")

        #expect(!(try manifest.install(home: home)).contains(dia))
        #expect(!FileManager.default.fileExists(atPath: dia.path))

        try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Application Support/Dia/User Data", isDirectory: true), withIntermediateDirectories: true)
        #expect(try manifest.install(home: home).contains(dia))
        #expect(HostManifest.destinations(home: home).contains(dia))
        #expect(try JSONFiles.read(HostManifest.self, from: dia) == manifest)
    }

    @Test("every browser in the list gets the manifest in its own folder once that folder exists, and before that when it is the capture browser", arguments: ChromiumBrowser.all)
    func browserManifest(browser: ChromiumBrowser) throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let support = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        let hostFile = support.appendingPathComponent(browser.folder).appendingPathComponent("NativeMessagingHosts/com.designcheer.creativevault.json")
        let written = HostManifest(executable: URL(fileURLWithPath: "/Applications/CreativeVault.app/Contents/MacOS/creativevault-host"), extensionIDs: ["mlpepodlbdlfobmbcnfmamochhhnohgg"])

        // Chrome's folder is always written; any other only once the browser has made its own.
        #expect(try written.install(home: home).contains(hostFile) == (browser == ChromiumBrowser.all[0]))
        try FileManager.default.createDirectory(at: support.appendingPathComponent(browser.folder, isDirectory: true), withIntermediateDirectories: true)
        #expect(try written.install(home: home).contains(hostFile))
        #expect(HostManifest.destinations(home: home).contains(hostFile))
        #expect(try JSONFiles.read(HostManifest.self, from: hostFile) == written)

        // The capture browser gets it before it has run once, and only Chrome's folder comes with it.
        let fresh = library.base.appendingPathComponent("fresh", isDirectory: true)
        let freshFile = fresh.appendingPathComponent("Library/Application Support").appendingPathComponent(browser.folder).appendingPathComponent("NativeMessagingHosts/com.designcheer.creativevault.json")
        let first = try written.install(home: fresh, captureBrowser: browser)
        #expect(first.contains(freshFile))
        #expect(first.count == (browser == ChromiumBrowser.all[0] ? 1 : 2))
        #expect(HostManifest.destinations(home: fresh, captureBrowser: browser) == first)
    }

    @Test("the capture browser gets the manifest before it has run once, and no other browser folder is made")
    func captureBrowserFirstRun() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let app = try fakeApp(in: library.base, named: "Applications/CreativeVault.app")
        let edgeBeta = try #require(ChromiumBrowser.all.first { $0.name == "Edge Beta" })
        let support = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        let edgeFile = support.appendingPathComponent("Microsoft Edge Beta/NativeMessagingHosts/com.designcheer.creativevault.json")

        #expect(try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: edgeBeta) == .installed([HostManifest.chromeManifestURL(home: home), edgeFile]))
        #expect(try JSONFiles.read(HostManifest.self, from: edgeFile).path == HostInstaller.helperURL(appExecutable: app).standardizedFileURL.path)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: support.path)) == ["Google", "Microsoft Edge Beta"])
        #expect(try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: edgeBeta) == .unchanged)
    }

    @Test("a capture browser whose folder is missing gets the manifest even when every other file is current")
    func captureBrowserAfterOthers() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let app = try fakeApp(in: library.base, named: "Applications/CreativeVault.app")
        let edgeBeta = try #require(ChromiumBrowser.all.first { $0.name == "Edge Beta" })
        let chromeFile = HostManifest.chromeManifestURL(home: home)
        let edgeFile = home.appendingPathComponent("Library/Application Support/Microsoft Edge Beta/NativeMessagingHosts/com.designcheer.creativevault.json")

        #expect(try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: nil) == .installed([chromeFile]))
        #expect(try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: nil) == .unchanged)
        #expect(try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: edgeBeta) == .installed([chromeFile, edgeFile]))
        #expect(try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: edgeBeta) == .unchanged)
    }

    /// Makes the folder of every browser in the list under `home`, with a file where the
    /// NativeMessagingHosts folder of each browser named in `broken` goes, so writing there fails.
    func makeEveryBrowserFolder(in home: URL, broken: [String]) throws {
        for (browser, hostFolder) in zip(ChromiumBrowser.all, HostManifest.browserDirectories(home: home)) {
            let profile = hostFolder.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
            if broken.contains(browser.name) {
                try Data().write(to: profile.appendingPathComponent("NativeMessagingHosts", isDirectory: false))
            }
        }
    }

    @Test("a browser folder that cannot be written does not stop the others, and is an error only when the capture browser may miss the host")
    func unwritableBrowserFolder() throws {
        let library = try TempLibrary(copyFixture: false)
        let app = try fakeApp(in: library.base, named: "Applications/CreativeVault.app")
        // The folders that cannot be written, the capture browser, and the browser the error names (nil: no error).
        let cases: [(broken: [String], capture: String?, error: String?)] = [
            (["Edge Beta"], "Edge Beta", "Edge Beta"),  // Edge reads only its own folder,
            (["Chrome"], "Edge", nil),                  // never Chrome's,
            (["Edge Beta"], "Chrome", nil),             // and another browser's folder is not the capture browser's.
            (["Chrome"], "Chrome", "Chrome"),
            (["Brave"], "Brave", nil),                  // Brave reads only Chrome's folder,
            (["Chrome"], "Opera", "Opera"),             // and so do Opera
            (["Arc"], "Arc", nil),                      // and Arc.
            (["Chrome"], "Arc", "Arc"),
            (["Vivaldi"], "Vivaldi", nil),              // With no file in its own folder, Vivaldi reads Chrome's.
            (["Vivaldi", "Chrome"], "Vivaldi", "Vivaldi"),
            (["Dia"], "Dia", "Dia"),                    // Not known for sure: both folders count.
            (["Chrome"], "Dia", "Dia"),
            (["Chrome"], nil, nil),                     // No browser to capture in.
        ]
        for (index, item) in cases.enumerated() {
            let home = library.base.appendingPathComponent("home\(index)", isDirectory: true)
            try makeEveryBrowserFolder(in: home, broken: item.broken)
            let capture = item.capture.flatMap { wanted in ChromiumBrowser.all.first { $0.name == wanted } }
            #expect(capture?.name == item.capture, "case \(index)")
            if let named = item.error {
                #expect(throws: HostInstaller.InstallError.writeFailed(named), "case \(index)") {
                    try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: capture)
                }
            } else {
                let outcome = try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: capture)
                let kept = HostManifest.destinations(home: home).filter { FileManager.default.fileExists(atPath: $0.path) }
                #expect(outcome == .installed(kept), "case \(index)")
            }
            for (browser, hostFolder) in zip(ChromiumBrowser.all, HostManifest.browserDirectories(home: home)) {
                let hostFile = hostFolder.appendingPathComponent("com.designcheer.creativevault.json")
                #expect(FileManager.default.fileExists(atPath: hostFile.path) == !item.broken.contains(browser.name), "case \(index), \(browser.name)")
            }
        }

        // `install` names every folder it could not write, in list order, and still writes the rest.
        let both = library.base.appendingPathComponent("both", isDirectory: true)
        try makeEveryBrowserFolder(in: both, broken: ["Edge Beta", "Arc"])
        do {
            try HostManifest(executable: URL(fileURLWithPath: "/Applications/CreativeVault.app/Contents/MacOS/creativevault-host"), extensionIDs: [HostInstaller.unpackedExtensionID]).install(home: both)
            Issue.record("a folder that cannot be written is an error")
        } catch let failed as HostManifest.WriteError {
            #expect(failed.failures.map(\.browser.name) == ["Arc", "Edge Beta"])
            #expect(failed.written.count == ChromiumBrowser.all.count - 2)
        }
        #expect(HostInstaller.InstallError.writeFailed("Arc").localizedDescription
            == "CreativeVault couldn\u{2019}t connect to Arc. Quit and reopen the app. If that doesn\u{2019}t help, install it again.")
        #expect(HostInstaller.InstallError.temporaryLocation("/Volumes/CreativeVault").localizedDescription
            == "Move CreativeVault to your Applications folder, then open it again. Your browser can\u{2019}t reach it while it runs from a disk image or a temporary copy.")
    }

    /// Makes `folder` read only, as a folder another installer took over is. The closure makes it
    /// writable again, so the test can clean up.
    func lockFolder(_ folder: URL) throws -> () -> Void {
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        return { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
    }

    @Test("a file left in a folder the app can no longer write counts: an old or unreadable one the capture browser reads is an error, one that reaches the app is not", .enabled(if: getuid() != 0))
    func filesLeftInLockedFolders() throws {
        let library = try TempLibrary(copyFixture: false)
        let app = try fakeApp(in: library.base, named: "Applications/CreativeVault.app")
        let current = HostManifest(executable: HostInstaller.helperURL(appExecutable: app), extensionIDs: HostInstaller.extensionIDs)
        let old = try JSONFiles.encoder().encode(HostManifest(executable: URL(fileURLWithPath: "/Applications/Old/CreativeVault.app/Contents/MacOS/creativevault-host"), extensionIDs: HostInstaller.extensionIDs))
        // The same host and ids, so it reaches the app: only the description and an extra id differ.
        var sameHost = current
        sameHost.description = "CreativeVault"
        sameHost.allowed_origins.append("chrome-extension://abcdefghijklmnopabcdefghijklmnop/")
        let met = try JSONFiles.encoder().encode(sameHost)
        let unreadable = Data("not a manifest".utf8)
        // The capture browser, the browser whose folder is locked, the file left in it (nil: none),
        // and the browser the error names (nil: no error).
        let cases: [(capture: String, locked: String, left: Data?, error: String?)] = [
            ("Vivaldi", "Vivaldi", old, "Vivaldi"),        // Vivaldi reads the old file first and never gets to Chrome's,
            ("Vivaldi", "Vivaldi", unreadable, "Vivaldi"), // and a file it cannot read stops it too,
            ("Vivaldi", "Vivaldi", nil, nil),              // but with nothing there it reads Chrome's.
            ("Vivaldi", "Vivaldi", met, nil),
            ("Vivaldi", "Chrome", old, nil),               // Its own folder gets the current file, which it reads first.
            ("Edge", "Edge", old, "Edge"),                 // Edge reads only its own folder,
            ("Edge", "Edge", met, nil),
            ("Edge", "Chrome", old, nil),                  // never Chrome's.
            ("Chrome", "Chrome", old, "Chrome"),
            ("Chrome", "Chrome", met, nil),
            ("Brave", "Brave", old, nil),                  // Brave reads only Chrome's folder,
            ("Brave", "Chrome", old, "Brave"),
            ("Arc", "Chrome", old, "Arc"),                 // and so do Arc
            ("Opera", "Chrome", unreadable, "Opera"),      // and Opera.
            ("Dia", "Dia", old, "Dia"),                    // Not known for sure: both folders count.
            ("Dia", "Chrome", old, "Dia"),
        ]
        for (index, item) in cases.enumerated() {
            let home = library.base.appendingPathComponent("home\(index)", isDirectory: true)
            try makeEveryBrowserFolder(in: home, broken: [])
            let capture = try #require(ChromiumBrowser.all.first { $0.name == item.capture })
            let locked = try #require(ChromiumBrowser.all.first { $0.name == item.locked })
            let lockedFile = HostManifest.manifestURL(for: locked, home: home)
            try FileManager.default.createDirectory(at: lockedFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let left = item.left { try left.write(to: lockedFile) }
            // Every other folder should get the current file, with the ids Chrome's file had before
            // kept, as always.
            var expected = current
            for origin in HostManifest.installed(home: home)?.allowed_origins ?? [] where !expected.allowed_origins.contains(origin) {
                expected.allowed_origins.append(origin)
            }
            let unlock = try lockFolder(lockedFile.deletingLastPathComponent())
            defer { unlock() }
            if let named = item.error {
                #expect(throws: HostInstaller.InstallError.writeFailed(named), "case \(index)") {
                    try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: capture)
                }
            } else {
                let outcome = try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: capture)
                #expect(outcome == .installed(HostManifest.destinations(home: home).filter { $0 != lockedFile }), "case \(index)")
            }
            // The locked folder keeps what it had.
            #expect((try? Data(contentsOf: lockedFile)) == item.left, "case \(index)")
            for file in HostManifest.destinations(home: home) where file != lockedFile {
                #expect((try? JSONFiles.read(HostManifest.self, from: file)) == expected, "case \(index), \(file.path)")
            }
        }
    }

    @Test("a manifest left unreadable in a folder the app can write is replaced by a readable one", .enabled(if: getuid() != 0))
    func unreadableManifestIsReplaced() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let app = try fakeApp(in: library.base, named: "Applications/CreativeVault.app")
        let chrome = ChromiumBrowser.all[0]
        let file = HostManifest.chromeManifestURL(home: home)
        let current = HostManifest(executable: HostInstaller.helperURL(appExecutable: app), extensionIDs: HostInstaller.extensionIDs)
        try JSONFiles.write(current, to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        #expect(throws: (any Error).self) { try JSONFiles.read(HostManifest.self, from: file) }

        #expect(try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: chrome) == .installed([file]))
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o644)
        #expect(try JSONFiles.read(HostManifest.self, from: file) == current)
        #expect(try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: chrome) == .unchanged)
    }

    /// Runs /bin/chmod, for the access rules FileManager cannot set. Returns its exit status.
    @discardableResult
    func chmod(_ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/chmod")
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    @Test("a file the app writes that the browser still cannot read, under a folder rule that denies reading, is an error", .enabled(if: getuid() != 0))
    func unreadableAfterWriting() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let app = try fakeApp(in: library.base, named: "Applications/CreativeVault.app")
        let file = HostManifest.chromeManifestURL(home: home)
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Every file made in the folder takes a rule that denies reading it, whatever its mode.
        try #require(try chmod(["+a", "\(NSUserName()) deny read,file_inherit", folder.path]) == 0)
        defer {
            _ = try? chmod(["-N", file.path])
            _ = try? chmod(["-N", folder.path])
        }

        #expect(throws: HostInstaller.InstallError.writeFailed("Chrome")) {
            try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: ChromiumBrowser.all[0])
        }
        // The write itself went through: it is the check after it that finds the file unreadable.
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(throws: (any Error).self) { try JSONFiles.read(HostManifest.self, from: file) }
    }

    @Test("a browser reaches the app through a file with the same name, path, type and ids; the description and extra ids do not matter")
    func manifestIsMet() {
        let wanted = HostManifest(executable: URL(fileURLWithPath: "/Applications/CreativeVault.app/Contents/MacOS/creativevault-host"), extensionIDs: [HostInstaller.unpackedExtensionID])
        var other = wanted
        other.description = "CreativeVault"
        other.allowed_origins.insert("chrome-extension://abcdefghijklmnopabcdefghijklmnop/", at: 0)
        #expect(wanted.isMet(by: wanted))
        #expect(wanted.isMet(by: other))
        var moved = wanted
        moved.path = "/Applications/Old/CreativeVault.app/Contents/MacOS/creativevault-host"
        var withoutUs = wanted
        withoutUs.allowed_origins = ["chrome-extension://abcdefghijklmnopabcdefghijklmnop/"]
        var renamed = wanted
        renamed.name = "com.example.other"
        var wrongType = wanted
        wrongType.type = "socket"
        for file in [moved, withoutUs, renamed, wrongType] {
            #expect(!wanted.isMet(by: file))
        }
    }

    /// A fake `CreativeVault.app/Contents/MacOS` with both executables in it.
    func fakeApp(in base: URL, named name: String) throws -> URL {
        let macOS = base.appendingPathComponent("\(name)/Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        for file in ["CreativeVault", "creativevault-host"] {
            let url = macOS.appendingPathComponent(file)
            try Data("#!/bin/sh\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        return macOS.appendingPathComponent("CreativeVault")
    }

    @Test("the app's launch path installs the manifest into a temporary home, and rewrites it when the app moves")
    func appInstallsManifest() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let app = try fakeApp(in: library.base, named: "First/CreativeVault.app")

        let first = try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: nil)
        #expect(first == .installed([HostManifest.chromeManifestURL(home: home)]))
        let installed = try #require(HostManifest.installed(home: home))
        #expect(installed.path == HostInstaller.helperURL(appExecutable: app).path)
        #expect(installed.allowed_origins == HostInstaller.extensionIDs.map { "chrome-extension://\($0)/" })
        #expect(installed.allowed_origins.first == "chrome-extension://mlpepodlbdlfobmbcnfmamochhhnohgg/")

        #expect(try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: nil) == .unchanged)

        let moved = try fakeApp(in: library.base, named: "Applications/CreativeVault.app")
        #expect(try HostInstaller.ensureInstalled(appExecutable: moved, home: home, captureBrowser: nil) != .unchanged)
        #expect(HostManifest.installed(home: home)?.path == HostInstaller.helperURL(appExecutable: moved).path)
    }

    @Test("a translocated app writes no manifest and asks to be moved to Applications")
    func translocated() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let app = try fakeApp(in: library.base, named: "AppTranslocation/0A1B2C/d/CreativeVault.app")
        #expect(HostInstaller.isTemporaryLocation(app))
        #expect(throws: HostInstaller.InstallError.temporaryLocation(app.path)) {
            try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: nil)
        }
        #expect(HostManifest.installed(home: home) == nil)
        #expect(!HostInstaller.isTemporaryLocation(try fakeApp(in: library.base, named: "Applications/CreativeVault.app")))
    }

    @Test("ids added by the install script are kept, and a missing helper is an error")
    func installKeepsIDsAndNeedsHelper() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let app = try fakeApp(in: library.base, named: "CreativeVault.app")
        try HostManifest(executable: URL(fileURLWithPath: "/old/creativevault-host"), extensionIDs: ["abcdefghijklmnopabcdefghijklmnop"]).install(home: home)
        try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: nil)
        #expect(Set(HostManifest.installed(home: home)?.allowed_origins ?? []) == Set(
            (HostInstaller.extensionIDs + ["abcdefghijklmnopabcdefghijklmnop"]).map { "chrome-extension://\($0)/" }
        ))

        try FileManager.default.removeItem(at: HostInstaller.helperURL(appExecutable: app))
        #expect(throws: HostInstaller.InstallError.self) { try HostInstaller.ensureInstalled(appExecutable: app, home: home, captureBrowser: nil) }
    }
}

/// Runs the real `creativevault-host` binary over pipes, the way Chrome does.
@Suite("Host executable")
struct HostExecutableTests {
    static let binary = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent(".build/debug/creativevault-host")

    @Test("answers framed messages on stdout", .enabled(if: FileManager.default.isExecutableFile(atPath: binary.path)))
    func endToEnd() throws {
        let library = try TempLibrary()
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = ["chrome-extension://abcdefghijklmnopabcdefghijklmnop/"]
        process.environment = ["CREATIVEVAULT_LIBRARY": library.root.path, "CREATIVEVAULT_SUPPORT_DIR": library.support.path]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()

        input.fileHandleForWriting.write(MessageFraming.frame(Data(#"{"type":"ping"}"#.utf8)))
        input.fileHandleForWriting.write(MessageFraming.frame(Data(#"{"type":"listSpaces"}"#.utf8)))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()

        let reader = MessageReader(handle: output.fileHandleForReading)
        let ping = try Sample.jsonObject(try #require(try reader.next()))
        #expect(ping["version"] as? String == "1")
        let spaces = try Sample.jsonObject(try #require(try reader.next()))
        #expect((spaces["spaces"] as? [Any])?.count == 5)
        #expect(try reader.next() == nil)
        #expect(process.terminationStatus == 0)
        #expect(FileManager.default.fileExists(atPath: library.support.appendingPathComponent("extension.json").path))
    }

    /// Runs the binary with these arguments and returns its exit status and standard output.
    func run(_ arguments: [String]) throws -> (status: Int32, output: Data) {
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }

    @Test("--print-manifest with no ids lets in the ids the app does, and refuses one that is not an id", .enabled(if: FileManager.default.isExecutableFile(atPath: binary.path)))
    func printManifest() throws {
        let defaults = try run(["--print-manifest"])
        #expect(defaults.status == 0)
        let manifest = try JSONDecoder().decode(HostManifest.self, from: defaults.output)
        #expect(manifest.allowed_origins == HostInstaller.extensionIDs.map { "chrome-extension://\($0)/" })

        let given = try run(["--print-manifest", "abcdefghijklmnopabcdefghijklmnop"])
        #expect(given.status == 0)
        #expect(try JSONDecoder().decode(HostManifest.self, from: given.output).allowed_origins == ["chrome-extension://abcdefghijklmnopabcdefghijklmnop/"])

        #expect(try run(["--print-manifest", "not-an-id"]).status == 1)
    }

    /// Runs `creativevault-host --install` with `CREATIVEVAULT_HOME` at `home`, and HOME and
    /// CFFIXED_USER_HOME at `decoy`: nothing can reach the real home folder, and the test can tell
    /// whether the host wrote under CREATIVEVAULT_HOME.
    func runInstall(home: URL, decoy: URL) throws -> (status: Int32, printed: [String], said: [String]) {
        try FileManager.default.createDirectory(at: decoy, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = ["--install"]
        process.environment = ["CREATIVEVAULT_HOME": home.path, "HOME": decoy.path, "CFFIXED_USER_HOME": decoy.path]
        let output = Pipe()
        let complaints = Pipe()
        process.standardOutput = output
        process.standardError = complaints
        try process.run()
        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let said = String(decoding: complaints.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, printed.split(separator: "\n").map(String.init), said.split(separator: "\n").map(String.init))
    }

    /// Makes the folder of every browser in the list under `home`, with a file where the
    /// NativeMessagingHosts folder of each browser named in `broken` goes.
    func makeBrowserFolders(in home: URL, broken: [String]) throws {
        for (browser, hostFolder) in zip(ChromiumBrowser.all, HostManifest.browserDirectories(home: home)) {
            let profile = hostFolder.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
            if broken.contains(browser.name) { try Data().write(to: profile.appendingPathComponent("NativeMessagingHosts", isDirectory: false)) }
        }
    }

    @Test("--install writes every browser folder under CREATIVEVAULT_HOME, one line each, and exits 0", .enabled(if: FileManager.default.isExecutableFile(atPath: binary.path)))
    func installWritesEveryFolder() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let decoy = library.base.appendingPathComponent("decoy", isDirectory: true)
        try makeBrowserFolders(in: home, broken: [])
        let result = try runInstall(home: home, decoy: decoy)

        #expect(result.status == 0)
        #expect(result.printed == HostManifest.destinations(home: home).map { "Wrote \($0.path)" })
        #expect(result.printed.count == ChromiumBrowser.all.count)
        #expect(result.said.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: decoy.appendingPathComponent("Library").path))
    }

    @Test("--install writes every browser folder it can, then names each one it could not on a line of its own", .enabled(if: FileManager.default.isExecutableFile(atPath: binary.path)))
    func installReportsEachFolder() throws {
        let library = try TempLibrary(copyFixture: false)
        let home = library.base.appendingPathComponent("home", isDirectory: true)
        let decoy = library.base.appendingPathComponent("decoy", isDirectory: true)
        try makeBrowserFolders(in: home, broken: ["Arc", "Edge Beta"])
        let result = try runInstall(home: home, decoy: decoy)

        #expect(result.status == 1)
        #expect(result.printed.count == ChromiumBrowser.all.count - 2)
        #expect(result.printed.allSatisfy { $0.hasPrefix("Wrote \(home.path)/") })
        #expect(result.said.count == 2)
        #expect(result.said.first?.hasPrefix("Could not write the manifest for Arc: ") == true)
        #expect(result.said.last?.hasPrefix("Could not write the manifest for Edge Beta: ") == true)
        #expect(!FileManager.default.fileExists(atPath: decoy.appendingPathComponent("Library").path))
    }
}

@Suite("Host favicons")
struct HostFaviconTests {
    @Test("files.favicon is written next to save.json and source.favicon points at it")
    func favicon() throws {
        let library = try TempLibrary()
        let png = "data:image/png;base64," + Sample.png.base64EncodedString()
        let reply = try Sample.jsonObject(library.host().handle(Sample.request([
            "type": "save", "save": Sample.saveObject(Sample.save(title: "With icon")), "files": ["favicon": png, "preview": png],
        ])))
        let path = try #require(reply["path"] as? String)
        let folder = library.root.appendingPathComponent(path)
        let json = try Sample.jsonObject(Data(contentsOf: folder.appendingPathComponent("save.json")))
        #expect((json["source"] as? [String: Any])?["favicon"] as? String == "favicon.png")
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("favicon.png").path))
        let item = try #require(library.store().existingSave(id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V", inSpace: "inspiration"))
        #expect(item.faviconURL?.lastPathComponent == "favicon.png")
    }
}

/// Contract 9005f91: the original image and the page's font files.
@Suite("Host images and fonts")
struct HostImageFontTests {
    func send(_ host: NativeHost, _ files: Any) throws -> [String: Any] {
        try Sample.jsonObject(host.handle(Sample.request([
            "type": "save", "save": Sample.saveObject(Sample.save(title: "Original")), "files": files,
        ])))
    }

    func code(_ reply: [String: Any]) -> String? { (reply["error"] as? [String: Any])?["code"] as? String }

    static func dataURL(_ type: String, _ data: Data) -> String { "data:\(type);base64," + data.base64EncodedString() }
    static let woff2 = Data("wOF2".utf8) + Data(count: 60)
    static let woff = Data("wOFF".utf8) + Data(count: 60)
    static let ttf = Data([0, 1, 0, 0]) + Data(count: 60)
    static let otf = Data("OTTO".utf8) + Data(count: 60)
    /// An `ftyp` box whose major brand is mif1 and whose compatible brands include avif.
    static let avif = Data([0, 0, 0, 0x1C]) + Data("ftypmif1".utf8) + Data(count: 4) + Data("mif1avifmiaf".utf8)
    static let svg = Data("<?xml version=\"1.0\"?>\n<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"4\" height=\"4\"></svg>".utf8)

    @Test("files.image is written as image.<ext>, files.fonts under fonts/, and save.json lists both")
    func writesImageAndFonts() throws {
        let library = try TempLibrary()
        let reply = try send(library.host(), [
            "image": Self.dataURL("image/png", Sample.png),
            "preview": Sample.webpDataURL,
            "fonts": [
                ["name": "Inter-SemiBold.woff2", "data": Self.dataURL("font/woff2", Self.woff2)],
                ["name": "Mono.ttf", "data": Self.dataURL("font/ttf", Self.ttf)],
            ],
        ])
        let path = try #require(reply["path"] as? String, "\(reply)")
        let folder = library.root.appendingPathComponent(path)
        let json = try Sample.jsonObject(Data(contentsOf: folder.appendingPathComponent("save.json")))
        let files = try #require(json["files"] as? [String: Any])
        #expect(files["image"] as? String == "image.png")
        #expect(files["fonts"] as? [String] == ["fonts/Inter-SemiBold.woff2", "fonts/Mono.ttf"])
        #expect(try Data(contentsOf: folder.appendingPathComponent("image.png")) == Sample.png)
        #expect(try Data(contentsOf: folder.appendingPathComponent("fonts/Inter-SemiBold.woff2")) == Self.woff2)
        #expect(try Data(contentsOf: folder.appendingPathComponent("fonts/Mono.ttf")) == Self.ttf)

        let item = try #require(library.store().existingSave(id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V", inSpace: "inspiration"))
        #expect(item.imageURL?.lastPathComponent == "image.png")
        #expect(item.previewURL?.lastPathComponent == "image.png")
        #expect(item.fontURLs.map(\.lastPathComponent) == ["Inter-SemiBold.woff2", "Mono.ttf"])
        #expect(library.store().load().items.count == 14)
    }

    @Test("every web image type the contract lists is taken, with its own extension")
    func imageTypes() throws {
        let cases: [(String, Data, String)] = [
            ("image/png", Sample.png, "png"),
            ("image/jpeg", Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]), "jpg"),
            ("image/gif", Data("GIF89a".utf8) + Data(count: 8), "gif"),
            ("image/webp", Data("RIFF".utf8) + Data(count: 4) + Data("WEBP".utf8), "webp"),
            ("image/avif", Self.avif, "avif"),
            ("image/svg+xml", Self.svg, "svg"),
            ("image/x-icon", Data([0, 0, 1, 0, 1, 0]), "ico"),
            ("image/vnd.microsoft.icon", Data([0, 0, 1, 0, 1, 0]), "ico"),
        ]
        for (type, data, ext) in cases {
            #expect(try DataURL.decode(Self.dataURL(type, data), as: .image).blob.fileExtension == ext, "\(type)")
        }
        // SVG sent as percent encoded text, with a byte order mark.
        let plain = "data:image/svg+xml,%EF%BB%BF%3Csvg%20xmlns%3D%22http://www.w3.org/2000/svg%22%3E%3C/svg%3E"
        #expect(try DataURL.decode(plain, as: .image).mimeType == "image/svg+xml")
    }

    @Test("an image that is not what it says is bad_request; over 20 MB is too_big; nothing is written")
    func badImages() throws {
        let library = try TempLibrary()
        let host = library.host()
        #expect(code(try send(host, ["image": Self.dataURL("image/svg+xml", Data("<html><body><svg></svg></body></html>".utf8))])) == "bad_request")
        #expect(code(try send(host, ["image": Self.dataURL("image/avif", Sample.png)])) == "bad_request")
        #expect(code(try send(host, ["image": Self.dataURL("image/avif", Data([0, 0, 0, 0x14]) + Data("ftypheic".utf8) + Data(count: 8))])) == "bad_request")
        #expect(code(try send(host, ["image": Self.dataURL("text/html", Data("<p>".utf8))])) == "bad_request")
        #expect(code(try send(host, ["image": Self.dataURL("image/tiff", Data([0x49, 0x49, 0x2A, 0]))])) == "bad_request")
        #expect(code(try send(host, ["image": 42])) == "bad_request")
        let reply = try send(host, ["image": Self.dataURL("image/png", Sample.png + Data(count: DataURL.Slot.image.maxBytes))])
        #expect(code(reply) == "too_big")
        #expect(((reply["error"] as? [String: Any])?["message"] as? String)?.contains("20 MB") == true)
        #expect(library.store().load().items.count == 13)
        #expect(library.store().load().items.count == 13)
    }

    @Test("ten fonts of every type, with names up to 100 characters, are taken")
    func fontLimits() throws {
        let long = String(repeating: "a", count: 94) + ".woff2"
        var fonts: [[String: String]] = [
            ["name": long, "data": Self.dataURL("font/woff2", Self.woff2)],
            ["name": "Body.woff", "data": Self.dataURL("font/woff", Self.woff)],
            ["name": "Display.otf", "data": Self.dataURL("font/otf", Self.otf)],
            ["name": "TrueType outlines.otf", "data": Self.dataURL("font/otf", Self.ttf)],
        ]
        fonts += (0..<6).map { ["name": "Weight \($0)00.TTF", "data": Self.dataURL("font/ttf", Self.ttf)] }
        let payload = try NativeHost.files(from: ["fonts": fonts])
        #expect(payload.fonts.count == 10)
        #expect(payload.fonts[long] != nil)
        #expect(payload.byteCount == 10 * 64)
    }

    @Test("font names outside the rules, wrong types and bad bytes are bad_request; too many or too large is too_big")
    func badFonts() throws {
        let library = try TempLibrary()
        let host = library.host()
        let woff2 = Self.dataURL("font/woff2", Self.woff2)
        func reply(_ fonts: Any) throws -> String? { code(try send(host, ["fonts": fonts])) }

        let badNames = [
            "../escape.woff2", "a/b.woff2", "a\\b.woff2", ".hidden.woff2", "font.exe", "font", ".woff2",
            "a:b.woff2", "line\nbreak.woff2", "", String(repeating: "a", count: 95) + ".woff2",
        ]
        for name in badNames {
            #expect(try reply([["name": name, "data": woff2]]) == "bad_request", "\(name)")
        }
        // The same name twice, even in another case or normalisation.
        #expect(try reply([["name": "Inter.woff2", "data": woff2], ["name": "inter.WOFF2", "data": woff2]]) == "bad_request")
        #expect(try reply([["name": "Caf\u{E9}.woff2", "data": woff2], ["name": "Cafe\u{301}.woff2", "data": woff2]]) == "bad_request")
        // The type follows the name, and the bytes follow the type.
        #expect(try reply([["name": "Inter.woff2", "data": Self.dataURL("font/ttf", Self.ttf)]]) == "bad_request")
        #expect(try reply([["name": "Inter.woff2", "data": Self.dataURL("font/woff2", Self.ttf)]]) == "bad_request")
        #expect(try reply([["name": "Inter.woff2", "data": Self.dataURL("application/octet-stream", Self.woff2)]]) == "bad_request")
        // Not a list of { name, data }.
        #expect(try reply(["Inter.woff2"]) == "bad_request")
        #expect(try reply(["name": "Inter.woff2", "data": woff2]) == "bad_request")
        #expect(try reply([["name": "Inter.woff2"]]) == "bad_request")
        #expect(try reply([["name": 7, "data": woff2]]) == "bad_request")
        // Eleven fonts, or one over 5 MB.
        #expect(try reply((0..<11).map { ["name": "F\($0).woff2", "data": woff2] }) == "too_big")
        let big = Self.dataURL("font/woff2", Self.woff2 + Data(count: DataURL.Slot.font.maxBytes))
        #expect(try reply([["name": "Big.woff2", "data": big]]) == "too_big")

        #expect(library.store().load().items.count == 13)
        #expect(library.store().load().items.count == 13)
    }

    @Test("the image and the fonts count toward the size limit of a whole save")
    func totalLimit() throws {
        let library = try TempLibrary()
        let fonts = [["name": "A.woff2", "data": Self.dataURL("font/woff2", Self.woff2 + Data(count: 2048))]]
        #expect(code(try send(library.host(maxSaveBytes: 1024), ["fonts": fonts])) == "too_big")
        #expect(code(try send(library.host(maxSaveBytes: 1024), ["image": Self.dataURL("image/png", Sample.png + Data(count: 2048))])) == "too_big")
        #expect(library.store().load().items.count == 13)
    }
}

/// Collects values from a Sendable closure in a test.
final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    func add(_ value: String) { lock.lock(); stored.append(value); lock.unlock() }
    var values: [String] { lock.lock(); defer { lock.unlock() }; return stored }
}
