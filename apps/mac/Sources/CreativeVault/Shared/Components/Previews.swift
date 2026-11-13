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

/// Thumbnail of a save. Falls back to a soft tile with the kind icon.
struct SavePreview: View {
    let item: SavedItem
    var colourful = true
    var iconSize: CGFloat = 28

    var body: some View {
        FileImage(url: item.previewURL) {
            KindPlaceholder(kind: item.kind, colourful: colourful, iconSize: iconSize, title: placeholderTitle)
        }
        .accessibilityHidden(true)
    }

    private var placeholderTitle: String? {
        item.kind == .post || item.kind == .link ? item.title : nil
    }
}

struct KindPlaceholder: View {
    let kind: SaveKind
    var colourful = true
    var iconSize: CGFloat = 28
    var title: String? = nil

    var body: some View {
        ZStack {
            (colourful ? kind.tones.tint : Theme.surfaceCard)
            VStack(spacing: 10) {
                Image(systemName: kind.symbol)
                    .font(.system(size: iconSize, weight: .regular))
                    .foregroundStyle(colourful ? kind.tones.solid : Theme.textTertiary)
                if let title, iconSize >= 24 {
                    Text(title)
                        .textStyle(.label)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal, 24)
                }
            }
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

/// Bundled sample pictures (Resources/Previews), used in empty states.
enum BundledPreview: String {
    case section, colour, font

    var image: NSImage? {
        guard let url = Bundle.module.url(forResource: rawValue, withExtension: "png", subdirectory: "Previews")
            ?? Bundle.module.url(forResource: rawValue, withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }
}
