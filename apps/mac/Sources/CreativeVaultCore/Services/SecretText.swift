import Foundation

/// Secret keys in a prompt or a code save, the twin of `secretSpans` and `maskSecrets` in
/// `packages/core/src/privacy.ts`. Masked in Copy for AI and in the text a dragged card
/// carries, since both often land in an AI chat. Copy prompt, Copy code, Copy as Written and
/// the file on disk keep the user's text as written.
public enum SecretText {
    public static let replacement = "[secret removed]"

    /// Each pattern, with the capture group that holds the secret (0 for the whole match). A
    /// key prefix counts only where a token starts, so `.task-list-item` and URL slugs stay.
    private static let patterns: [(pattern: TextPattern, group: Int)] = [
        // OpenAI and Anthropic keys.
        (TextPattern(#"(?<![A-Za-z0-9_-])sk-[A-Za-z0-9_-]{20,}"#), 0),
        (TextPattern(#"(?<![A-Za-z0-9_-])ghp_[A-Za-z0-9]{36}"#), 0),
        (TextPattern(#"(?<![A-Za-z0-9_-])github_pat_[A-Za-z0-9_]{20,}"#), 0),
        (TextPattern(#"(?<![A-Za-z0-9_-])AKIA[A-Z0-9]{16}"#), 0),
        (TextPattern(#"(?<![A-Za-z0-9_-])xox[abposr]-[A-Za-z0-9-]{10,}"#), 0),
        (TextPattern(#"(?<![A-Za-z0-9_-])AIza[A-Za-z0-9_-]{35}"#), 0),
        (TextPattern(#"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----"#), 0),
        (TextPattern(#"(?<![A-Za-z0-9_-])eyJ[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,}"#), 0),
        // The quoted value of a key, secret, token or password, 12 characters or more.
        (TextPattern(#"(?:api_key|apikey|secret|token|password|passwd)["']?\s*[:=]\s*(["'])([^"'\n]{12,})\1"#, options: [.caseInsensitive]), 2),
    ]

    /// Where the secrets are, in order, overlapping spans merged.
    public static func spans(in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for (pattern, group) in patterns {
            for match in pattern.allMatches(in: text) {
                let range = group == 0 ? match.range : Range(match.result.range(at: group), in: text)
                if let range, !range.isEmpty { found.append(range) }
            }
        }
        found.sort { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = []
        for range in found {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    public static func containsSecret(_ text: String) -> Bool {
        patterns.contains { $0.pattern.matches(text) }
    }

    /// The text with `[secret removed]` in place of each secret.
    public static func mask(_ text: String) -> String {
        let found = spans(in: text)
        guard !found.isEmpty else { return text }
        var result = ""
        var cursor = text.startIndex
        for range in found {
            result += text[cursor..<range.lowerBound]
            result += replacement
            cursor = range.upperBound
        }
        result += text[cursor...]
        return result
    }
}
