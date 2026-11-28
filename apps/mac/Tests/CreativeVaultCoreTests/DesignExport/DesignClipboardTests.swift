import AppKit
import Foundation
import Testing
@testable import CreativeVaultCore

/// Every test writes to a pasteboard of its own, never to the general one.
@Suite("Design clipboard")
struct DesignClipboardTests {
    private func pasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        #expect(pasteboard.name != NSPasteboard.general.name)
        return pasteboard
    }

    @Test("Copy for Figma is one item holding only the SVG as plain text")
    func figma() throws {
        let pasteboard = pasteboard()
        defer { pasteboard.releaseGlobally() }
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><rect id=\"Card\" width=\"10\" height=\"10\"/></svg>"
        #expect(DesignClipboard.write(DesignClipboard.figmaItem(svg: svg), to: pasteboard))
        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.count == 1)
        #expect(items[0].types == [.string])
        #expect(items[0].string(forType: .string) == svg)
        #expect(pasteboard.data(forType: .png) == nil)
        #expect(pasteboard.data(forType: .init("public.svg-image")) == nil)
    }

    @Test("Copy for Webflow is one item with Chromium's and Firefox's custom data and plain text, no picture or HTML")
    func webflow() throws {
        let pasteboard = pasteboard()
        defer { pasteboard.releaseGlobally() }
        let json = try WebflowXscp.make(try DesignFixtures.layout("card"), saveID: "01M7TEST0000000000000000AB", title: "Card", background: nil).json
        #expect(DesignClipboard.write(DesignClipboard.webflowItem(json: json), to: pasteboard))
        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.count == 1)
        let item = items[0]
        #expect(Set(item.types) == [DesignClipboard.chromiumType, DesignClipboard.firefoxType, .string])
        #expect(item.types.count == 3)
        #expect(!item.types.contains(.png) && !item.types.contains(.html) && !item.types.contains(.tiff))
        #expect(item.string(forType: .string) == json)

        let chromium = try #require(item.data(forType: DesignClipboard.chromiumType))
        let entries = try #require(WebCustomData.decodeChromium(chromium))
        #expect(entries.count == 1)
        #expect(entries.first?.0 == "application/json")
        #expect(entries.first?.1 == json)
        #expect(DesignClipboard.webflowJSON(on: pasteboard) == json)
        let firefox = try #require(item.data(forType: DesignClipboard.firefoxType))
        #expect(WebCustomData.decodeFirefox(firefox)?.first?.1 == json)
    }

    @Test("a second copy replaces the first, so the pasteboard never holds both")
    func replaces() throws {
        let pasteboard = pasteboard()
        defer { pasteboard.releaseGlobally() }
        DesignClipboard.write(DesignClipboard.webflowItem(json: "{\"type\":\"@webflow/XscpData\"}"), to: pasteboard)
        DesignClipboard.write(DesignClipboard.figmaItem(svg: "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"), to: pasteboard)
        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.count == 1)
        #expect(items[0].types == [.string])
        #expect(DesignClipboard.webflowJSON(on: pasteboard) == nil)
    }

    @Test("a large copy keeps every character")
    func large() throws {
        let pasteboard = pasteboard()
        defer { pasteboard.releaseGlobally() }
        let json = "{\"type\":\"@webflow/XscpData\",\"v\":\"" + String(repeating: "Northwind é 🎨 ", count: 100_000) + "\"}"
        DesignClipboard.write(DesignClipboard.webflowItem(json: json), to: pasteboard)
        #expect(DesignClipboard.webflowJSON(on: pasteboard) == json)
        #expect(pasteboard.pasteboardItems?.first?.string(forType: .string) == json)
    }
}
