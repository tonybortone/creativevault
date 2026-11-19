import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import CreativeVaultCore

@Suite("App links")
struct AppLinkTests {
    @Test("open, settings and save/<id> are understood, in any case")
    func routes() throws {
        #expect(AppLink(url: try #require(URL(string: "creativevault://open"))) == .open)
        #expect(AppLink(url: try #require(URL(string: "creativevault://open/"))) == .open)
        #expect(AppLink(url: try #require(URL(string: "CreativeVault://Settings"))) == .settings)
        #expect(AppLink(url: try #require(URL(string: "creativevault://save/01JD8Y3ZQK7V4W2N6P8R0S1T2V"))) == .save(id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V"))
        #expect(AppLink(url: try #require(URL(string: "creativevault://save/01jd8y3zqk7v4w2n6p8r0s1t2v"))) == .save(id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V"))
        #expect(AppLink(url: try #require(URL(string: "creativevault://licence"))) == .licence)
        #expect(AppLink(url: try #require(URL(string: "CreativeVault://Licence"))) == .licence)
    }

    @Test("anything else is ignored: other schemes, hosts, bad ids, extra parts, queries")
    func ignored() throws {
        for text in [
            "https://open", "creativevault://", "creativevault://delete", "creativevault://save",
            "creativevault://save/", "creativevault://save/../../etc", "creativevault://save/01JD8Y3ZQK7V4W2N6P8R0S1T2",
            "creativevault://save/01JD8Y3ZQK7V4W2N6P8R0S1TIL", "creativevault://save/01JD8Y3ZQK7V4W2N6P8R0S1T2V/extra",
            "creativevault://open/library", "creativevault://settings/licence",
            "creativevault://licence/x", "creativevault://licence?key=1", "creativevault://licence#key", "creativevault://open?x=1",
        ] {
            #expect(AppLink(url: try #require(URL(string: text))) == nil, "\(text)")
        }
    }

    @Test("links round trip through their URL")
    func roundTrip() {
        for link in [AppLink.open, .settings, .licence, .save(id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V")] {
            #expect(AppLink(url: link.url) == link)
        }
    }

    @Test("the Chrome host may open every link but the licence one")
    func openableFromChrome() {
        #expect(AppLink.open.isOpenableFromChrome)
        #expect(AppLink.settings.isOpenableFromChrome)
        #expect(AppLink.save(id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V").isOpenableFromChrome)
        #expect(!AppLink.licence.isOpenableFromChrome)
    }
}

@Suite("Capture browser")
struct ChromiumBrowserTests {
    @Test("the default browser wins when it is Chromium based")
    func defaultWins() {
        let installed: Set = ["com.google.Chrome", "company.thebrowser.Browser"]
        #expect(ChromiumBrowser.pick(defaultBrowser: "company.thebrowser.Browser") { installed.contains($0) }?.name == "Arc")
        #expect(ChromiumBrowser.pick(defaultBrowser: "COM.BRAVE.BROWSER") { _ in false }?.name == "Brave")
        #expect(ChromiumBrowser.pick(defaultBrowser: "company.thebrowser.dia") { installed.contains($0) }?.name == "Dia")
    }

    @Test("otherwise the first installed one, Chrome first; none gives nil")
    func firstInstalled() {
        #expect(ChromiumBrowser.pick(defaultBrowser: "com.apple.Safari") { ["com.microsoft.edgemac", "com.google.Chrome"].contains($0) }?.name == "Chrome")
        #expect(ChromiumBrowser.pick(defaultBrowser: "com.apple.Safari") { $0 == "com.microsoft.edgemac" }?.name == "Edge")
        #expect(ChromiumBrowser.pick(defaultBrowser: nil) { _ in false } == nil)
    }
}

@Suite("Copy for AI image")
struct PasteImageTests {
    func encode(_ type: String) throws -> Data {
        let context = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test("a PNG is used byte for byte, a JPEG becomes a PNG, anything else gives nothing")
    func png() throws {
        let png = try encode("public.png")
        #expect(PasteImage.pngData(from: png) == png)
        let fromJPEG = try #require(PasteImage.pngData(from: try encode("public.jpeg")))
        #expect(fromJPEG.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(PasteImage.pngData(from: Data("not an image".utf8)) == nil)
    }
}

@Suite("First save receipt")
struct ReceiptTests {
    @Test("a section lists its code, colours, fonts and screenshot")
    func section() throws {
        let library = try TempLibrary()
        var save = Sample.save(colours: [.init(hex: "#111111"), .init(hex: "#FFFFFF")], fonts: [.init(family: "Inter")])
        save.id = "01JD8Y3ZQK7V4W2N6P8R0S1T2Z"
        let item = try library.store().write(save, files: SaveFilesPayload(screenshot: FileBlob(data: Sample.png, fileExtension: "png"), html: "<p>Hi</p>"))
        #expect(item.receipt == ["Code", "2 colours", "1 font", "Screenshot"])
    }

    @Test("an image save lists its original image, a bare link lists nothing")
    func image() throws {
        let library = try TempLibrary()
        var save = Sample.save(kind: .image)
        save.id = "01JD8Y3ZQK7V4W2N6P8R0S1T2Y"
        let item = try library.store().write(save, files: SaveFilesPayload(screenshot: FileBlob(data: Sample.png, fileExtension: "png"), image: FileBlob(data: Sample.png, fileExtension: "png")))
        #expect(item.receipt == ["Original image"])
        var link = Sample.save(kind: .link)
        link.id = "01JD8Y3ZQK7V4W2N6P8R0S1T2X"
        #expect(try library.store().write(link).receipt.isEmpty)
    }
}

@Suite("Cards dropped on a space")
struct DroppedCardTests {
    @Test("a save folder is recognised as that save, through symlinks and dots; files are not")
    func recognised() throws {
        let library = try TempLibrary()
        let snapshot = library.store().load()
        let item = try #require(snapshot.items.first)
        #expect(snapshot.item(atFolder: item.folderURL)?.id == item.id)
        let dotted = item.folderURL.appendingPathComponent("..").appendingPathComponent(item.folderURL.lastPathComponent)
        #expect(snapshot.item(atFolder: dotted)?.id == item.id)
        let link = library.base.appendingPathComponent("link-to-save")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: item.folderURL)
        #expect(snapshot.item(atFolder: link)?.id == item.id)
        #expect(snapshot.item(atFolder: item.folderURL.appendingPathComponent("save.json")) == nil)
        #expect(snapshot.item(atFolder: library.base) == nil)
    }
}

@Suite("Size advice")
struct SizeAdviceTests {
    @Test("a save that is too large gets advice, never the word limit")
    func advice() throws {
        let message = NativeHost.tooLargeAdvice(bytes: 73_400_000)
        #expect(message == "This part is very large (73 MB). Pick a smaller part or save the page in pieces.")
        #expect(!message.lowercased().contains("limit"))
        #expect(NativeHost.tooLargeAdvice(bytes: 1024).contains("(1 MB)"))
        let library = try TempLibrary()
        let big = "data:image/png;base64," + (Sample.png + Data(count: 2048)).base64EncodedString()
        let response = try Sample.jsonObject(library.host(maxSaveBytes: 1024).handle(Sample.request(["type": "save", "save": Sample.saveObject(Sample.save()), "files": ["screenshot": big]])))
        let error = try #require(response["error"] as? [String: Any])
        #expect(error["code"] as? String == "too_big")
        #expect((error["message"] as? String)?.hasPrefix("This part is very large") == true)
    }
}
