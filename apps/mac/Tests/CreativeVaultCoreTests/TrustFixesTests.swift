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
    }

    @Test("anything else is ignored: other schemes, hosts, bad ids, extra parts, queries")
    func ignored() throws {
        for text in [
            "https://open", "creativevault://", "creativevault://delete", "creativevault://save",
            "creativevault://save/", "creativevault://save/../../etc", "creativevault://save/01JD8Y3ZQK7V4W2N6P8R0S1T2",
            "creativevault://save/01JD8Y3ZQK7V4W2N6P8R0S1TIL", "creativevault://save/01JD8Y3ZQK7V4W2N6P8R0S1T2V/extra",
            "creativevault://open/library", "creativevault://settings/licence",
            "creativevault://licence", "CreativeVault://Licence", "creativevault://licence?key=1", "creativevault://open?x=1",
        ] {
            #expect(AppLink(url: try #require(URL(string: text))) == nil, "\(text)")
        }
    }

    @Test("links round trip through their URL")
    func roundTrip() {
        for link in [AppLink.open, .settings, .save(id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V")] {
            #expect(AppLink(url: link.url) == link)
        }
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

    @Test("Vivaldi, Opera and the Edge and Brave test builds are picked by their own ids")
    func moreBrowsers() {
        #expect(ChromiumBrowser.pick(defaultBrowser: "com.vivaldi.Vivaldi") { _ in false }?.name == "Vivaldi")
        #expect(ChromiumBrowser.pick(defaultBrowser: "com.vivaldi.Vivaldi.snapshot") { _ in false }?.name == "Vivaldi Snapshot")
        #expect(ChromiumBrowser.pick(defaultBrowser: "com.operasoftware.OperaGX") { _ in false }?.name == "Opera GX")
        // LaunchServices keeps ids in lower case, so the match ignores case.
        #expect(ChromiumBrowser.pick(defaultBrowser: "com.microsoft.edgemac.beta") { _ in false }?.name == "Edge Beta")
        #expect(ChromiumBrowser.pick(defaultBrowser: "com.brave.Browser.nightly") { _ in false }?.name == "Brave Nightly")
        #expect(ChromiumBrowser.pick(defaultBrowser: "com.apple.Safari") { $0 == "com.operasoftware.Opera" }?.name == "Opera")
    }

    @Test("every browser has its own id and folder, Chrome's first, and an extensions page address")
    func browserList() {
        let all = ChromiumBrowser.all
        #expect(all.first?.folder == "Google/Chrome")
        #expect(Set(all.map { $0.bundleID.lowercased() }).count == all.count)
        #expect(Set(all.map(\.folder)).count == all.count)
        #expect(all.allSatisfy { $0.extensionsPage.hasSuffix("://extensions") })
        let pages = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0.extensionsPage) })
        #expect(pages["Chrome"] == "chrome://extensions")
        #expect(pages["Dia"] == "chrome://extensions")
        #expect(pages["Edge Canary"] == "edge://extensions")
        #expect(pages["Brave Beta"] == "brave://extensions")
        #expect(pages["Vivaldi"] == "vivaldi://extensions")
        #expect(pages["Opera Developer"] == "opera://extensions")
    }

    @Test("the browser list as the research found it: name, id, folder, extensions page and where each reads the host manifest")
    func browserTable() {
        #expect(ChromiumBrowser.all.map { "\($0.name) | \($0.bundleID) | \($0.folder) | \($0.extensionsPage) | \($0.lookup)" } == [
            "Chrome | com.google.Chrome | Google/Chrome | chrome://extensions | ownFolder",
            "Arc | company.thebrowser.Browser | Arc/User Data | chrome://extensions | chromeFolder",
            "Dia | company.thebrowser.dia | Dia/User Data | chrome://extensions | unknown",
            "Brave | com.brave.Browser | BraveSoftware/Brave-Browser | brave://extensions | chromeFolder",
            "Edge | com.microsoft.edgemac | Microsoft Edge | edge://extensions | ownFolder",
            "Vivaldi | com.vivaldi.Vivaldi | Vivaldi | vivaldi://extensions | ownThenChrome",
            "Opera | com.operasoftware.Opera | com.operasoftware.Opera | opera://extensions | chromeFolder",
            "Opera GX | com.operasoftware.OperaGX | com.operasoftware.OperaGX | opera://extensions | unknown",
            "Chromium | org.chromium.Chromium | Chromium | chrome://extensions | ownFolder",
            "Chrome Beta | com.google.Chrome.beta | Google/Chrome Beta | chrome://extensions | ownFolder",
            "Chrome Dev | com.google.Chrome.dev | Google/Chrome Dev | chrome://extensions | ownFolder",
            "Chrome Canary | com.google.Chrome.canary | Google/Chrome Canary | chrome://extensions | ownFolder",
            "Edge Beta | com.microsoft.edgemac.Beta | Microsoft Edge Beta | edge://extensions | ownFolder",
            "Edge Dev | com.microsoft.edgemac.Dev | Microsoft Edge Dev | edge://extensions | ownFolder",
            "Edge Canary | com.microsoft.edgemac.Canary | Microsoft Edge Canary | edge://extensions | ownFolder",
            "Brave Beta | com.brave.Browser.beta | BraveSoftware/Brave-Browser-Beta | brave://extensions | chromeFolder",
            "Brave Nightly | com.brave.Browser.nightly | BraveSoftware/Brave-Browser-Nightly | brave://extensions | chromeFolder",
            "Vivaldi Snapshot | com.vivaldi.Vivaldi.snapshot | Vivaldi Snapshot | vivaldi://extensions | ownThenChrome",
            "Opera Developer | com.operasoftware.OperaDeveloper | com.operasoftware.OperaDeveloper | opera://extensions | unknown",
        ])
    }

    @Test("a browser may miss the host only when the folders it reads hold no file that reaches the app")
    func hostLookup() throws {
        // What the browser finds in its own folder and in Chrome's, in this order.
        let pairs: [(own: ChromiumBrowser.HostFile, chrome: ChromiumBrowser.HostFile)] = [
            (.reaches, .reaches), (.reaches, .stale), (.reaches, .missing),
            (.stale, .reaches), (.stale, .stale), (.stale, .missing),
            (.missing, .reaches), (.missing, .stale), (.missing, .missing),
        ]
        func verdicts(_ name: String) throws -> [Bool] {
            let browser = try #require(ChromiumBrowser.all.first { $0.name == name })
            return pairs.map { browser.mayMissHost(own: $0.own, chrome: $0.chrome) }
        }
        let onlyOwn = [false, false, false, true, true, true, true, true, true]
        let onlyChrome = [false, true, true, false, true, true, false, true, true]
        let ownThenChrome = [false, false, false, true, true, true, false, true, true]
        let both = [false, true, true, true, true, true, true, true, true]
        #expect(try verdicts("Edge") == onlyOwn)
        #expect(try verdicts("Chrome Canary") == onlyOwn)
        #expect(try verdicts("Brave Nightly") == onlyChrome)
        #expect(try verdicts("Opera") == onlyChrome)
        #expect(try verdicts("Arc") == onlyChrome)
        #expect(try verdicts("Vivaldi Snapshot") == ownThenChrome)
        #expect(try verdicts("Dia") == both)
    }

    @Test("setup and help use the capture browser's own extensions page, Chrome's when there is none")
    func extensionsPageFor() throws {
        let edge = try #require(ChromiumBrowser.all.first { $0.name == "Edge Canary" })
        #expect(BundledExtension.extensionsPage(for: edge) == "edge://extensions")
        #expect(BundledExtension.extensionsPage(for: nil) == "chrome://extensions")
    }

    /// apps/landing/lib/faq.ts, found from this file.
    static let faq = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("landing/lib/faq.ts")

    /// Whether `text` names `name` as a whole name: not inside a longer word, and not as the start
    /// of a longer name in the list, as Opera is in Opera GX.
    func names(_ text: Substring, _ name: String) -> Bool {
        let longer = ChromiumBrowser.all.map { $0.name }.filter { $0 != name && $0.hasPrefix(name) }
        var from = text.startIndex
        while let found = text[from...].range(of: name) {
            let previous = found.lowerBound > text.startIndex ? text[text.index(before: found.lowerBound)] : nil
            let next = found.upperBound < text.endIndex ? text[found.upperBound] : nil
            let whole = !(previous?.isLetter ?? false) && !(next?.isLetter ?? false)
            if whole, !longer.contains(where: { text[found.lowerBound...].hasPrefix($0) }) { return true }
            from = found.upperBound
        }
        return false
    }

    /// The browsers in the list that `text` does not name: a test build counts when the browser
    /// it belongs to is named after `marker`, any other browser when it is named before it.
    func unnamedBrowsers(in text: String, testBuildsAfter marker: String) -> [String] {
        guard let split = text.range(of: marker) else { return ChromiumBrowser.all.map { $0.name } }
        let before = text[..<split.lowerBound]
        let after = text[split.upperBound...]
        let suffixes = [" Beta", " Dev", " Canary", " Nightly", " Snapshot", " Developer"]
        return ChromiumBrowser.all.compactMap { browser in
            if let suffix = suffixes.first(where: { browser.name.hasSuffix($0) }) {
                return names(after, String(browser.name.dropLast(suffix.count))) ? nil : browser.name
            }
            return names(before, browser.name) ? nil : browser.name
        }
    }

    @Test("the check of the browser lists finds a browser left out, also one whose name starts a longer one")
    func unnamedBrowsersFindsGaps() {
        let message = ChromiumBrowser.noneInstalledMessage
        let marker = "a test build of "
        #expect(unnamedBrowsers(in: message.replacingOccurrences(of: "Opera, ", with: ""), testBuildsAfter: marker) == ["Opera"])
        #expect(unnamedBrowsers(in: message.replacingOccurrences(of: "Dia, ", with: ""), testBuildsAfter: marker) == ["Dia"])
        #expect(unnamedBrowsers(in: message.replacingOccurrences(of: "Edge, Opera or", with: "Edge, Opera GX or"), testBuildsAfter: marker) == ["Opera Developer"])
        #expect(unnamedBrowsers(in: "CreativeVault saves from Chrome.", testBuildsAfter: marker).count == ChromiumBrowser.all.count)
    }

    @Test("the app's message when no browser is installed names every browser in the list")
    func noneInstalledMessageNamesEveryBrowser() {
        #expect(unnamedBrowsers(in: ChromiumBrowser.noneInstalledMessage, testBuildsAfter: "a test build of ") == [])
    }

    @Test("the landing FAQ names every browser in the list")
    func faqNamesEveryBrowser() throws {
        let source = try String(contentsOf: Self.faq, encoding: .utf8)
        let question = try #require(source.range(of: "q: \"Which browsers does it work with?\""))
        let rest = source[question.upperBound...]
        let opening = try #require(rest.range(of: "a: \""))
        let closing = try #require(rest[opening.upperBound...].range(of: "\","))
        let answer = String(rest[opening.upperBound..<closing.lowerBound])
        #expect(unnamedBrowsers(in: answer, testBuildsAfter: "the test builds of ") == [])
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
