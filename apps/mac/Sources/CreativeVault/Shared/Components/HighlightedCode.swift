import CreativeVaultCore
import SwiftUI

/// Code coloured with the existing accent text tones (`CodeHighlighter`), in SF Mono. The
/// tones reach 4.5:1 on the card and page surfaces in both modes. Built off the main thread
/// and kept by path and modification date, so scrolling a grid never highlights twice.
enum HighlightedCode {
    static func colour(for role: CodeToken.Role) -> Color {
        switch role {
        case .keyword: Theme.accentPurpleText
        case .string: Theme.accentGreenText
        case .number: Theme.accentOrangeText
        case .comment: Theme.textTertiary
        case .type: Theme.accentTealText
        case .tag: Theme.accentBlueText
        case .attribute, .property: Theme.accentIndigoText
        }
    }

    /// The text with its tokens coloured; the rest in `Theme.textPrimary`.
    static func attributed(_ text: String, language: String, size: CGFloat) -> AttributedString {
        var result = AttributedString(text)
        result.font = CVFonts.systemMono(size: size)
        result.foregroundColor = Theme.textPrimary
        for token in CodeHighlighter.tokens(in: text, language: language) {
            guard let lower = AttributedString.Index(token.range.lowerBound, within: result),
                  let upper = AttributedString.Index(token.range.upperBound, within: result) else { continue }
            result[lower..<upper].foregroundColor = colour(for: token.role)
        }
        return result
    }

    private struct Key: Hashable {
        var path: String
        var stamp: Date?
        var language: String
        var size: CGFloat
        var lines: Int
    }

    private final class Box: @unchecked Sendable {
        let value: AttributedString
        init(_ value: AttributedString) { self.value = value }
    }

    nonisolated(unsafe) private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 200
        return cache
    }()

    /// The first `lines` lines of a file, highlighted, from the cache when the file has not
    /// changed. Reads at most `TextFiles.displayPrefix` of the text.
    static func load(url: URL, text: String, language: String, size: CGFloat, lines: Int) async -> AttributedString {
        let stamp = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let key = "\(url.path)#\(stamp?.timeIntervalSince1970 ?? 0)#\(language)#\(size)#\(lines)" as NSString
        if let hit = cache.object(forKey: key) { return hit.value }
        let value = await Task.detached(priority: .userInitiated) { () -> AttributedString in
            let shown = String(TextFiles.displayPrefix(text).shown)
            let cut = lines == .max ? shown : shown.split(separator: "\n", maxSplits: lines, omittingEmptySubsequences: false).prefix(lines).joined(separator: "\n")
            return attributed(cut, language: language, size: size)
        }.value
        cache.setObject(Box(value), forKey: key)
        return value
    }
}
