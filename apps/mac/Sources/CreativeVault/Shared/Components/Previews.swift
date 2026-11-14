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

/// A saved image, exactly in the middle of its space both ways, aspect kept, never cropped.
/// It never grows past its own size (captures are 2x, so half its pixels, at least 48 pt),
/// so a tiny icon stays crisp and centred instead of being blown up.
struct CenteredImage: View {
    let image: NSImage
    var cornerRadius: CGFloat = 9
    var shadow = true

    var body: some View {
        let natural = image.naturalPointSize
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Theme.lineHairline))
            .shadow(color: shadow ? Shadows.floatColor : .clear, radius: 10, y: 5)
            .frame(maxWidth: natural.width, maxHeight: natural.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

/// A file image, centred like `CenteredImage`, with a placeholder while it loads or when the
/// file is missing.
struct CenteredFileImage<Placeholder: View>: View {
    let url: URL?
    var cornerRadius: CGFloat = 9
    var shadow = true
    @ViewBuilder var placeholder: Placeholder
    @ViewState private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                CenteredImage(image: image, cornerRadius: cornerRadius, shadow: shadow)
            } else {
                placeholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            guard let url else { image = nil; return }
            image = ImageCache.shared.cached(url)
            if image == nil { image = await ImageCache.shared.load(url) }
        }
    }
}

extension NSImage {
    /// The size to show a capture at: half its pixels (captures are 2x), at least 48 pt on its
    /// short side so a small icon is still visible.
    var naturalPointSize: CGSize {
        let pixels = representations.reduce(CGSize.zero) { CGSize(width: max($0.width, CGFloat($1.pixelsWide)), height: max($0.height, CGFloat($1.pixelsHigh))) }
        var points = pixels.width > 0 ? CGSize(width: pixels.width / 2, height: pixels.height / 2) : size
        let shortSide = min(points.width, points.height)
        if shortSide > 0, shortSide < 48 {
            let scale = 48 / shortSide
            points = CGSize(width: points.width * scale, height: points.height * scale)
        }
        return points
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
                ZStack {
                    Theme.surfaceCard
                    CenteredFileImage(url: item.previewURL, cornerRadius: 3, shadow: false) {
                        if [.link, .post, .video, .page].contains(item.kind) {
                            Theme.surfacePage.overlay { Favicon(url: item.faviconURL, domain: item.domain, size: iconSize) }
                        } else {
                            KindPlaceholder(kind: item.kind, colourful: colourful, iconSize: iconSize)
                        }
                    }
                    .padding(4)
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

/// The icon of where a save came from, everywhere a source shows. Social and portfolio sites
/// get their real brand mark as a small app icon tile (`BrandTile`, Simple Icons), because
/// their favicons are poor; any other site its own saved favicon (`source.favicon`, a 128 px
/// PNG from the extension); with neither, the first letter in a neutral chip. Never a dot.
struct Favicon: View {
    let url: URL?
    let domain: String
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let brand = SourceBrand(domain: domain), brand.glyph != nil {
                BrandTile(brand: brand, size: size)
            } else {
                FileImage(url: url, contentMode: .fit) {
                    Text(domain.first.map { String($0).uppercased() } ?? "•")
                        .font(.system(size: size * 0.62, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: size, height: size)
                        .background(Theme.surfaceControl)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size >= 28 ? 7 : 4, style: .continuous))
        .accessibilityHidden(true)
    }
}

