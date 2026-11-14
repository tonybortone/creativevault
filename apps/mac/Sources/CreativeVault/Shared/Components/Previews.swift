import AppKit
import CreativeVaultCore
import ObjectiveC
import SwiftUI

/// Loads images off the main thread and keeps them in memory.
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, NSImage>()

    init() { cache.countLimit = 400 }

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> NSImage? {
        if let image = cached(url) { return image }
        let image = await Task.detached(priority: .userInitiated) { () -> NSImage? in
            let image = NSImage(contentsOf: url)
            _ = image?.traits // measured here, off the main thread, once
            return image
        }.value
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }

    func removeAll() { cache.removeAllObjects() }
}

/// Card, row and stack previews: downsampled copies (`Thumbnail`), never full size decodes,
/// kept in memory, with each file's edge colour remembered so a card can show it at once
/// the next time, while its picture loads.
final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()

    struct Thumb: @unchecked Sendable {
        let image: NSImage
        /// The original's size on a Retina screen (half its pixels), not the copy's.
        let natural: CGSize
        let traits: ImageTraits
    }

    private final class Box {
        let thumb: Thumb
        init(_ thumb: Thumb) { self.thumb = thumb }
    }

    private let cache = NSCache<NSString, Box>()
    private let lock = NSLock()
    private var edges: [String: RGBColour] = [:]

    init() { cache.countLimit = 600 }

    private func key(_ url: URL, _ width: Int) -> NSString { "\(url.path)#\(width)" as NSString }

    func cached(_ url: URL, width: Int) -> Thumb? { cache.object(forKey: key(url, width))?.thumb }

    /// The edge colour of a file seen before, for the card to show while it loads.
    func edge(_ url: URL) -> RGBColour? { lock.withLock { edges[url.path] } }

    func load(_ url: URL, width: Int) async -> Thumb? {
        if let hit = cached(url, width: width) { return hit }
        let thumb = await Task.detached(priority: .userInitiated) { () -> Thumb? in
            if let result = Thumbnail.make(url: url, targetWidth: width) {
                let image = NSImage(cgImage: result.image, size: NSSize(width: result.image.width, height: result.image.height))
                return Thumb(image: image, natural: PreviewFit.naturalSize(pixels: result.pixelSize), traits: result.traits)
            }
            // SVG, which ImageIO does not read: AppKit draws the vector, which is small.
            guard let image = NSImage(contentsOf: url) else { return nil }
            return Thumb(image: image, natural: image.naturalPointSize, traits: image.traits)
        }.value
        if let thumb {
            cache.setObject(Box(thumb), forKey: key(url, width))
            if let edge = thumb.traits.edge { lock.withLock { edges[url.path] = edge } }
        }
        return thumb
    }

    func removeAll() {
        cache.removeAllObjects()
        lock.withLock { edges.removeAll() }
    }
}

extension Color {
    init(_ colour: RGBColour) {
        self.init(.sRGB, red: colour.red, green: colour.green, blue: colour.blue)
    }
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

/// A saved image exactly in the middle of its space both ways, whole, never cropped
/// (`PreviewFit`). A small thing (an icon, a button, a line of text) grows towards
/// `readableShare` of the space's width, at most twice its natural size so it stays sharp;
/// a big one shrinks to fit. A cut out image (a logo on a clear background) sits straight on
/// the canvas without a frame, on a backing of the opposite neutral when it would vanish
/// into the canvas, like a black logo in dark mode. Anything else is framed: rounded, a
/// hairline and a soft shadow.
struct CenteredImage: View {
    let image: NSImage
    var cornerRadius: CGFloat = 9
    var shadow = true
    var readableShare: CGFloat = 0.45
    /// The original's size when `image` is a downsampled copy.
    var naturalSize: CGSize? = nil
    /// Grow towards this long side instead of `readableShare` of the width, by up to `upscale`.
    var readableLongSide: CGFloat? = nil
    var upscale: CGFloat = PreviewFit.maxUpscale
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let traits = image.traits
            let backed = traits.needsBacking(onCanvasLuminance: scheme == .dark ? 0.11 : 0.96)
            let pad = backed ? min(24, max(8, min(proxy.size.width, proxy.size.height) * 0.08)) : 0
            let room = CGSize(width: max(0, proxy.size.width - pad * 2), height: max(0, proxy.size.height - pad * 2))
            let size = PreviewFit.size(natural: naturalSize ?? image.naturalPointSize, available: room, readableLongSide: readableLongSide ?? proxy.size.width * readableShare, upscale: upscale)
            Group {
                if backed {
                    picture(size)
                        .padding(pad)
                        .background(scheme == .dark ? Color(white: 0.93) : Color(white: 0.16), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                } else if traits.isCutOut {
                    picture(size)
                } else {
                    picture(size)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Theme.lineHairline))
                        .shadow(color: shadow ? Shadows.floatColor : .clear, radius: 10, y: 5)
                }
            }
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }

    private func picture(_ size: CGSize) -> some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: size.width, height: size.height)
    }
}

