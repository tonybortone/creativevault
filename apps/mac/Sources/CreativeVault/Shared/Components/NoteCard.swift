import CreativeVaultCore
import SwiftUI

/// The words of a note's card: its first lines, read from `note.md` once per edit, at most
/// 8 KB of it, off the main thread, and only from a file on this Mac.
enum NoteCardText {
    private final class Entry {
        let lines: [NoteExcerptLine]
        init(lines: [NoteExcerptLine]) { self.lines = lines }
    }

    nonisolated(unsafe) private static let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.countLimit = 400
        return cache
    }()

    /// Changes when the note is edited, so the card reads it again.
    static func key(_ item: SavedItem) -> String {
        "\(item.folderURL.path)#\(item.save.editedAt?.timeIntervalSince1970 ?? 0)#\(item.title)"
    }

    static func cached(_ item: SavedItem) -> [NoteExcerptLine]? {
        cache.object(forKey: key(item) as NSString)?.lines
    }

    static func load(_ item: SavedItem) async -> [NoteExcerptLine] {
        if let hit = cached(item) { return hit }
        guard let url = item.textURL, await CloudDownloads.shared.isLocalOrRequest(url) else { return [] }
        let lines = await Task.detached(priority: .userInitiated) { () -> [NoteExcerptLine] in
            guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: 8192) else { return [] }
            return NoteMarkdown.excerpt(String(decoding: data, as: UTF8.self), lines: 12)
        }.value
        cache.setObject(Entry(lines: lines), forKey: key(item) as NSString)
        return lines
    }
}

/// A note in the grid: a square made only for notes, on the note paper. Its title, its first
/// lines with their list marks, a small note icon and when it was last edited.
struct NoteSquare: View {
    let item: SavedItem
    /// How many lines fit under the title at this card size.
    var lines = 5
    var reason: SearchReason? = nil
    @ViewState private var excerpt: [NoteExcerptLine] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(excerpt.prefix(lines).enumerated()), id: \.offset) { _, line in
                    NoteExcerptRow(line: line)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                AppIconImage(.note, size: 14)
                    .foregroundStyle(AccentTones.yellow.text)
                Text(Formatting.age(item.lastChanged))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                if item.save.starred {
                    AppIconImage(.starFill, size: 13)
                        .foregroundStyle(Theme.accentYellowText)
                        .transition(.opacity)
                }
                Spacer(minLength: 6)
                if let reason { ReasonChip(reason: reason) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NoteLooks.paper)
        .onAppear { if let hit = NoteCardText.cached(item) { excerpt = hit } }
        .task(id: NoteCardText.key(item)) { excerpt = await NoteCardText.load(item) }
    }
}

/// One line of a note's card, with its bullet, dash, number or checkbox.
struct NoteExcerptRow: View {
    let line: NoteExcerptLine

    private var done: Bool {
        if case .checkbox(let checked) = line.marker { return checked }
        return false
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            marker
            Text(line.text)
                .font(line.style == .monospaced ? CVFonts.systemMono(size: 12) : .system(size: 13, weight: line.style == .body ? .regular : .semibold))
                .foregroundStyle(done ? Theme.textTertiary : Theme.textSecondary)
                .lineLimit(1)
        }
        .padding(.leading, CGFloat(line.indent) * 12)
    }

    @ViewBuilder
    private var marker: some View {
        switch line.marker {
        case .none:
            EmptyView()
        case .bullet:
            Circle().fill(Theme.textTertiary).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0.height + 3 }
        case .dash:
            Capsule().fill(Theme.textTertiary).frame(width: 7, height: 1.5).alignmentGuide(.firstTextBaseline) { $0.height + 4 }
        case .number(let number):
            Text(verbatim: "\(number).").font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.textTertiary)
        case .checkbox(let checked):
            AppIconImage(checked ? .checkCircleFill : .circle, size: 13)
                .foregroundStyle(checked ? AccentTones.yellow.text : Theme.textTertiary)
        }
    }
}

/// A note as a small picture: the List's thumbnail, a pile in Stack, a drag. The paper with
/// the note icon, and the title when there is room.
struct NoteThumbnail: View {
    let item: SavedItem
    var iconSize: CGFloat = 16

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                NoteLooks.paper
                if proxy.size.width >= 120 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        AppIconImage(.note, size: 14).foregroundStyle(AccentTones.yellow.text)
                    }
                    .padding(12)
                } else {
                    AppIconImage(.note, size: iconSize)
                        .foregroundStyle(AccentTones.yellow.text)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
