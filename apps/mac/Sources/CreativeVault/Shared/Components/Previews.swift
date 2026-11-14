import AppKit
import CreativeVaultCore
import SwiftUI

/// Loads images off the main thread and keeps them in memory.
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, NSImage>()

    init() { cache.countLimit = 400 }

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> NSImage? {
        if let image = cached(url) { return image }
        let image = await Task.detached(priority: .userInitiated) { NSImage(contentsOf: url) }.value
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }

    func removeAll() { cache.removeAllObjects() }
}

/// A file image that fills its frame, with a placeholder while it loads.
struct FileImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: Placeholder
    @ViewState private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            image = ImageCache.shared.cached(url)
            if image == nil { image = await ImageCache.shared.load(url) }
        }
    }
}

/// Small thumbnail of a save (list rows, stacks, websites, search): its own preview, or a
/// preview drawn from its data (swatches, "Aa", favicon). The kind icon only when there is
/// nothing to show.
struct SavePreview: View {
    let item: SavedItem
    var colourful = true
    var iconSize: CGFloat = 28

    var body: some View {
        Group {
            switch item.kind {
            case .colours where !(item.save.colours ?? []).isEmpty && item.previewURL == nil:
                SwatchesPreview(colours: item.save.colours ?? [], showsHex: false)
            case .font where item.previewURL == nil:
                Theme.surfacePage.overlay {
                    Text("Aa")
                        .font(SavedFonts.font(files: item.fontURLs, family: item.save.fonts?.first?.family ?? item.title, size: iconSize))
                        .foregroundStyle(Theme.textPrimary)
                }
            default:
                FileImage(url: item.previewURL) {
                    if [.link, .post, .video, .page].contains(item.kind) {
                        Theme.surfacePage.overlay { Favicon(url: item.faviconURL, domain: item.domain, size: iconSize) }
                    } else {
                        KindPlaceholder(kind: item.kind, colourful: colourful, iconSize: iconSize)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Neutral tile with the kind icon. "Colourful previews" only tints the icon.
struct KindPlaceholder: View {
    let kind: SaveKind
    var colourful = true
    var iconSize: CGFloat = 28

    var body: some View {
        ZStack {
            Theme.surfaceCard
            Image(systemName: kind.symbol)
                .font(.system(size: iconSize, weight: .regular))
                .foregroundStyle(colourful ? kind.tones.solid : Theme.textTertiary)
        }
    }
}

/// Favicon of a source site, 16 or 20 px in rows. Falls back to the first letter.
struct Favicon: View {
    let url: URL?
    let domain: String
    var size: CGFloat = 16

    var body: some View {
        FileImage(url: url, contentMode: .fit) {
            Text(domain.first.map { String($0).uppercased() } ?? "•")
                .font(.system(size: size * 0.62, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: size, height: size)
                .background(Theme.surfaceControl)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size >= 28 ? 7 : 4, style: .continuous))
        .accessibilityHidden(true)
    }
}

