import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Open website")
struct SourceLinkTests {
    func save(_ url: String, kind: SaveKind = .section, domain: String = "linear.app") -> Save {
        var save = Sample.save(kind: kind)
        save.source = Save.Source(url: url, domain: domain)
        return save
    }

    let hero = """
    <!doctype html><html><head><title>Northwind: plan and build</title><style>h1{color:red}</style>
    <script>var x = "never shown";</script></head>
    <body><section><span>New</span><h1>Northwind is a <em>hand-made</em> tool for sketching &amp; shipping pages</h1>
    <p>Meet the studio for small product teams.</p></section></body></html>
    """

    @Test("a section opens at its first visible words with a text fragment")
    func sectionFragment() throws {
        let url = try #require(SourceLink.openURL(for: save("https://northwind.example.com/features?ref=cv"), html: hero))
        #expect(url.absoluteString == "https://northwind.example.com/features?ref=cv#:~:text=Northwind%20is%20a%20hand%2Dmade%20tool%20for%20sketching%20%26")
    }

    @Test("visible words skip the head, scripts, styles and comments, keep inline tags together and stop at blocks")
    func visibleWords() {
        #expect(SourceLink.visibleWords(inHTML: hero) == "Northwind is a hand-made tool for sketching &")
        #expect(SourceLink.visibleWords(inHTML: "<!-- hi there you --><div>One</div><div>Two words here now</div>") == "Two words here now")
        #expect(SourceLink.visibleWords(inHTML: "<button>Get started</button>") == "Get started")
        #expect(SourceLink.visibleWords(inHTML: "<p>Caf&eacute; &#8212; open&nbsp;late &#x2192; now</p>") == "Caf&eacute; — open late → now")
        #expect(SourceLink.visibleWords(inHTML: "<svg><text>Logo text</text></svg><img src=a.png>") == nil)
        #expect(SourceLink.visibleWords(inHTML: "<div>   </div>") == nil)
        #expect(SourceLink.visibleWords(inHTML: "<p>a</p>") == nil)
        #expect(SourceLink.visibleWords(inHTML: "<p>Line<br>break here</p>") == "Line break here")
    }

    @Test("at most eight words and 80 characters, cut at a word")
    func limits() throws {
        let long = "<p>one two three four five six seven eight nine ten</p>"
        #expect(SourceLink.visibleWords(inHTML: long) == "one two three four five six seven eight")
        let wide = "<p>" + Array(repeating: "abcdefghijklmnopqrstu", count: 6).joined(separator: " ") + "</p>"
        let words = try #require(SourceLink.visibleWords(inHTML: wide))
        #expect(words.count <= 80)
        #expect(words.split(separator: " ").count == 3)
    }

    @Test("characters that mean something in a text fragment are always encoded")
    func encoding() {
        #expect(SourceLink.encodeTerm("a-b, c&d #e é") == "a%2Db%2C%20c%26d%20%23e%20%C3%A9")
        #expect(SourceLink.encodeTerm("plain.text_~") == "plain.text_~")
    }

    @Test("an existing fragment is kept and an old directive replaced")
    func existingFragment() throws {
        let words = "<h2>Pricing that scales</h2>"
        let anchored = try #require(SourceLink.openURL(for: save("https://a.com/p#plans"), html: words))
        #expect(anchored.absoluteString == "https://a.com/p#plans:~:text=Pricing%20that%20scales")
        let old = try #require(SourceLink.openURL(for: save("https://a.com/p#:~:text=old"), html: words))
        #expect(old.absoluteString == "https://a.com/p#:~:text=Pricing%20that%20scales")
    }

    @Test("links, pages, images and saves without words open the plain page")
    func plainPage() throws {
        for kind in [SaveKind.link, .page, .post, .video, .image, .icon, .font, .colours] {
            #expect(SourceLink.openURL(for: save("https://a.com/x", kind: kind), html: hero)?.absoluteString == "https://a.com/x")
        }
        #expect(SourceLink.openURL(for: save("https://a.com/x"), html: nil)?.absoluteString == "https://a.com/x")
        #expect(SourceLink.openURL(for: save("https://a.com/x"), html: "<img src=a.png>")?.absoluteString == "https://a.com/x")
    }

    @Test("only http and https pages open; files, scripts and broken addresses never do")
    func onlyWeb() {
        for bad in ["javascript:alert(1)", "data:text/html,hi", "file:photo.png", "ftp://a.com/x", "https://", "not a url", ""] {
            #expect(SourceLink.openURL(for: save(bad), html: hero) == nil)
        }
        #expect(SourceLink.webURL(save("HTTPS://Linear.app/x")) != nil)
        #expect(SourceLink.webURL(save("  https://linear.app/x  ")) != nil)
    }

    @Test("a file from this Mac is local")
    func local() {
        #expect(SourceLink.isLocal(save(LibraryStore.localSourceURL(fileName: "photo.png"), kind: .image, domain: LibraryStore.localDomain)))
        #expect(!SourceLink.isLocal(save("https://linear.app")))
    }
}
