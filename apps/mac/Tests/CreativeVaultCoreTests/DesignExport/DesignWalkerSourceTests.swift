import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Design walker source")
struct DesignWalkerSourceTests {
    @Test("the walker never fetches, imports, evaluates or waits for a frame")
    func nothingActive() {
        for banned in ["fetch(", "XMLHttpRequest", "import(", "eval(", "Function(", "requestAnimationFrame", "WebSocket", "sendBeacon", "innerHTML"] {
            #expect(!DesignWalker.source.contains(banned), "\(banned)")
        }
    }

    @Test("its arguments carry the CSS table and the limits")
    func arguments() {
        let arguments = DesignWalker.arguments(forceWidth: nil, page: true, cutHeight: 900)
        #expect(arguments["props"] as? [String] == CSSTable.properties)
        #expect(arguments["always"] as? [String] == CSSTable.always)
        #expect((arguments["initial"] as? [String: String])?["opacity"] == "1")
        #expect(arguments["forceWidth"] as? Double == 0)
        #expect(arguments["page"] as? Bool == true)
        #expect(arguments["maxElements"] as? Int == 4000)
        #expect(arguments["maxLines"] as? Int == 6000)
        #expect(arguments["maxTokens"] as? Int == 60000)
        #expect(arguments["maxLineChars"] as? Int == 10000)
        #expect(arguments["maxText"] as? Int == 2_000_000)
        #expect(DesignWalker.arguments(forceWidth: 640, page: false, cutHeight: 100)["forceWidth"] as? Double == 640)
    }

    @Test("every initial value names a collected property, and inherited ones are collected")
    func table() {
        let properties = Set(CSSTable.properties)
        #expect(Set(CSSTable.initial.keys).isSubset(of: properties))
        #expect(Set(CSSTable.always).isSubset(of: properties))
        #expect(Set(CSSTable.inherited).isSubset(of: properties))
        #expect(!properties.contains("width") && !properties.contains("height"))
        #expect(properties.count == CSSTable.properties.count)
    }
}
