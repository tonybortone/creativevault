import CreativeVaultCore
import SwiftUI

/// What a prompt, code or board card shows in its picture area. A prompt with a result shows
/// that picture full bleed (`EdgeToEdgeImage`, through `previewURL`); these are drawn from the
/// save's own text and pictures instead. Text is read only from a file on this Mac, at most
/// 4 KB of it, off the main thread.
enum KindExcerpt {
    /// What a card's excerpt depends on: the text file and when it last changed, so an edit
    /// shows on the card without waiting for a new path.
    static func stamp(_ item: SavedItem) -> String {
        guard let url = item.textURL else { return item.id }
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return "\(url.path)#\(date?.timeIntervalSince1970 ?? 0)"
    }

    /// The first 4 KB of a save's text, or nil when it is not on this Mac yet.
    static func read(_ url: URL?) async -> String? {
        guard let url else { return nil }
        // Not on this Mac yet (iCloud Drive, Dropbox or another provider): asked for, never read.
        guard await CloudDownloads.shared.isLocalOrRequest(url) else { return nil }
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

    /// Markdown drawn as blocks: headings in larger type, list items with a bullet or their
    /// number, code in SF Mono, emphasis and links as they are. The front matter is left out.
    static func readable(_ text: String) -> AttributedString {
        var body = text
        if PromptText.readFrontMatter(text) != nil, text.count > 3,
           let close = text.range(of: "\n---", options: [], range: text.index(text.startIndex, offsetBy: 3)..<text.endIndex) {
            body = String(text[close.upperBound...]).trimmingCharacters(in: .newlines)
        }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full)
        guard let parsed = try? AttributedString(markdown: body, options: options) else { return AttributedString(body) }
        var result = AttributedString()
        var lastBlock: Int?
        var lastWasListItem = false
        for run in parsed.runs {
            let components = run.presentationIntent?.components ?? []
            var piece = AttributedString(parsed[run.range])
            let block = components.first?.identity
            let listItem = components.compactMap { component -> Int? in
                if case .listItem(let ordinal) = component.kind { return ordinal }
                return nil
            }.first
            if block != lastBlock {
                if lastBlock != nil { result += AttributedString(listItem != nil && lastWasListItem ? "\n" : "\n\n") }
                if let listItem {
                    let ordered = components.contains { if case .orderedList = $0.kind { return true } else { return false } }
                    result += AttributedString(ordered ? "\(listItem). " : "\u{2022} ")
                }
                lastBlock = block
                lastWasListItem = listItem != nil
            }
            for component in components {
                switch component.kind {
                case .header(let level):
                    piece.font = .system(size: level <= 1 ? 22 : level == 2 ? 19 : 17, weight: .semibold)
                case .codeBlock:
                    piece.font = CVFonts.systemMono(size: 14)
                default:
                    break
                }
            }
            if run.inlinePresentationIntent?.contains(.code) == true { piece.font = CVFonts.systemMono(size: 14) }
            result += piece
        }
        return result
    }

    /// The text as VoiceOver reads it: each variable as "variable subject".
    static func spoken(_ text: String, format: TextFormat) -> String {
        let keys = Set(PromptText.variables(in: text, format: format).map(\.key))
        guard !keys.isEmpty, let regex = try? NSRegularExpression(pattern: #"\{\{?([^{}\n]*)\}\}?"#) else { return text }
        var result = ""
        var cursor = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text), let inner = Range(match.range(at: 1), in: text),
                  keys.contains(PromptText.key(for: String(text[inner]))) else { continue }
            result += text[cursor..<whole.lowerBound]
            result += "variable \(text[inner].trimmingCharacters(in: .whitespaces))"
            cursor = whole.upperBound
        }
        return result + text[cursor...]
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
        .task(id: KindExcerpt.stamp(item) + "#\(CloudDownloads.shared.token(for: item.textURL))") {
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
        .task(id: KindExcerpt.stamp(item) + "#\(CloudDownloads.shared.token(for: item.textURL))") {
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
            // Pictures are dropped on the open board, not on its card.
            if urls.isEmpty {
                AppIconImage(.squaresFour, size: 24)
                    .foregroundStyle(Theme.textTertiary)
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
