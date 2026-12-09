import Foundation
import ImageIO
import Testing
@testable import CreativeVaultCore

/// Pictures as an AI app gets them (DESIGN item 7): small PNG, JPEG, GIF and WebP files as
/// they are, everything else drawn again at most 1568 pixels.
@Suite("MCP pictures", .timeLimit(.minutes(2)))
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

    /// A picture written and then prepared off the pool, each with a time limit of its own: HEIC
    /// and AVIF go through the Mac's video coders, which on a virtual Mac can stop answering.
    func preparedOffPool(_ name: String, _ make: @escaping @Sendable () -> Data) async throws -> MCPPicture? {
        let url = try file(name, try await OffPool.run(seconds: 30, make))
        return try await OffPool.run(seconds: 30) { MCPPictures.prepare(url) }
    }

    @Test("an opaque HEIC is drawn again as a JPEG, a transparent one as a PNG", .enabled(if: Pictures.canWrite("public.heic")))
    func heic() async throws {
        // ImageIO gives an opaque HEIC's thumbnail an alpha channel; the source has none.
        let photo = try #require(try await preparedOffPool("photo.heic") { Pictures.make(width: 2000, height: 1500, type: "public.heic") })
        #expect(photo.mimeType == "image/jpeg")
        #expect(Pictures.size(photo.data).map { [$0.width, $0.height] } == [1568, 1176])
        let clear = try #require(try await preparedOffPool("clear.heic") { Pictures.make(width: 2000, height: 1500, alpha: true, type: "public.heic") })
        #expect(clear.mimeType == "image/png")
    }

    @Test("an opaque AVIF is drawn again as a JPEG", .enabled(if: Pictures.canTestAVIF))
    func avif() async throws {
        // Small: an AVIF goes this way at any size.
        let photo = try #require(try await preparedOffPool("photo.avif") { Pictures.make(width: 96, height: 64, type: "public.avif") })
        #expect(photo.mimeType == "image/jpeg")
    }

    @Test("a photo with an alpha channel but no transparent pixel goes as a JPEG, once")
    func opaqueChannel() throws {
        // As a 1200 pixel PNG it is over 4 MB, past what one picture may weigh.
        let noise = Pictures.noise(width: 1200, height: 1200)
        let picture = try #require(MCPPictures.prepare(try file("photo.png", noise)))
        #expect(picture.mimeType == "image/jpeg")
        #expect(picture.data.count <= MCPPictures.maxBytes)
        #expect(Pictures.size(picture.data).map { [$0.width, $0.height] } == [1200, 1200])

        // An import keeps the one file as preview and screenshot: get_save sends it once.
        let folder = "spaces/inspiration/2026-11-24-imported-01T"
        try fixture.save("inspiration", "2026-11-24-imported-01T", [
            "id": "01T", "kind": "image", "title": "Imported", "createdAt": "2026-11-24T10:00:00Z",
            "source": ["url": "file:photo.png", "domain": "This Mac"],
            "files": ["preview": "preview.png", "screenshot": "screenshot.png"],
        ])
        try fixture.put("\(folder)/preview.png", noise)
        try fixture.put("\(folder)/screenshot.png", noise)
        let images = fixture.server().tool("get_save", ["id": "01T"]).images
        #expect(images.count == 1)
        #expect(images.first?["mimeType"] as? String == "image/jpeg")
    }

    @Test("a transparent picture too heavy as a PNG goes as a JPEG on white, never left out")
    func heavyTransparent() throws {
        let url = try file("cutout.png", Pictures.noise(width: 300, height: 300, clearCorner: true))
        #expect(MCPPictures.prepare(url)?.mimeType == "image/png", "within the limit it keeps its transparency")
        let size = try #require(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let picture = try #require(MCPPictures.prepare(url, limit: size - 1))
        #expect(picture.mimeType == "image/jpeg")
        #expect(picture.data.count < size)
        let corner = try #require(Pictures.pixel(picture.data, x: 3, y: 3))
        #expect(corner.prefix(3).allSatisfy { $0 >= 245 }, "the clear corner is white")
    }

    @Test("a 16 bit picture with transparency goes as an 8 bit PNG")
    func sixteenBit() throws {
        let width = 2400
        let height = 1200
        let sRGB = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 16, bytesPerRow: 0,
            space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let colours = [CGColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1), CGColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 0.4)]
        let gradient = try #require(CGGradient(colorsSpace: sRGB, colors: colours as CFArray, locations: [0, 1]))
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        let image = try #require(context.makeImage())
        let data = Pictures.encode(image, type: "public.png")
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(CGImageSourceCreateImageAtIndex(source, 0, nil)?.bitsPerComponent == 16)

        let url = try file("gradient.png", data)
        let picture = try #require(MCPPictures.prepare(url))
        #expect(picture.mimeType == "image/png")
        let sent = try #require(CGImageSourceCreateWithData(picture.data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        #expect(sent.bitsPerComponent == 8)
        #expect(sent.width == 1568 && sent.height == 784)
        let corner = try #require(Pictures.pixel(picture.data, x: 1567, y: 783))
        #expect(corner[3] < 200, "the far corner stays see through")
    }

    @Test("a picture with a side under 16 pixels is left out, and the next one goes")
    func thin() throws {
        #expect(MCPPictures.prepare(try file("line.png", Pictures.make(width: 1218, height: 1))) == nil)
        #expect(MCPPictures.prepare(try file("strip.png", Pictures.make(width: 15, height: 200))) == nil)
        #expect(MCPPictures.prepare(try file("square.png", Pictures.make(width: 16, height: 16))) != nil)
        // 4000 by 30 is drawn again 1568 by 12.
        #expect(MCPPictures.prepare(try file("banner.png", Pictures.make(width: 4000, height: 30))) == nil)

        let folder = "spaces/inspiration/2026-11-25-thin-01U"
        try fixture.save("inspiration", "2026-11-25-thin-01U", [
            "id": "01U", "kind": "section", "title": "Thin", "createdAt": "2026-11-25T10:00:00Z",
            "source": ["url": "https://example.com/", "domain": "example.com"],
            "files": ["preview": "preview.png", "screenshot": "screenshot.png"],
        ])
        try fixture.put("\(folder)/preview.png", Pictures.make(width: 1218, height: 1))
        try fixture.put("\(folder)/screenshot.png", Pictures.tile)
        let space = fixture.server().tool("get_space", ["space": "inspiration", "limit": 1])
        #expect(space.texts.contains("Thin"))
        #expect(space.images.first?["data"] as? String == Pictures.tile.base64EncodedString())
    }

    @Test("thin pictures follow one rule, so the count matches what goes")
    func thinRule() throws {
        // ImageIO draws 3300 by 33 at 1568 by 15, yet the rule (15.68 rounds to 16) sends it;
        // 6273 by 62 (15.5 rounds to 15) is left out, and neither is counted wrongly.
        for (width, height, sent) in [(3300, 33, true), (6273, 62, false), (4704, 47, true)] {
            let id = "01Z\(width)"
            let folder = "spaces/inspiration/2026-11-30-thin-\(id)"
            try fixture.save("inspiration", "2026-11-30-thin-\(id)", [
                "id": id, "kind": "board", "title": "Thin \(width)", "createdAt": "2026-11-30T10:00:00Z",
                "source": ["url": "file:board", "domain": "This Mac"],
                "board": ["items": [["file": "board/1.png"], ["file": "board/2.png"]]],
            ])
            try fixture.put("\(folder)/board/1.png", Pictures.make(width: 64, height: 64))
            let url = try file("thin-\(width).png", Pictures.make(width: width, height: height))
            try fixture.put("\(folder)/board/2.png", try Data(contentsOf: url))
            #expect((MCPPictures.prepare(url) != nil) == sent, "\(width) by \(height)")
            #expect(MCPPictures.canSend(url) == sent, "\(width) by \(height)")
            let reply = fixture.server().tool("get_save", ["id": id])
            let count = sent ? 2 : 1
            #expect(reply.images.count == count)
            #expect(reply.texts.contains("Pictures attached: \(count) of \(count)\n"))
        }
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
            // Not a board: a board with pictures leaves its cover out (MCPToolsTests.picturesAttached).
            "id": "01P", "kind": "image", "title": "Many", "createdAt": "2026-11-20T10:00:00Z",
            "source": ["url": "file:board", "domain": "This Mac"],
            "files": ["preview": "preview.png", "image": "../../../secret.png", "screenshot": "preview.png", "results": ["results/1.png"]],
            "board": ["items": [["file": "board/2.png"], ["file": "board/1.png"]]],
        ])
        let names = ["preview.png", "results/1.png", "board/1.png", "board/2.png"]
        let files = names.indices.map { Pictures.make(width: 20 + $0, height: 20) }
        for (name, data) in zip(names, files) { try fixture.put("\(folder)/\(name)", data) }
        try fixture.put("secret.png", Pictures.make(width: 40, height: 40))
        let library = MCPLibrary(root: fixture.root, probe: AlwaysLocalProbe(), location: LibraryLocation(kind: .thisMac))
        let item = try #require(library.snapshot.item(id: "01P"))
        #expect(MCPPictures.candidates(for: item) == ["preview.png", "results/1.png", "board/2.png", "board/1.png"])
        #expect(MCPPictures.count(for: item, probe: AlwaysLocalProbe()) == 4)
        #expect(MCPPictures.pictures(for: item, max: 3, bytes: MCPPictures.replyBytes, probe: AlwaysLocalProbe()).map(\.data) == [files[0], files[1], files[3]])
        #expect(MCPPictures.pictures(for: item, max: 4, bytes: files[0].count + files[1].count, probe: AlwaysLocalProbe()).count == 2, "a reply holds at most so many bytes")
    }

    @Test("a board without listed pictures sends the ones in board/, in number order")
    func boardFolder() throws {
        let folder = "spaces/inspiration/2026-11-21-loose-01Q"
        try fixture.save("inspiration", "2026-11-21-loose-01Q", [
            "id": "01Q", "kind": "board", "title": "Loose", "createdAt": "2026-11-21T10:00:00Z",
            "source": ["url": "file:board", "domain": "This Mac"],
        ])
        for (index, name) in ["10.png", "2.png", "1.png", ".hidden.png", "notes.txt"].enumerated() {
            try fixture.put("\(folder)/board/\(name)", Pictures.make(width: 20 + index, height: 20))
        }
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
        for index in 1...6 { try fixture.put("\(folder)/results/\(index).png", Pictures.make(width: 20 + index, height: 20)) }
        let server = fixture.server()
        #expect(server.tool("get_save", ["id": "01S"]).images.count == 4)
        #expect(server.tool("get_space", ["space": "inspiration", "limit": 1]).images.count == 1)
    }
}
