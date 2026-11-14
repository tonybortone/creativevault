import AVFoundation
import AppKit
import CoreText
import CreativeVaultCore
import SwiftUI

// What a card shows: the real thing that was saved, never a generic icon.
//
// The extension writes `preview.webp` as the element alone, cropped to its border box plus
// shadow, at 2x or more and up to 2400 px on the long side, and `screenshot.png` at full
// resolution. The app draws the canvas around it: a soft neutral card with the preview as an
// "artboard", aspect kept, never cropped or stretched.

/// The inside of a save's card: an artboard with the saved preview, or a preview drawn from
/// the save's own data (colours, fonts, links, motion). It fills the whole card with the same
/// space above and below, so the saved thing sits exactly in the middle both ways; the card's
/// bottom row is laid over that bottom space (`CardBottomRow`).
struct SaveArtboard: View {
    let item: SavedItem
    /// True while the card is hovered or focused: motion previews play.
    var playing = false

    var body: some View {
        GeometryReader { proxy in
            // The same room on every side, at least enough for the bottom row, so the saved
            // thing sits exactly in the middle of the card both ways.
            let inset = max(proxy.size.width * 0.1, CardBottomRow.clearance)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(inset)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .colours where !(item.save.colours ?? []).isEmpty:
            DrawnArtboard { SwatchesPreview(colours: item.save.colours ?? []) }
        case .font:
            DrawnArtboard { FontSpecimenPreview(item: item) }
        case .motion:
            MotionPreview(item: item, playing: playing)
        case .link, .post, .video, .page:
            if item.previewURL != nil {
                ArtboardImage(url: item.previewURL, kind: item.kind)
            } else {
                DrawnArtboard { SitePreview(item: item) }
            }
        default:
            ArtboardImage(url: item.previewURL, kind: item.kind)
        }
    }
}

// MARK: Artboards

/// The saved preview at its own aspect ratio, rounded, with a soft shadow.
/// A save without a preview file, or with a file that is gone, says so.
struct ArtboardImage: View {
    let url: URL?
    let kind: SaveKind
    @ViewState private var state: LoadState = .loading

    enum LoadState: Equatable { case loading, loaded(NSImage), missing }

    var body: some View {
        ZStack {
            switch state {
            case .loading:
                Color.clear
            case .loaded(let image):
                CenteredImage(image: image)
            case .missing:
                PreviewMissing(kind: kind)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            guard let url else { state = .missing; return }
            if let image = ImageCache.shared.cached(url) { state = .loaded(image); return }
            state = await ImageCache.shared.load(url).map(LoadState.loaded) ?? .missing
        }
    }
}

/// A white (or dark) artboard for previews drawn from data.
struct DrawnArtboard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Theme.surfacePage
            .overlay { content }
            .aspectRatio(16.0 / 10.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.lineHairline))
            .shadow(color: Shadows.floatColor, radius: 10, y: 5)
    }
}

/// Only for an unknown kind or a missing file.
struct PreviewMissing: View {
    let kind: SaveKind

