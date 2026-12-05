import Foundation
import Testing
@testable import CreativeVaultCore

/// Pictures as an AI app gets them (DESIGN item 7): small PNG, JPEG, GIF and WebP files as
/// they are, everything else drawn again at most 1568 pixels.
@Suite("MCP pictures")
struct MCPPicturesTests {
    let fixture: MCPFixture

    init() throws {
        fixture = try MCPFixture()
    }

    func file(_ name: String, _ data: Data) throws -> URL {
        try fixture.put("pictures/\(name)", data)
        return fixture.root.appendingPathComponent("pictures/\(name)")
    }

    @Test("a small PNG goes as it is")
    func smallPNG() throws {
        let data = Pictures.make(width: 400, height: 300)
        let picture = try #require(MCPPictures.prepare(try file("small.png", data)))
        #expect(picture.mimeType == "image/png")
        #expect(picture.data == data)
    }

    @Test("an oversize PNG becomes a JPEG at most 1568 pixels")
    func oversizePNG() throws {
        let picture = try #require(MCPPictures.prepare(try file("big.png", Pictures.make(width: 3200, height: 1600))))
        #expect(picture.mimeType == "image/jpeg")
        let size = try #require(Pictures.size(picture.data))
        #expect(size.width == 1568 && size.height == 784)
    }

    @Test("a large picture with transparency stays a PNG")
    func transparent() throws {
        let picture = try #require(MCPPictures.prepare(try file("clear.png", Pictures.make(width: 2000, height: 500, alpha: true))))
        #expect(picture.mimeType == "image/png")
        #expect(Pictures.size(picture.data)?.width == 1568)
    }

    @Test("a TIFF is drawn again as a JPEG, even when small")
    func tiff() throws {
        let picture = try #require(MCPPictures.prepare(try file("scan.tiff", Pictures.make(width: 300, height: 200, type: "public.tiff"))))
        #expect(picture.mimeType == "image/jpeg")
        #expect(Pictures.size(picture.data).map { [$0.width, $0.height] } == [300, 200])
    }

    @Test("what ImageIO cannot read is left out")
    func unreadable() throws {
        #expect(MCPPictures.prepare(try file("logo.svg", Data(#"<svg xmlns="http://www.w3.org/2000/svg"/>"#.utf8))) == nil)
        #expect(MCPPictures.prepare(try file("fake.png", Data("not a picture".utf8))) == nil)
    }

    @Test("the order: preview, image, screenshot, results, board; each once; only inside the save folder")
    func candidates() throws {
        let folder = "spaces/inspiration/2026-11-20-many-01P"
        try fixture.save("inspiration", "2026-11-20-many-01P", [
            "id": "01P", "kind": "board", "title": "Many", "createdAt": "2026-11-20T10:00:00Z",
            "source": ["url": "file:board", "domain": "This Mac"],
            "files": ["preview": "preview.png", "image": "../../../secret.png", "screenshot": "preview.png", "results": ["results/1.png"]],
            "board": ["items": [["file": "board/2.png"], ["file": "board/1.png"]]],
        ])
        for name in ["preview.png", "results/1.png", "board/1.png", "board/2.png"] { try fixture.put("\(folder)/\(name)", Sample.png) }
        let library = MCPLibrary(root: fixture.root, probe: AlwaysLocalProbe(), location: LibraryLocation(kind: .thisMac))
        let item = try #require(library.snapshot.item(id: "01P"))
        #expect(MCPPictures.candidates(for: item) == ["preview.png", "results/1.png", "board/2.png", "board/1.png"])
        #expect(MCPPictures.pictures(for: item, max: 3, bytes: MCPPictures.replyBytes, probe: AlwaysLocalProbe()).count == 3)
        #expect(MCPPictures.pictures(for: item, max: 4, bytes: Sample.png.count * 2, probe: AlwaysLocalProbe()).count == 2, "a reply holds at most so many bytes")
    }

    @Test("a board without listed pictures sends the ones in board/, in number order")
    func boardFolder() throws {
        let folder = "spaces/inspiration/2026-11-21-loose-01Q"
        try fixture.save("inspiration", "2026-11-21-loose-01Q", [
            "id": "01Q", "kind": "board", "title": "Loose", "createdAt": "2026-11-21T10:00:00Z",
            "source": ["url": "file:board", "domain": "This Mac"],
        ])
        for name in ["10.png", "2.png", "1.png", ".hidden.png", "notes.txt"] { try fixture.put("\(folder)/board/\(name)", Sample.png) }
        let library = MCPLibrary(root: fixture.root, probe: AlwaysLocalProbe(), location: LibraryLocation(kind: .thisMac))
        let item = try #require(library.snapshot.item(id: "01Q"))
        #expect(MCPPictures.candidates(for: item) == ["board/1.png", "board/2.png", "board/10.png"])
        #expect(fixture.server().tool("get_save", ["id": "01Q"]).images.count == 3)
    }

    @Test("a link out of the save folder is never followed")
    func symlink() throws {
        let folder = fixture.root.appendingPathComponent("spaces/inspiration/2026-11-22-linked-01R")
        try fixture.save("inspiration", "2026-11-22-linked-01R", [
            "id": "01R", "kind": "section", "title": "Linked", "createdAt": "2026-11-22T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"], "files": ["preview": "preview.png"],
        ])
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("preview.png"), withDestinationURL: fixture.root.appendingPathComponent("secret.png"))
        let reply = fixture.server().tool("get_save", ["id": "01R"])
        #expect(reply.images.isEmpty)
        #expect(!reply.texts.contains("Screenshot: attached"))
    }

    @Test("a picture not on this Mac yet is asked for and skipped, never waited for")
    func notLocal() throws {
        let probe = CloudProbe(cloud: ["01A/screenshot.png"])
        let reply = fixture.server(probe: probe).tool("get_save", ["id": "01A"])
        #expect(reply.images.isEmpty)
        #expect(!reply.texts.contains("Screenshot: attached"))
        #expect(probe.requested.contains { $0.path.hasSuffix("01A/screenshot.png") })
    }

    @Test("get_save sends up to 4 pictures, get_space one per save")
    func counts() throws {
        let folder = "spaces/inspiration/2026-11-23-results-01S"
        try fixture.save("inspiration", "2026-11-23-results-01S", [
            "id": "01S", "kind": "prompt", "title": "Six results", "createdAt": "2026-11-23T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"],
            "files": ["text": "prompt.txt", "results": (1...6).map { "results/\($0).png" }],
        ])
        try fixture.put("\(folder)/prompt.txt", "six")
        for index in 1...6 { try fixture.put("\(folder)/results/\(index).png", Pictures.make(width: 10 + index, height: 10)) }
        let server = fixture.server()
        #expect(server.tool("get_save", ["id": "01S"]).images.count == 4)
        #expect(server.tool("get_space", ["space": "inspiration", "limit": 1]).images.count == 1)
    }
}
