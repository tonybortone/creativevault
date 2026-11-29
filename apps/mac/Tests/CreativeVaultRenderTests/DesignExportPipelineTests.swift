import CreativeVaultCore
@testable import CreativeVaultRender
import Foundation
import Testing

/// The whole way from a save to its drag file, as a warm job runs it: the save's code read
/// through `save.files`, the offscreen render, the layers and the Webflow copy, the cache.
@Suite("From a save to its drag file", .serialized, .enabled(if: ProcessInfo.processInfo.environment["CV_SKIP_WEBKIT_TESTS"] == nil))
@MainActor
struct DesignExportPipelineTests {
    private func fixtureSave(_ relativeFolder: String) throws -> SavedItem {
        let folder = RenderSupport.coreFixtures.appendingPathComponent("Library/spaces/\(relativeFolder)", isDirectory: true)
        let save = try JSONDecoder().decode(Save.self, from: Data(contentsOf: folder.appendingPathComponent("save.json")))
        return SavedItem(save: save, folderURL: folder, spaceFolder: String(relativeFolder.split(separator: "/")[0]))
    }

    private func cache() throws -> DesignExportCache {
        DesignExportCache(support: try RenderSupport.tempFolder("cv-pipeline"))
    }

    @Test("sections, a page and an animation become a layers file a drag hands over", .timeLimit(.minutes(1)))
    func layers() async throws {
        let cache = try cache()
        let saves = [
            try RenderSupport.sample("inspiration/2026-11-13-linear-hero-01M7A4EEC0M9S346Q3D25VT4F5"),
            try fixtureSave("design/2026-11-20-northwind-home-01M7M9S346Q3D25VT4F5V37E3S"),
            try fixtureSave("design/2026-11-20-button-press-01M7NPZX45HY43KWJRP1XPA7Z3"),
            try fixtureSave("design/2026-11-20-story-area-01M7DJ8FSSZ5AWSH8VHTPRE95B"),
        ]
        for item in saves {
            #expect(cache.readyDragFile(for: item) == nil, "\(item.title)")
            let layout = try await RenderSupport.renderer.layout(try RenderSupport.sampleInput(item))
            let entry = try cache.store(DesignExportCache.output(for: item, layout: layout), for: item)
            #expect(entry.dragFile.lastPathComponent == "\(item.title).svg")
            let svg = try #require(entry.figmaSVG(), "\(item.title)")
            #expect((try? SafeXML.parse(svg)) != nil, "\(item.title)")
            #expect(!svg.contains("<script") && !svg.contains("<style"), "\(item.title)")
            let json = try #require(entry.webflowJSON(), "\(item.title)")
            #expect(WebflowXscp.validate(Data(json.utf8)).isEmpty, "\(item.title)")

            let ready = try #require(cache.readyDragFile(for: item), "\(item.title)")
            #expect(DragFileChoice.choose(kind: item.kind, optionHeld: false, readyFile: ready, folderURL: item.folderURL) == entry.dragFile)
            #expect(DragFileChoice.choose(kind: item.kind, optionHeld: true, readyFile: ready, folderURL: item.folderURL) == item.folderURL)
        }
        // The hero, the page and the animation hold text and nothing from the website: they stay layers.
        for item in saves[0...2] {
            let entry = try #require(cache.entry(for: item), "\(item.title)")
            #expect(entry.manifest.picture == nil, "\(item.title)")
            let svg = try #require(entry.figmaSVG(), "\(item.title)")
            #expect(svg.contains("<text"), "\(item.title)")
            #expect(!svg.contains("id=\"Picture\""), "\(item.title)")
        }
        // The area save's code is a larger element reflowed to the rectangle: its render does
        // not fit its box, so its layers would be wrong, and the save's own picture goes across.
        let area = try #require(cache.entry(for: saves[3]))
        #expect(area.manifest.cropsUntrusted)
        #expect(area.manifest.picture == .layout)
        #expect(area.manifest.placeholders == 0)
        let picture = try #require(area.figmaSVG())
        #expect(picture.components(separatedBy: "<image ").count == 2)
        #expect(!picture.contains("<text") && !picture.contains("Image placeholder"))
    }
}