    var body: some View {
        VStack(spacing: 8) {
            KindPlaceholder(kind: kind, colourful: false, iconSize: 24)
                .frame(width: 44, height: 44)
            Text("Preview missing")
                .textStyle(.caption)
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

// MARK: Drawn from data

/// The saved colours as swatches, each with its hex.
struct SwatchesPreview: View {
    let colours: [Save.Colour]
    var showsHex = true

    var body: some View {
        GeometryReader { proxy in
            let shown = Array(colours.prefix(6))
            // Hex labels only when every swatch has room for the whole value at 12 pt.
            let roomy = showsHex && proxy.size.width / CGFloat(max(shown.count, 1)) >= 76
            HStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, colour in
                    Color(hex: colour.hex)
                        .overlay(alignment: .bottomLeading) {
                            if roomy {
                                Text(colour.hex.uppercased())
                                    .font(CVFonts.mono(size: 12))
                                    .foregroundStyle(HexColour.luminance(colour.hex) > 0.5 ? Color.black.opacity(0.7) : Color.white.opacity(0.85))
                                    .padding(8)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                }
            }
        }
    }
}

/// "Aa" in the saved font, with its family and weights. Uses the saved font files when there
/// are any, without installing them on the Mac.
struct FontSpecimenPreview: View {
    let item: SavedItem

    private var info: Save.FontInfo? { item.save.fonts?.first }
    private var family: String { info?.family ?? item.title }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.height * 0.42
            VStack(spacing: 4) {
                Text("Aa")
                    .font(SavedFonts.font(files: item.fontURLs, family: family, size: size))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(family)
                    .textStyle(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                if let weights = info?.weights, !weights.isEmpty {
                    Text(weights.map(String.init).joined(separator: " · "))
                        .font(CVFonts.mono(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 12)
        }
    }
}

/// A large favicon and the domain, for a link or post saved without an image.
struct SitePreview: View {
    let item: SavedItem

    var body: some View {
        VStack(spacing: 12) {
            Favicon(url: item.faviconURL, domain: item.domain, size: 40)
            Text(item.domain)
                .textStyle(.label)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
        }
        .padding(12)
    }
}

/// The animation's video: its first frame as the poster, looping muted while `playing`.
struct MotionPreview: View {
    let item: SavedItem
    let playing: Bool
    @ViewState private var poster: NSImage?
    @ViewState private var posterLoaded = false

    var body: some View {
        if let video = item.videoURL {
            ZStack {
                if let poster {
                    Image(nsImage: poster).resizable().aspectRatio(contentMode: .fit)
                }
                if playing {
                    LoopingVideo(url: video)
                }
            }
            .aspectRatio(posterAspect, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.lineHairline))
            .shadow(color: Shadows.floatColor, radius: 10, y: 5)
            .task(id: video) {
                if let preview = item.previewURL, let image = await ImageCache.shared.load(preview) {
                    poster = image
                } else {
                    poster = await VideoPoster.firstFrame(of: video)
                }
                posterLoaded = true
            }
        } else {
            ArtboardImage(url: item.previewURL, kind: item.kind)
        }
    }

    private var posterAspect: CGFloat {
        guard let poster, poster.size.height > 0 else { return 16.0 / 10.0 }
        return poster.size.width / poster.size.height
    }
}

// MARK: Helpers

/// Fonts made straight from saved files, cached, never registered with the system.
enum SavedFonts {
    nonisolated(unsafe) private static var descriptors: [URL: CTFontDescriptor] = [:]
    private static let lock = NSLock()

    static func font(files: [URL], family: String, size: CGFloat) -> Font {
        for url in files {
            if let descriptor = descriptor(for: url) {
                return Font(NSFont(descriptor: descriptor as NSFontDescriptor, size: size) ?? .systemFont(ofSize: size))
            }
        }
        if let installed = NSFont(name: family, size: size) { return Font(installed) }
        return .system(size: size, weight: .medium)
    }

    private static func descriptor(for url: URL) -> CTFontDescriptor? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = descriptors[url] { return cached }
        guard let list = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], let first = list.first else { return nil }
        descriptors[url] = first
        return first
    }
}

/// The first frame of a video, cached.
enum VideoPoster {
    nonisolated(unsafe) private static var cache: [URL: NSImage] = [:]
    private static let lock = NSLock()

    static func firstFrame(of url: URL) async -> NSImage? {
        if let cached = lock.withLock({ cache[url] }) { return cached }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        guard let frame = try? await generator.image(at: .zero).image else { return nil }
        let image = NSImage(cgImage: frame, size: NSSize(width: frame.width, height: frame.height))
        lock.withLock { cache[url] = image }
        return image
    }
}

/// A muted video that loops, for hover.
struct LoopingVideo: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.play(url)
        return view
    }

    func updateNSView(_ nsView: PlayerView, context: Context) {}

    static func dismantleNSView(_ nsView: PlayerView, coordinator: ()) {
        nsView.stop()
    }

    final class PlayerView: NSView {
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspect
            self.layer = layer
        }

        required init?(coder: NSCoder) { nil }

        func play(_ url: URL) {
            player.isMuted = true
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            player.play()
        }

        func stop() {
            player.pause()
            looper = nil
        }
    }
}

extension Color {
    /// `#RRGGBB`. Anything else is neutral grey.
    init(hex: String) {
        if let (r, g, b) = HexColour.components(hex) {
            self.init(red: r, green: g, blue: b)
        } else {
            self.init(white: 0.5)
        }
    }
}

// MARK: Card labels

/// The kind, bottom left inside a card: a small icon and an uppercase mono label.
struct KindChip: View {
    let kind: SaveKind

    var label: String {
        switch kind {
        case .section: "SECTION"
        case .motion: "ANIMATION"
        case .image: "IMAGE"
        case .icon: "ICON"
        case .font: "FONT"
        case .colours: "COLOURS"
        case .link: "LINK"
        case .page: "PAGE"
        case .post: "POST"
        case .video: "VIDEO"
        case .unknown: "SAVE"
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: kind.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(kind.tones.solid)
            Text(label)
                .font(CVFonts.mono(size: 12, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.surfacePage, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.lineHairline))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.displayName)
    }
}

/// Where a save came from, bottom right inside a card: favicon and domain.
struct SourceLabel: View {
    let item: SavedItem

    var body: some View {
        HStack(spacing: 8) {
            Favicon(url: item.faviconURL, domain: item.domain, size: 16)
            Text(item.domain)
                .textStyle(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("From \(item.domain)")
    }
}

/// The kind chip and the source, along the bottom inside a card.
struct CardBottomRow: View {
    let item: SavedItem
    /// Space the artboard keeps free above and below so the row never covers the preview.
    static let clearance: CGFloat = 44

    var body: some View {
        HStack(spacing: 8) {
            KindChip(kind: item.kind)
            Spacer(minLength: 8)
            SourceLabel(item: item)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }
}
