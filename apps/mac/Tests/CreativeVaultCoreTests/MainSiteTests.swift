import Foundation
import Testing
@testable import CreativeVaultCore

/// One website per main site: every save from a site's subdomains sits on that site's page.
@Suite("Main site")
struct MainSiteTests {
    @Test("a host becomes its registrable domain", arguments: [
        ("designnotes.substack.com", "substack.com"),
        ("substack.com", "substack.com"),
        ("www.substack.com", "substack.com"),
        ("m.youtube.com", "youtube.com"),
        ("music.youtube.com", "youtube.com"),
        ("youtube.com", "youtube.com"),
        ("a.b.c.example.org", "example.org"),
        ("x.com", "x.com"),
        ("linear.app", "linear.app"),
        ("news.bbc.co.uk", "bbc.co.uk"),
        ("bbc.co.uk", "bbc.co.uk"),
        ("www.gov.uk", "www.gov.uk"),
        ("service.example.gov.uk", "example.gov.uk"),
        ("cs.ox.ac.uk", "ox.ac.uk"),
        ("shop.example.org.uk", "example.org.uk"),
        ("www.abc.net.au", "abc.net.au"),
        ("news.com.au", "news.com.au"),
        ("www.smh.com.au", "smh.com.au"),
        ("www.nzherald.co.nz", "nzherald.co.nz"),
        ("news.yahoo.co.jp", "yahoo.co.jp"),
        ("www.example.ne.jp", "example.ne.jp"),
        ("www.example.or.jp", "example.or.jp"),
        ("loja.example.com.br", "example.com.br"),
        ("www.example.com.mx", "example.com.mx"),
        ("www.example.co.in", "example.co.in"),
        ("www.example.co.za", "example.co.za"),
        ("www.example.com.cn", "example.com.cn"),
        ("www.example.com.tr", "example.com.tr"),
        ("www.example.co.kr", "example.co.kr"),
        ("www.example.com.sg", "example.com.sg"),
        ("www.example.com.hk", "example.com.hk"),
        ("www.example.com.tw", "example.com.tw"),
        ("www.example.com.ar", "example.com.ar"),
        ("www.example.co.il", "example.co.il"),
        ("www.example.com.my", "example.com.my"),
        ("www.example.com.ph", "example.com.ph"),
        ("www.example.com.vn", "example.com.vn"),
        // Canada's government and provinces, and Austria's, have suffixes of their own.
        ("www.statcan.gc.ca", "statcan.gc.ca"),
        ("www.cbsa-asfc.gc.ca", "cbsa-asfc.gc.ca"),
        ("www.example.qc.ca", "example.qc.ca"),
        ("www.example.on.ca", "example.on.ca"),
        ("www.example.bc.ca", "example.bc.ca"),
        ("www.bmf.gv.at", "bmf.gv.at"),
        ("www.example.or.at", "example.or.at"),
        ("www.example.co.at", "example.co.at"),
        ("www.cbc.ca", "cbc.ca"),
        // A country suffix on its own is not a site to fold.
        ("co.uk", "co.uk"),
        ("gc.ca", "gc.ca"),
        // A short label that is also a site name stays a site.
        ("www.ad.nl", "ad.nl"),
        ("www.elcomercio.com.pe", "elcomercio.com.pe"),
        // Hosting platforms follow the same rule as Substack.
        ("someone.github.io", "github.io"),
        ("my-app.vercel.app", "vercel.app"),
        ("site.netlify.app", "netlify.app"),
        ("studio.framer.website", "framer.website"),
        ("portfolio.webflow.io", "webflow.io"),
        ("writer.medium.com", "medium.com"),
        ("blog.wordpress.com", "wordpress.com"),
        ("diary.blogspot.com", "blogspot.com"),
    ])
    func registrable(host: String, site: String) {
        #expect(MainSite.of(host) == site)
    }

    @Test("one site under two names is one website", arguments: [
        ("twitter.com", "x.com"),
        ("mobile.twitter.com", "x.com"),
        ("www.twitter.com", "x.com"),
        ("youtu.be", "youtube.com"),
        ("threads.com", "threads.net"),
    ])
    func aliases(host: String, site: String) {
        #expect(MainSite.of(host) == site)
        #expect(MainSite.aliases[MainSite.of(site)] == nil)
    }

