import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("What a save offers for design apps")
struct DesignExportOfferTests {
    private static let all: DesignExport.Offer = [.figma, .webflow, .dragFile]

    private func sample(_ relativeFolder: String) throws -> SavedItem {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/SampleLibrary/spaces/\(relativeFolder)", isDirectory: true)
        let save = try JSONDecoder().decode(Save.self, from: Data(contentsOf: url.appendingPathComponent("save.json")))
        return SavedItem(save: save, folderURL: url, spaceFolder: String(relativeFolder.split(separator: "/")[0]))
    }

    @Test("sections, pages and animations with code give layers for Figma, Webflow and the drag")
    func layers() throws {
        let saves = [
            try sample("inspiration/2026-11-13-linear-hero-01M7A4EEC0M9S346Q3D25VT4F5"),
            try sample("clients/2026-11-12-pricing-table-01M788Y4W0SS6YS3C4DWA7N360"),
            try sample("inspiration/heroes/2026-11-13-floating-nav-01M79RDXP0V37E3S3E28JT97KB"),
            try DesignFixtures.item("design/2026-11-20-northwind-home-01M7M9S346Q3D25VT4F5V37E3S"),
            try DesignFixtures.item("design/2026-11-20-button-press-01M7NPZX45HY43KWJRP1XPA7Z3"),
            try DesignFixtures.item("design/2026-11-20-story-area-01M7DJ8FSSZ5AWSH8VHTPRE95B"),
        ]
        for item in saves {
            #expect(DesignExport.source(for: item) == .layers, "\(item.title)")
            #expect(DesignExport.offer(for: item) == Self.all, "\(item.title)")
        }
        let page = try DesignFixtures.item("design/2026-11-20-northwind-home-01M7M9S346Q3D25VT4F5V37E3S")
        #expect(DesignExport.sourceFiles(for: page).map(\.lastPathComponent) == ["index.html", "styles.css", "preview.png", "screenshot.png"])
    }

    @Test("an icon whose code is an SVG gives that SVG for Figma, Webflow and the drag")
    func icon() throws {
        let icon = try DesignFixtures.item("design/2026-11-20-plus-icon-01M73E28JT97KB6CQ643DZVMXX")
        #expect(DesignExport.source(for: icon) == .iconSVG)
        #expect(DesignExport.offer(for: icon) == Self.all)
        #expect(DesignExport.sourceFiles(for: icon).map(\.lastPathComponent) == ["index.html"])
    }