/// The detail stage: the saved image in the middle with the same room on every side. A page
/// much taller than the stage scrolls at a readable width instead of shrinking to a sliver.
struct PreviewStage<Placeholder: View>: View {
    let url: URL?
    var padding: CGFloat = 40
    var label: String
    /// An icon or a tiny image grows to about a third of the stage, with Actual size.
    var growsSmall = false
    @ViewBuilder var placeholder: Placeholder
    @ViewState private var image: NSImage?
    @ViewState private var actualSize = false

    var body: some View {
        GeometryReader { proxy in
            let room = CGSize(width: max(0, proxy.size.width - padding * 2), height: max(0, proxy.size.height - padding * 2))
            if let image {
                let natural = image.naturalPointSize
                if PreviewFit.scrolls(natural: natural, available: room) {
                    let size = PreviewFit.scrollingSize(natural: natural, width: room.width, readableLongSide: room.width * 0.4)
                    ScrollView(.vertical) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: size.width, height: size.height)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.lineHairline))
                            .frame(maxWidth: .infinity)
                            .padding(padding)
                    }
                    .accessibilityLabel(label)
                } else {
                    let small = growsSmall && PreviewFit.isSmall(natural)
                    let grown = small && !actualSize
                    CenteredImage(
                        image: image,
                        readableShare: 0.4,
                        readableLongSide: grown ? PreviewFit.smallReadableLongSide(available: room) : nil,
                        // A vector icon stays sharp at any size; a tiny bitmap only grows 4x
                        // before it blurs.
                        upscale: grown ? (url?.pathExtension.lowercased() == "svg" ? 16 : 4) : PreviewFit.maxUpscale
                    )
                    .padding(padding)
                    .accessibilityElement()
                    .accessibilityLabel(label)
                    .overlay(alignment: .bottom) {
                        if small {
                            Pill(title: "Actual size", isSelected: actualSize, size: .small) {
                                withCVAnimation { actualSize.toggle() }
                            }
                            .fixedSize()
                            .padding(.bottom, 16)
                            .help("Show it at its real size")
                        }
                    }
                }
            } else {
                placeholder
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            image = ImageCache.shared.cached(url)
            if image == nil { image = await ImageCache.shared.load(url) }
        }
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
    /// The size of a capture on a Retina screen: half its pixels, since captures are 2x.
    /// A vector image (SVG) has no pixels and keeps its own size.
    var naturalPointSize: CGSize {
        let pixels = representations.reduce(CGSize.zero) { CGSize(width: max($0.width, CGFloat($1.pixelsWide)), height: max($0.height, CGFloat($1.pixelsHigh))) }
        return pixels.width > 0 ? PreviewFit.naturalSize(pixels: pixels) : size
    }

    nonisolated(unsafe) private static var traitsKey: UInt8 = 0

    /// How see through and how light the image is (`ImageTraits`), measured once and kept.
    var traits: ImageTraits {
        if let box = objc_getAssociatedObject(self, &Self.traitsKey) as? TraitsBox { return box.value }
        let measured = cgImage(forProposedRect: nil, context: nil, hints: nil).map(ImageTraits.measure) ?? ImageTraits(transparentFraction: 0, luminance: nil)
        objc_setAssociatedObject(self, &Self.traitsKey, TraitsBox(measured), .OBJC_ASSOCIATION_RETAIN)
        return measured
    }
}

private final class TraitsBox: NSObject {
    let value: ImageTraits
    init(_ value: ImageTraits) { self.value = value }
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
                if item.previewURL != nil {
                    EdgeToEdgeImage(url: item.previewURL, kind: item.kind, placeholder: item.savedColour, minInset: 4, cornerRadius: 3)
                } else if [.link, .post, .video, .page].contains(item.kind) {
                    Theme.surfacePage.overlay { Favicon(url: item.faviconURL, domain: item.domain, size: iconSize) }
                } else {
                    KindPlaceholder(kind: item.kind, colourful: colourful, iconSize: iconSize)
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
/// Files from this Mac show a laptop, as their Stack pile does.
struct Favicon: View {
    let url: URL?
    let domain: String
    var size: CGFloat = 16

    var body: some View {
        Group {
            if domain == LibraryStore.localDomain {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: size * 0.6, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: size, height: size)
                    .background(Theme.surfaceControl)
            } else if let brand = SourceBrand(domain: domain), brand.glyph != nil {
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