    @Test("hosts that are not a site's name are left as they are", arguments: [
        "", "This Mac", "localhost", "intranet", "192.168.1.20", "10.0.0.1", "::1", "[::1]",
        "fe80::1%en0", "localhost:5173", "127.0.0.1:8080",
    ])
    func leftAlone(host: String) {
        #expect(MainSite.of(host) == host)
    }

    @Test("uppercase, a trailing dot, spaces around and punycode are read sensibly")
    func normalised() {
        #expect(MainSite.of("DesignNotes.Substack.COM") == "substack.com")
        #expect(MainSite.of("news.bbc.co.uk.") == "bbc.co.uk")
        #expect(MainSite.of("  m.youtube.com ") == "youtube.com")
        #expect(MainSite.of("shop.xn--bcher-kva.de") == "xn--bcher-kva.de")
        #expect(MainSite.of("www.xn--fiqs8s") == "www.xn--fiqs8s")
        #expect(MainSite.of("blog.bücher.de") == "bücher.de")
        #expect(MainSite.of(LibraryStore.localDomain) == LibraryStore.localDomain)
    }

    @Test("a save keeps its full host and knows its main site")
    func savedItem() {
        let item = MainSiteFixtures.item("a", host: "designnotes.substack.com", hours: 1)
        #expect(item.domain == "designnotes.substack.com")
        #expect(item.site == "substack.com")
        #expect(MainSiteFixtures.item("b", host: LibraryStore.localDomain, hours: 1).site == LibraryStore.localDomain)
    }
}

enum MainSiteFixtures {
    static func item(_ id: String, host: String, hours: Double, kind: SaveKind = .section, favicon: String? = nil) -> SavedItem {
        let source = Save.Source(url: host == LibraryStore.localDomain ? "file:///Users/me/\(id).png" : "https://\(host)/p/\(id)", domain: host, favicon: favicon)
        let save = Save(id: id, kind: kind, title: "Save \(id)", source: source, space: "inbox", createdAt: Date(timeIntervalSince1970: 1_000_000 - hours * 3600))
        return SavedItem(save: save, folderURL: URL(fileURLWithPath: "/tmp/cv-main-site/\(id)"), spaceFolder: "inbox")
    }

    /// Saves from Substack's own site, two writers, X under both its names, YouTube on the
    /// phone and a file from this Mac.
    static var library: [SavedItem] {
        [
            item("s1", host: "designnotes.substack.com", hours: 1, favicon: "favicon.png"),
            item("x1", host: "x.com", hours: 2),
            item("s2", host: "substack.com", hours: 3, favicon: "favicon.png"),
            item("t1", host: "twitter.com", hours: 4),
            item("s3", host: "otherwriter.substack.com", hours: 5),
            item("y1", host: "m.youtube.com", hours: 6),
            item("l1", host: LibraryStore.localDomain, hours: 7),
            item("s4", host: "designnotes.substack.com", hours: 8),
        ]
    }
}

@Suite("One website per main site")
struct MainSiteGroupingTests {
    var snapshot: LibrarySnapshot { LibrarySnapshot(items: MainSiteFixtures.library) }

    @Test("Substack and its writers are one website, with the right count, date and favicon")
    func websites() throws {
        let sites = snapshot.websites
        #expect(sites.map(\.domain) == ["substack.com", "x.com", "youtube.com"])
        let substack = try #require(sites.first)
        #expect(substack.saveCount == 4)
        #expect(substack.lastSaved == MainSiteFixtures.library[0].createdAt)
        #expect(substack.recent.map(\.id) == ["s1", "s2", "s3"])
        #expect(substack.hosts == ["designnotes.substack.com", "substack.com", "otherwriter.substack.com"])
        // The favicon of Substack's own site wins over a writer's newer one.
        #expect(substack.faviconURL == URL(fileURLWithPath: "/tmp/cv-main-site/s2/favicon.png"))
        #expect(sites[1].saveCount == 2)
    }

    @Test("with no save from the main host, the newest save's favicon shows")
    func newestFavicon() throws {
        let items = [
            MainSiteFixtures.item("a", host: "one.substack.com", hours: 1, favicon: "favicon.png"),
            MainSiteFixtures.item("b", host: "two.substack.com", hours: 2, favicon: "favicon.png"),
        ]
        let site = try #require(LibrarySnapshot(items: items).websites.first)
        #expect(site.faviconURL == URL(fileURLWithPath: "/tmp/cv-main-site/a/favicon.png"))
    }

