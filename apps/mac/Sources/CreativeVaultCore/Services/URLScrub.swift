import Foundation

/// The Swift twin of `scrubUrl` in `packages/core/src/privacy.ts`, for addresses read from
/// the clipboard and for Add a Post. A saved address goes into `save.json` and from there to
/// AI apps through Copy for AI, so magic links, signed addresses and tokens must not travel
/// with it.
public enum URLScrub {
    /// Drops query parameters that look secret or signed, and a fragment that holds
    /// parameters (OAuth puts `#access_token=` there). A plain anchor such as `#pricing`
    /// stays. Text that is not an http or https address comes back as it was, and so does an
    /// address with nothing to remove, byte for byte.
    public static func scrub(_ value: String) -> String {
        guard var components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              components.host?.isEmpty == false
        else { return value }
        var changed = false
        if let items = components.percentEncodedQueryItems {
            let kept = items.filter { item in
                let name = item.name.removingPercentEncoding ?? item.name
                return !isSecretParameter(name)
            }
            if kept.count != items.count {
                changed = true
                components.percentEncodedQueryItems = kept.isEmpty ? nil : kept
            }
        }
        if let fragment = components.percentEncodedFragment, fragment.contains("=") {
            components.percentEncodedFragment = nil
            changed = true
        }
        guard changed else { return value }
        return components.string ?? value
    }

    /// Query parameter names that carry a secret or a signature. Whole words only for the
    /// short ones, so `keyword`, `codec` or `statement` stay.
    public static func isSecretParameter(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.hasPrefix("x-amz-") || lower.hasPrefix("x-goog-") { return true }
        if ["token", "secret", "passw", "signature", "session", "credential", "hmac"].contains(where: lower.contains) { return true }
        return wholeWord.matches(lower)
    }

    private static let wholeWord = TextPattern(#"(^|[_.-])(key|apikey|sig|auth|code|state|jwt|expires|otp|pwd|pass|sid|ticket|nonce|email)$"#)

    /// The domain a save shows for an address: the host in lower case, without `www.`.
    public static func domain(of value: String) -> String? {
        guard var host = URLComponents(string: value)?.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }
}
