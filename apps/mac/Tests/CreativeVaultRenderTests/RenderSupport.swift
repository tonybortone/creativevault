import AppKit
import CreativeVaultCore
@testable import CreativeVaultRender
import Foundation
import WebKit

/// Shared pieces of the WebKit render tests: one renderer whose content rules compile in a
/// temporary folder, never in the app's own store, and the fixtures.
@MainActor
enum RenderSupport {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures", isDirectory: true)
    static let sampleLibrary = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("CreativeVaultCoreTests/Fixtures/SampleLibrary/spaces", isDirectory: true)
    static let coreFixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("CreativeVaultCoreTests/Fixtures/DesignExport", isDirectory: true)

    static let rulesFolder: URL = {
        let base = ProcessInfo.processInfo.environment["CREATIVEVAULT_SUPPORT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory
        let url = base.appendingPathComponent("cv-render-rules-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static let rules = LiveRules(store: WKContentRuleListStore(url: rulesFolder))
    static let renderer = DesignRenderer(rules: rules)

    static func fixture(_ name: String) throws -> (html: String, css: String?) {
        let folder = fixtures.appendingPathComponent(name, isDirectory: true)
        let html = try String(contentsOf: folder.appendingPathComponent("index.html"), encoding: .utf8)
        let css = try? String(contentsOf: folder.appendingPathComponent("styles.css"), encoding: .utf8)
        return (html, css)
    }

    static func input(_ name: String, width: Double = 1280, forceWidth: Double? = nil, page: Bool = false) throws -> DesignRenderInput {
        let (html, css) = try fixture(name)
        return DesignRenderInput(html: html, css: css, viewport: CGSize(width: width, height: 900), forceWidth: forceWidth, page: page, cutHeight: DesignWalker.maxCutHeight)
    }

    /// A save of the sample library, read the way the app reads it.
    static func sample(_ relativeFolder: String) throws -> SavedItem {
        let folder = sampleLibrary.appendingPathComponent(relativeFolder, isDirectory: true)
        let data = try Data(contentsOf: folder.appendingPathComponent("save.json"))
        let save = try JSONDecoder().decode(Save.self, from: data)
        let parts = relativeFolder.split(separator: "/").map(String.init)
        return SavedItem(save: save, folderURL: folder, spaceFolder: parts.first ?? "", subfolder: parts.count > 2 ? parts[1] : nil)
    }

    static func sampleInput(_ item: SavedItem) throws -> DesignRenderInput {
        guard let htmlURL = item.htmlURL else { throw DesignExportError.noCode }
        let html = try String(contentsOf: htmlURL, encoding: .utf8)
        let css = item.cssURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        let shot = item.pageScreenshotURL.flatMap(ImageFiles.pixelSize)
        return DesignRenderInput.make(item: item, html: html, css: css, screenshotPixelSize: shot)
    }

    /// Runs a script over a fixture in the same locked render, for checks the walker does not
    /// report. The script must return a value.
    static func evaluate(_ input: DesignRenderInput, _ script: String) async throws -> Any? {
        try await renderer.run(input, script: script, arguments: [:])
    }

    /// Every element of a layout, depth first.
    static func elements(_ element: DesignLayout.Element) -> [DesignLayout.Element] {
        [element] + element.k.flatMap { node -> [DesignLayout.Element] in
            if case .element(let child) = node { return elements(child) }
            return []
        }
    }

    /// Every text run of a layout.
    static func runs(_ element: DesignLayout.Element) -> [DesignLayout.TextRun] {
        element.k.flatMap { node -> [DesignLayout.TextRun] in
            switch node {
            case .text(let run): [run]
            case .element(let child): runs(child)
            }
        }
    }
}