    @Test("a website page shows every save of its main site, by any of its hosts")
    func filter() {
        #expect(snapshot.items(in: .website("substack.com")).map(\.id) == ["s1", "s2", "s3", "s4"])
        #expect(snapshot.items(in: .website("designnotes.substack.com")).map(\.id) == ["s1", "s2", "s3", "s4"])
        #expect(snapshot.items(in: .website("x.com")).map(\.id) == ["x1", "t1"])
        #expect(snapshot.items(in: .website("twitter.com")).map(\.id) == ["x1", "t1"])
        #expect(snapshot.count(.website("youtube.com")) == 1)
    }

    @Test("an old page key or route for a writer opens the main site")
    func oldRoute() {
        #expect(LibraryFilter(pageKey: "website/designnotes.substack.com") == .website("substack.com"))
        #expect(SaveSort.pageKey(.website("twitter.com")) == "website/x.com")
        // A sort the previous version kept for a writer's page still applies to the main site.
        #expect(SaveSort.stored(in: ["website/designnotes.substack.com": .name], for: .website("substack.com")) == .name)
        #expect(SaveSort.stored(in: ["website/substack.com": .kind, "website/designnotes.substack.com": .name], for: .website("substack.com")) == .kind)
        #expect(SaveSort.stored(in: ["all": .name], for: .website("substack.com")) == nil)
        #expect(SaveSort.stored(in: ["all": .name], for: .all) == .name)
        // Choosing Newest on the main site does not bring the writer's old sort back.
        let cleared = SaveSort.storing(.newest, for: .website("substack.com"), in: ["website/designnotes.substack.com": .name, "all": .kind])
        #expect(cleared == ["all": .kind])
        #expect(SaveSort.storing(.name, for: .website("twitter.com"), in: [:]) == ["website/x.com": .name])
        #expect(SaveSort.storing(.newest, for: .all, in: ["all": .name, "space/inbox": .kind]) == ["space/inbox": .kind])
    }

    @Test("Stack makes one pile per main site, and an old pile id still opens it")
    func piles() {
        let piles = SitePile.group(MainSiteFixtures.library)
        #expect(piles.map(\.id) == ["substack.com", "x.com", "youtube.com", LibraryStore.localDomain])
        #expect(piles[0].items.map(\.id) == ["s1", "s2", "s3", "s4"])
        #expect(piles[0].faviconURL == URL(fileURLWithPath: "/tmp/cv-main-site/s2/favicon.png"))
        #expect(SitePile.filter(MainSiteFixtures.library, pile: "otherwriter.substack.com").map(\.id) == ["s1", "s2", "s3", "s4"])
        #expect(SitePile.filter(MainSiteFixtures.library, pile: "twitter.com").map(\.id) == ["x1", "t1"])
        #expect(SitePile.filter(MainSiteFixtures.library, pile: LibraryStore.localDomain).map(\.id) == ["l1"])
        #expect(SitePile.site(of: MainSiteFixtures.library[0]) == "substack.com")
    }

    @Test("Sort by Website keeps a main site's saves together")
    func sortByWebsite() {
        let sorted = SaveSort.website.apply(MainSiteFixtures.library).map(\.id)
        #expect(sorted == ["s1", "s2", "s3", "s4", "x1", "t1", "y1", "l1"])
    }

    @Test("search filters by main site, and a writer's name finds the Substack website")
    func search() {
        let index = SearchIndex(snapshot: snapshot)
        #expect(Set(index.search("save", site: "substack.com").map(\.item.id)) == ["s1", "s2", "s3", "s4"])
        #expect(Set(index.search("save", site: "designnotes.substack.com").map(\.item.id)) == ["s1", "s2", "s3", "s4"])
        #expect(Set(index.search("save", site: "twitter.com").map(\.item.id)) == ["x1", "t1"])
        #expect(index.websites(matching: "designnotes").map(\.domain) == ["substack.com"])
        #expect(index.websites(matching: "twitter").map(\.domain) == ["x.com"])
        #expect(index.websites(matching: "substack").map(\.domain) == ["substack.com"])
        #expect(index.websites(matching: "nothing here").isEmpty)
        #expect(index.websites(matching: "designnotes").first?.matchedHost(["designnotes"]) == "designnotes.substack.com")
        #expect(index.websites(matching: "substack").first?.matchedHost(["substack"]) == nil)
        // A save from twitter.com is found by X's name too.
        #expect(index.search("x.com").map(\.item.id).contains("t1"))
    }
}
