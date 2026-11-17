import CreativeVaultCore
import SwiftUI

/// What a prompt, code or board card shows in its picture area. A prompt with a result shows
/// that picture full bleed (`EdgeToEdgeImage`, through `previewURL`); these are drawn from the
/// save's own text and pictures instead. Text is read only from a file on this Mac, at most
/// 4 KB of it, off the main thread.
enum KindExcerpt {
    /// The first 4 KB of a save's text, or nil when it is not on this Mac yet.
    static func read(_ url: URL?) async -> String? {
        guard let url else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> String? in
            if let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus,
               status == .notDownloaded {
                return nil
            }
            guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: 4096) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }.value
    }

    /// A prompt's text with its variables as soft yellow pills, the pair `KindTag` uses.
    static func prompt(_ text: String, format: TextFormat, size: CGFloat) -> AttributedString {
        var result = AttributedString(text)
        result.font = .system(size: size, weight: .regular)
        result.foregroundColor = Theme.textPrimary
        let keys = Set(PromptText.variables(in: text, format: format).map(\.key))
        guard !keys.isEmpty, let regex = try? NSRegularExpression(pattern: #"\{\{?([^{}\n]*)\}\}?"#) else { return result }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text), let inner = Range(match.range(at: 1), in: text),
                  keys.contains(PromptText.key(for: String(text[inner]))),
                  let lower = AttributedString.Index(whole.lowerBound, within: result),
                  let upper = AttributedString.Index(whole.upperBound, within: result) else { continue }
            result[lower..<upper].foregroundColor = AccentTones.yellow.text
            result[lower..<upper].backgroundColor = AccentTones.yellow.tint
        }
        return result
    }
}

/// A prompt with no result yet: its first lines on the card surface, fading out at the
/// bottom. A skill shows its name and description.
struct PromptSheetPreview: View {
    let item: SavedItem
    @ViewState private var text: AttributedString?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.surfaceCard
            VStack(alignment: .leading, spacing: 6) {
                if item.isSkill, let skill = item.save.prompt?.skill {
                    Text(skill.name ?? item.title)
                        .textStyle(.label)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if let description = skill.description {
                        Text(description)
                            .textStyle(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } else if let text {
                    Text(text)
                        .lineSpacing(2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .mask(FadeOut())
        }
        .task(id: item.textURL?.path ?? item.id) {
            guard !item.isSkill, let raw = await KindExcerpt.read(item.textURL) else { return }
            text = KindExcerpt.prompt(raw, format: item.save.prompt?.textFormat ?? .text, size: 13)
        }
    }
}

/// A code save: its first 10 lines, highlighted, in SF Mono 12, fading out at the bottom.
struct CodeExcerptPreview: View {
    let item: SavedItem
    @ViewState private var code: AttributedString?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.surfaceCard
            if let code {
                Text(code)
                    .lineSpacing(3)
                    .lineLimit(10)
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .mask(FadeOut())
            }
        }
        .task(id: item.textURL?.path ?? item.id) {
            guard let url = item.textURL, let raw = await KindExcerpt.read(url) else { return }
            code = await HighlightedCode.load(url: url, text: raw, language: item.save.code?.language ?? CodeLanguage.plainText, size: 12, lines: 10)
        }
    }
}

/// A board's first pictures, edge to edge like a picture: one fills; two sit side by side;
/// three are one large on the left and two stacked on the right; four or more are a 2 × 2
/// grid. A 2 pt gap in the card surface.
struct BoardCollagePreview: View {
    let item: SavedItem

    var body: some View {
        let urls = Array(item.boardImageURLs.prefix(4))
        GeometryReader { proxy in
            let gap: CGFloat = 2
            let size = proxy.size
            let frames = BoardCover.frames(count: urls.count, in: size, gap: gap)
            ZStack(alignment: .topLeading) {
                Theme.surfaceCard
                ForEach(Array(zip(urls.indices, frames)), id: \.0) { index, frame in
                    EdgeToEdgeImage(url: urls[index], kind: .image, fills: true)
                        .frame(width: frame.width, height: frame.height)
                        .clipped()
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
        .overlay {
            if urls.isEmpty {
                VStack(spacing: 8) {
                    AppIconImage(.squaresFour, size: 24)
                        .foregroundStyle(Theme.textTertiary)
                    Text("Drop images to add them to this board")
                        .textStyle(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            }
        }
    }
}

/// Fades text out over the bottom third of a card.
private struct FadeOut: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.62), .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}
