import Foundation
import SwiftUI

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

/// Sites whose favicons are poor, shown everywhere with the mark the Content page uses:
/// the Content page platforms plus other social and portfolio sites.
enum SourceBrand: String, CaseIterable {
    case x, substack, linkedin, threads, instagram, youtube, tiktok
    case pinterest, dribbble, behance, reddit, facebook, vimeo, medium, bluesky, mastodon

    init?(domain: String) {
        if let platform = Platform(domain: domain) {
            self.init(platform: platform)
            return
        }
        let host = Platform.normalisedDomain(domain)
        guard let match = SourceBrand.allCases.first(where: { brand in
            brand.domains.contains { host == $0 || host.hasSuffix(".\($0)") }
        }) else { return nil }
        self = match
    }

    init(platform: Platform) {
        self = SourceBrand(rawValue: platform.rawValue) ?? .x
    }

    var name: String {
        if let platform = Platform(rawValue: rawValue) { return platform.name }
        switch self {
        case .pinterest: return "Pinterest"
        case .dribbble: return "Dribbble"
        case .behance: return "Behance"
        case .reddit: return "Reddit"
        case .facebook: return "Facebook"
        case .vimeo: return "Vimeo"
        case .medium: return "Medium"
        case .bluesky: return "Bluesky"
        case .mastodon: return "Mastodon"
        default: return rawValue.capitalized
        }
    }

    private var domains: [String] {
        switch self {
        case .pinterest: ["pinterest.com", "pin.it"]
        case .dribbble: ["dribbble.com"]
        case .behance: ["behance.net"]
        case .reddit: ["reddit.com", "redd.it"]
        case .facebook: ["facebook.com", "fb.com"]
        case .vimeo: ["vimeo.com"]
        case .medium: ["medium.com"]
        case .bluesky: ["bsky.app"]
        case .mastodon: ["mastodon.social"]
        default: []
        }
    }

    /// The letter on the mark.
    var letter: String { String(name.prefix(1)) }
}

/// The mark of a social or portfolio site: its letter on the inverse chip, as on the Content page.
struct BrandMark: View {
    let brand: SourceBrand
    var size: CGFloat = 28

    var body: some View {
        Text(brand.letter)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(Theme.textOnInverse)
            .frame(width: size, height: size)
            .background(Theme.surfaceInverse, in: RoundedRectangle(cornerRadius: size >= 28 ? 7 : max(3, size * 0.25), style: .continuous))
            .accessibilityLabel(brand.name)
    }
}
