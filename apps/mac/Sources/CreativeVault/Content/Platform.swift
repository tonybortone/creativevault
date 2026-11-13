import Foundation

/// Platforms on the Content page.
enum Platform: String, CaseIterable, Identifiable {
    case x, substack, linkedin, threads, instagram, youtube, tiktok

    var id: String { rawValue }

    init?(domain: String) {
        let domain = Platform.normalisedDomain(domain)
        guard let match = Platform.allCases.first(where: { domain == $0.domain || domain.hasSuffix(".\($0.domain)") || $0.aliases.contains(domain) }) else { return nil }
        self = match
    }

    var name: String {
        switch self {
        case .x: "X"
        case .substack: "Substack"
        case .linkedin: "LinkedIn"
        case .threads: "Threads"
        case .instagram: "Instagram"
        case .youtube: "YouTube"
        case .tiktok: "TikTok"
        }
    }

    var domain: String {
        switch self {
        case .x: "x.com"
        case .substack: "substack.com"
        case .linkedin: "linkedin.com"
        case .threads: "threads.net"
        case .instagram: "instagram.com"
        case .youtube: "youtube.com"
        case .tiktok: "tiktok.com"
        }
    }

    var aliases: [String] {
        switch self {
        case .x: ["twitter.com"]
        case .youtube: ["youtu.be"]
        case .threads: ["threads.com"]
        default: []
        }
    }

    var isVideo: Bool { self == .instagram || self == .youtube || self == .tiktok }

    static var written: [Platform] { allCases.filter { !$0.isVideo } }
    static var video: [Platform] { allCases.filter(\.isVideo) }

    /// `www.youtube.com` → `youtube.com`.
    static func normalisedDomain(_ host: String) -> String {
        var host = host.lowercased()
        for prefix in ["www.", "m.", "mobile."] where host.hasPrefix(prefix) { host.removeFirst(prefix.count) }
        return host
    }
}