    @Test("an SVG image gives Figma and the drag; any other image only the drag")
    func images() throws {
        let badge = try DesignFixtures.item("design/2026-11-20-northwind-badge-01M7QKFBF5KZNWJ47TAN9ZT24M")
        #expect(DesignExport.source(for: badge) == .imageSVG)
        #expect(DesignExport.offer(for: badge) == [.figma, .dragFile])

        let folder = try DesignFixtures.tempFolder()
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 8, height: 8), to: folder.appendingPathComponent("image.PNG"))
        let photo = DesignFixtures.save(kind: .image, folder: folder, files: Save.Files(preview: "image.PNG", image: "image.PNG"))
        #expect(DesignExport.source(for: photo) == .imageFile)
        #expect(DesignExport.offer(for: photo) == [.dragFile])
        #expect(DesignExport.sourceFiles(for: photo).map(\.lastPathComponent) == ["image.PNG"])

        // The sample poster keeps only its picture, no original.
        let poster = try sample("inspiration/2026-11-08-dusk-poster-01M6YA75P0F5KZNWJ47TAN9ZT2")
        #expect(DesignExport.offer(for: poster).isEmpty)
    }

    @Test("colours give swatches for Figma and the drag")
    func colours() throws {
        let palette = try sample("brand-designcheer/2026-11-09-arc-palette-01M6ZW0680YYK596NGYA1DQ91K")
        #expect(DesignExport.source(for: palette) == .swatches)
        #expect(DesignExport.offer(for: palette) == [.figma, .dragFile])
        #expect(DesignExport.sourceFiles(for: palette).isEmpty)

        var empty = palette.save
        empty.colours = []
        #expect(DesignExport.offer(for: SavedItem(save: empty, folderURL: palette.folderURL, spaceFolder: palette.spaceFolder)).isEmpty)
    }

    @Test("saves without code, icons without an SVG and every other kind offer nothing")
    func nothing() throws {
        let saves = [
            try DesignFixtures.item("design/2026-11-20-quiet-footer-01M79EE0ZBGJ09TQM83XSSSS6Y"),
            try sample("inspiration/2026-11-10-raycast-icons-01M72WDGQ06CQ643DZVMXXQKFB"),
            try sample("motion/2026-11-13-card-lift-01M7A1JWP0AWSH8VHTPRE95B9E"),
            try sample("motion/2026-11-13-stripe-mesh-01M79W4Y90P1XPA7Z3DJ8FSSZ5"),
            try sample("type-studies/2026-11-12-geist-01M784BNC096Q14DR9GPQY77ZX"),
            try sample("inspiration/2026-11-05-craft-notes-01M6NNV5W04MNPZX45HY43KWJR"),
            try sample("brand-designcheer/2026-11-06-the-quiet-power-of-default-states-01M6QXYA001HYGCPWPQ5E6EYCN"),
            try sample("motion/2026-11-06-springs-not-curves-a-short-guide-to-ui-motion-01M6S74NG0E0ZBGJ09TQM83XSS"),
        ]
        for item in saves {
            #expect(DesignExport.source(for: item) == nil, "\(item.title)")
            #expect(DesignExport.offer(for: item).isEmpty, "\(item.title)")
        }
        let folder = try DesignFixtures.tempFolder()
        try "<p>Hello</p>".write(to: folder.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        for kind in [SaveKind.prompt, .code, .board, .note, .book, .font, .link, .post, .video, .unknown("later")] {
            let item = DesignFixtures.save(kind: kind, folder: folder, files: Save.Files(html: "index.html", text: "index.html"))
            #expect(DesignExport.offer(for: item).isEmpty, "\(kind)")
        }
        // An icon whose code is HTML, not an SVG.
        let htmlIcon = DesignFixtures.save(kind: .icon, folder: folder, files: Save.Files(html: "index.html"))
        #expect(DesignExport.offer(for: htmlIcon).isEmpty)
    }

    @Test("an icon's code is read once until it changes, and never while it is not on this Mac")
    func iconPeek() throws {
        let folder = try DesignFixtures.tempFolder()
        let url = folder.appendingPathComponent("index.html")
        try "<svg xmlns=\"http://www.w3.org/2000/svg\"/>".write(to: url, atomically: true, encoding: .utf8)
        let peek = IconPeek(probe: SystemCloudFileProbe.shared)
        #expect(peek.isSVG(id: "a", url: url))
        try "<div>not an icon</div>".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: url.path)
        #expect(!peek.isSVG(id: "a", url: url))

        // Not downloaded yet: offered, and the file is not read.
        let away = IconPeek(probe: NotHereProbe())
        #expect(away.isSVG(id: "b", url: url))
        #expect(!away.isSVG(id: "c", url: folder.appendingPathComponent("missing.html")))
    }

    @Test("an icon not on this Mac asks the app's own answers, not the provider, on every card and menu")
    func iconPeekUsesTheAppsAnswers() throws {
        let folder = try DesignFixtures.tempFolder()
        let url = folder.appendingPathComponent("index.html")
        try "<svg xmlns=\"http://www.w3.org/2000/svg\"/>".write(to: url, atomically: true, encoding: .utf8)
        let probe = CountingProbe()
        let peek = IconPeek(probe: probe)
        peek.localCheck = { _ in false }
        for _ in 0..<5 { #expect(peek.isSVG(id: "a", url: url)) }
        #expect(probe.calls == 0)
        // Once the app says it is here, the code is read and remembered.
        peek.localCheck = { _ in true }
        #expect(peek.isSVG(id: "a", url: url))
        // Without an answer from the app, the provider is asked.
        peek.localCheck = { _ in nil }
        #expect(peek.isSVG(id: "b", url: url))
        #expect(probe.calls == 1)
    }
}

/// Counts how often the provider is asked; every file is here.
private final class CountingProbe: CloudFileProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var calls: Int { lock.withLock { count } }

    func state(of url: URL) -> CloudFileState {
        lock.withLock { count += 1 }
        return .local
    }

    func requestDownload(_ url: URL) {}
}

/// Every file counts as not downloaded.
private struct NotHereProbe: CloudFileProbe {
    func state(of url: URL) -> CloudFileState {
        FileManager.default.fileExists(atPath: url.path) ? .notDownloaded : .missing
    }

    func requestDownload(_ url: URL) {}
}
