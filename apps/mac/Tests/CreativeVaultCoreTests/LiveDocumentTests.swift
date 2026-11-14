import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Live tab document")
struct LiveDocumentTests {
    @Test("the policy comes first in head, and the saved CSS last, in a full document")
    func fullDocument() throws {
        let html = "<!doctype html><HTML lang=en><Head><title>x</title><link rel=stylesheet href=styles.css></Head><body><h1>Hi</h1></body></HTML>"
        let doc = LiveDocument.build(html: html, css: "h1{color:red}")
        let head = try #require(doc.range(of: "<Head>"))
        let policy = try #require(doc.range(of: "Content-Security-Policy"))
        let title = try #require(doc.range(of: "<title>"))
        #expect(head.upperBound < policy.lowerBound && policy.lowerBound < title.lowerBound)
        let style = try #require(doc.range(of: "<style>\nh1{color:red}\n</style>"))
        let close = try #require(doc.range(of: "</Head>"))
        #expect(style.upperBound <= close.lowerBound)
        #expect(doc.contains("<h1>Hi</h1>"))
    }

    @Test("a document without head, and a bare fragment, get one")
    func noHead() {
        let noHead = LiveDocument.build(html: "<html><body><p>Hi</p></body></html>", css: nil)
        #expect(noHead.hasPrefix("<html><head><meta charset=\"utf-8\">"))
        #expect(noHead.contains("<p>Hi</p>"))
        let fragment = LiveDocument.build(html: "<section><p>Hi</p></section>", css: "p{}")
        #expect(fragment.hasPrefix("<!doctype html><html><head><meta charset=\"utf-8\">"))
        #expect(fragment.contains("<style>\np{}\n</style></head><body><section><p>Hi</p></section></body></html>"))
    }

    @Test("a header element is not mistaken for head, and CSS cannot close its style tag")
    func tricky() throws {
        let doc = LiveDocument.build(html: "<html><body><header>Top</header></body></html>", css: "a{} </STYLE><script>alert(1)</script>")
        #expect(doc.contains("<header>Top</header>"))
        #expect(doc.hasPrefix("<html><head><meta"))
        #expect(!doc.contains("</STYLE><script>"))
        #expect(doc.contains("<\\/style><script>alert(1)</script>\n</style>"))
    }

    @Test("the policy allows no network, and the rules block everything but about and data")
    func lockedDown() throws {
        let policy = LiveDocument.contentSecurityPolicy
        #expect(policy.hasPrefix("default-src 'none'"))
        #expect(!policy.contains("http"))
        #expect(!policy.contains("script-src"))
        let rules = try #require(JSONSerialization.jsonObject(with: Data(LiveDocument.contentRules.utf8)) as? [[String: [String: String]]])
        #expect(rules.count == 3)
        #expect(rules[0]["trigger"]?["url-filter"] == ".*" && rules[0]["action"]?["type"] == "block")
        #expect(rules.dropFirst().allSatisfy { $0["action"]?["type"] == "ignore-previous-rules" })
        #expect(Set(rules.dropFirst().compactMap { $0["trigger"]?["url-filter"] }) == ["^about:", "^data:"])
    }

    @Test("widths: as captured from box, kept in range; zoom never above 1")
    func widths() {
        var save = Sample.save()
        #expect(LiveDocument.capturedWidth(save) == 1280)
        save.box = .init(width: 1200, height: 550)
        #expect(LiveDocument.capturedWidth(save) == 1200)
        save.box = .init(width: 90, height: 20)
        #expect(LiveDocument.capturedWidth(save) == 320)
        save.box = .init(width: 9000, height: 20)
        #expect(LiveDocument.capturedWidth(save) == 2560)
        #expect(LiveDocument.zoom(cssWidth: 1440, available: 720) == 0.5)
        #expect(LiveDocument.zoom(cssWidth: 375, available: 720) == 1)
        #expect(LiveDocument.presetWidths == [375, 768, 1280, 1440])
    }
}
