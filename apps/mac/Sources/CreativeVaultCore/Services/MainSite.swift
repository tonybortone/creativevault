import Foundation

/// The main site of a save's host: the one website its saves are grouped, filtered and opened
/// under. `designnotes.substack.com` and `substack.com` are one website, `substack.com`, the
/// same way every `x.com` save sits on one page.
///
/// The rule is the registrable domain of the host: the last two labels, or the last three
/// under a two part country suffix such as `co.uk` (`news.bbc.co.uk` is `bbc.co.uk`). Hosting
/// platforms such as `github.io` or `vercel.app` follow the same rule, so all of a platform's
/// sites are one website, as asked. Worked out on this Mac from the small lists below, with no
/// download and no dependency.
///
/// `source.domain` in save.json keeps the full host, so a save still says whose writing it is
/// (its source line, Open on…, Copy for AI). Nothing is rewritten: the main site is worked out
/// when the library is read.
public enum MainSite {
    /// One site under two names, by its other name's registrable domain. Each line is a name
    /// the site really serves pages from:
    /// - `twitter.com` is X's old name, and its links still open X.
    /// - `youtu.be` is YouTube's short link host.
    /// - `threads.com` is the newer name of Threads, which the Content page knows as threads.net.
    public static let aliases: [String: String] = [
        "twitter.com": "x.com",
        "youtu.be": "youtube.com",
        "threads.com": "threads.net",
    ]

    /// Second level labels that, under any two letter country code, are a suffix of their own:
    /// `com.pe`, `gob.cl`, `org.es`. A site name sits one label before them. Short labels that
    /// are also real site names (`ad.nl` is a newspaper) are only in `twoPartSuffixes`.
    static let countrySecondLevels: Set<String> = [
        "ac", "co", "com", "edu", "gov", "govt", "net", "org", "mil", "nic", "gob", "ltd", "plc", "nhs", "sch", "police",
    ]

    /// Two part suffixes outside that pattern, or worth naming on their own.
    static let twoPartSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "me.uk", "ltd.uk", "plc.uk", "net.uk", "sch.uk", "nhs.uk",
        "com.au", "net.au", "org.au", "edu.au", "gov.au", "asn.au", "id.au",
        "co.nz", "net.nz", "org.nz", "govt.nz", "ac.nz", "geek.nz", "school.nz",
        "co.jp", "ne.jp", "or.jp", "ac.jp", "go.jp", "ad.jp", "ed.jp", "gr.jp", "lg.jp",
        "com.br", "net.br", "org.br", "gov.br", "blog.br", "art.br",
        "com.mx", "org.mx", "gob.mx", "edu.mx", "co.in", "net.in", "org.in", "gov.in", "ac.in", "firm.in",
        "co.za", "org.za", "gov.za", "ac.za", "web.za",
        "com.cn", "net.cn", "org.cn", "gov.cn", "edu.cn",
        "com.tr", "net.tr", "org.tr", "gov.tr", "edu.tr",
        "co.kr", "or.kr", "go.kr", "ac.kr", "ne.kr", "re.kr",
        "com.sg", "edu.sg", "gov.sg", "org.sg", "com.hk", "org.hk", "gov.hk", "edu.hk", "net.hk",
        "com.tw", "org.tw", "gov.tw", "edu.tw", "idv.tw", "com.ar", "gob.ar", "org.ar",
        "co.il", "org.il", "ac.il", "gov.il", "com.my", "org.my", "gov.my", "edu.my",
        "com.ph", "gov.ph", "org.ph", "com.vn", "gov.vn", "edu.vn", "net.vn",
        "co.id", "or.id", "go.id", "ac.id", "web.id", "co.th", "or.th", "go.th", "ac.th", "in.th",
        "com.pk", "com.eg", "com.sa", "com.ng", "com.co", "com.pe", "com.ve", "com.ua", "co.ke",
    ]

    private static let cache = Cache()

    /// The main site of `host`, a save's `source.domain`. Hosts that are not a site's name are
    /// left exactly as they are: an empty domain, "This Mac", `localhost`, a single label
    /// host, an IP address (v4 or v6) and a host with a port.
    public static func of(_ host: String) -> String {
        if let known = cache.value(for: host) { return known }
        let site = compute(host)
        cache.store(site, for: host)
        return site
    }

    static func compute(_ raw: String) -> String {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        // Not a host name: left as it was written.
        if host.isEmpty || host.contains(":") || host.contains("[") || host.contains(" ") || host.contains("/") { return raw }
        var labels = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard labels.count >= 2, !labels.contains(where: \.isEmpty) else { return raw }
        // An IPv4 address.
        if labels.count == 4, labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) { return raw }
        let length = suffixLength(labels) + 1
        if labels.count > length { labels.removeFirst(labels.count - length) }
        let site = labels.joined(separator: ".")
        return aliases[site] ?? site
    }

    /// How many labels at the end of the host are its public suffix: 2 for `co.uk`, else 1.
    static func suffixLength(_ labels: [String]) -> Int {
        guard labels.count >= 3 else { return 1 }
        let tld = labels[labels.count - 1]
        let second = labels[labels.count - 2]
        if twoPartSuffixes.contains("\(second).\(tld)") { return 2 }
        // A two letter country code with a generic second level, such as com.pe or gob.cl.
        let isCountry = tld.count == 2 && tld.allSatisfy { $0.isASCII && $0.isLetter }
        return isCountry && countrySecondLevels.contains(second) ? 2 : 1
    }

    /// Main sites are read for every save on every snapshot, so each host is worked out once.
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var sites: [String: String] = [:]

        func value(for host: String) -> String? {
            lock.lock()
            defer { lock.unlock() }
            return sites[host]
        }

        func store(_ site: String, for host: String) {
            lock.lock()
            defer { lock.unlock() }
            // Hosts are few next to saves; a library with more than this is not normal use.
            if sites.count > 50_000 { sites.removeAll(keepingCapacity: true) }
            sites[host] = site
        }
    }
}

extension LibraryFilter {
    /// The same page with a website named by its main site, so an old route or page key
    /// for a writer (`website/designnotes.substack.com`) opens `substack.com`.
    public var mainSite: LibraryFilter {
        if case .website(let host) = self { return .website(MainSite.of(host)) }
        return self
    }
}
