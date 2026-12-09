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

/// The picture area of a save's card. A save with a picture shows it sharp on a blurred copy
/// of itself (`CardPicture`); an animation does the same with its recording. A save with no
/// picture keeps a preview drawn from its own data (colours as swatches, a font as "Aa", a
/// prompt's or a code save's first lines, a site's favicon) on a quiet plain backdrop, with
/// no blur.
struct SaveArtboard: View {
    let item: SavedItem
    /// True while the card is hovered or focused: motion previews play.
    var playing = false
    /// A grid card's book: its cover takes the open and close flight (`BookCardPreview.hero`).
    var bookHero: Bool? = nil

    var body: some View {
        Group {
            switch drawnKind {
            case .colours?: SwatchesPreview(colours: item.save.colours ?? [])
            case .font?: FontSpecimenPreview(item: item).padding(12)
            case .motion?: MotionPreview(item: item, playing: playing)
            case .site?: SitePreview(item: item)
            case .promptSheet?: PromptSheetPreview(item: item)
            case .codeExcerpt?: CodeExcerptPreview(item: item)
            case .collage?: BoardCollagePreview(item: item)
            case .book?: BookCardPreview(item: item, hero: bookHero)
            case nil: CardPicture(url: item.previewURL, kind: item.kind, placeholder: item.savedColour)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The quiet plain backdrop of a drawn preview, one shade off the page so the tile reads
        // as a tile; a picture covers it with its own.
        .background(Theme.surfaceCard)
        .accessibilityHidden(true)
    }

    private enum Drawn { case colours, font, motion, site, promptSheet, codeExcerpt, collage, book }

    /// Saves drawn from their data rather than a picture.
    private var drawnKind: Drawn? {
        switch item.kind {
        case .colours where !(item.save.colours ?? []).isEmpty: .colours
        case .font: .font
        case .motion: .motion
        case .link, .post, .video, .page: item.previewURL == nil ? .site : nil
        // A prompt with a result shows that picture; without one, its first lines.
        case .prompt: item.previewURL == nil ? .promptSheet : nil
        case .code: .codeExcerpt
        case .board: .collage
        // A book's cover stands in the picture at 2 by 3, so the card keeps every card's size.
        case .book: .book
        default: nil
        }
    }
}

extension SavedItem {
    /// The save's own main colour, shown while its picture loads the first time.
    var savedColour: RGBColour? {
        guard let colours = save.colours, !colours.isEmpty else { return nil }
        let main = colours.max { ($0.coverage ?? 0) < ($1.coverage ?? 0) } ?? colours[0]
        return HexColour.components(main.hex).map { RGBColour(red: $0.0, green: $0.1, blue: $0.2) }
    }
}

/// The blurred backdrops of card pictures (`Backdrop`), one per file, kept in memory. Each is
/// made once, off the main thread, from the small copy the card already holds.
final class BackdropCache: @unchecked Sendable {
    static let shared = BackdropCache()
    private let cache = NSCache<NSString, NSImage>()

    init() { cache.countLimit = 600 }

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url.path as NSString) }

    func make(for url: URL, from image: NSImage) async -> NSImage? {
        if let hit = cached(url) { return hit }
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let tiny = await Task.detached(priority: .userInitiated) { Backdrop.make(from: source) }.value
        guard let tiny else { return nil }
        let made = NSImage(cgImage: tiny, size: NSSize(width: tiny.width, height: tiny.height))
        cache.setObject(made, forKey: url.path as NSString)
        return made
    }
}

/// A picture on the blurred copy of itself, the way a card shows it (`CardArt`): the copy
/// fills the area from its top, and the sharp picture sits on it with round corners and a
/// soft shadow, cut by the bottom edge when it is tall. `content` is given the picture's
/// frame and fills it.
struct ArtOnBackdrop<Content: View>: View {
    let backdrop: NSImage?
    /// Shown until the backdrop is made: the picture's own edge colour.
    let fallback: Color
    /// The picture's size, half its pixels.
    let natural: CGSize
    /// Whole in the middle, never cut by the bottom edge (`CardArt.wholePlacement`): an
    /// animation's recording.
    var whole = false
    @ViewBuilder var content: Content

    /// The sharp picture's corners.
    private static var radius: CGFloat { 8 }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let place = whole ? CardArt.wholePlacement(natural: natural, in: size) : CardArt.placement(natural: natural, in: size)
            let bottom = place.cutByBottom ? 0 : Self.radius
            ZStack(alignment: .topLeading) {
                fallback
                if let backdrop {
                    Image(nsImage: backdrop)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height, alignment: .top)
                        .clipped()
                }
                content
                    .frame(width: place.frame.width, height: place.frame.height)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: Self.radius, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: Self.radius, style: .continuous))
                    .shadow(color: Shadows.artColor, radius: 14, y: 10)
                    .offset(x: place.frame.minX, y: place.frame.minY)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        }
    }
}

/// A save's picture in its card: sharp on a blurred copy of itself (`ArtOnBackdrop`). A see
/// through cut out (a lone icon or logo) has nothing to blur, so it keeps its shape in the
/// middle of the plain backdrop. While the file loads, the area shows its edge colour (or the
/// save's main colour), then a downsampled copy, never a full size decode; the picture and
/// its backdrop arrive together.
struct CardPicture: View {
    let url: URL?
    let kind: SaveKind
    var placeholder: RGBColour? = nil
    @Environment(\.displayScale) private var displayScale
    @Environment(\.cvReduceMotion) private var reduceMotion
    @ViewState private var thumb: ThumbnailCache.Thumb?
    @ViewState private var backdrop: NSImage?
    @ViewState private var missing = false
    @ViewState private var downloading = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            // The sharp picture is `CardArt.widthShare` of the area. Decode width in steps of
            // 160 px, so resizing the window does not decode again for every point.
            let target = max(160, Int((size.width * CardArt.widthShare * displayScale / 160).rounded(.up)) * 160)
            ZStack {
                if let thumb {
                    if thumb.traits.isCutOut {
                        CenteredImage(image: thumb.image, readableShare: 0.45, naturalSize: thumb.natural)
                            .padding(max(size.width * 0.1, 16))
                            .transition(.opacity)
                    } else {
                        // An animation shown by its picture (no video yet) fits whole, as its recording does.
                        ArtOnBackdrop(backdrop: backdrop, fallback: thumb.traits.edge.map(Color.init) ?? Theme.surfacePage, natural: thumb.natural, whole: kind == .motion) {
                            Image(nsImage: thumb.image).resizable().interpolation(.high)
                        }
                        .transition(.opacity)
                    }
                } else if downloading {
                    PreviewDownloading(edge: url.flatMap(ThumbnailCache.shared.edge))
                } else if missing {
                    PreviewMissing(kind: kind)
                } else {
                    waiting
                }
            }
            .frame(width: size.width, height: size.height)
            // The card loads again when its file arrives from iCloud or Dropbox.
            .task(id: "\(url?.path ?? "")#\(target)#\(CloudDownloads.shared.token(for: url))") { await load(width: target) }
        }
    }

    /// While the picture loads: the colour it will sit on, as far as it is known.
    private var waiting: Color {
        if let url, let edge = ThumbnailCache.shared.edge(url) { return Color(edge) }
        return placeholder.map(Color.init) ?? .clear
    }

    private func load(width: Int) async {
        guard let url else { missing = true; return }
        let hit = ThumbnailCache.shared.cached(url, width: width)
        let loaded: ThumbnailCache.Thumb?
        var stillDownloading = false
        if let hit {
            loaded = hit
        } else {
            let result = await ThumbnailCache.shared.load(url, width: width)
            loaded = result.value
            stillDownloading = result.isDownloading
        }
        var soft: NSImage?
        if let loaded, !loaded.traits.isCutOut {
            soft = BackdropCache.shared.cached(url)
            if soft == nil { soft = await BackdropCache.shared.make(for: url, from: loaded.image) }
        }
        // A card that comes back while scrolling has both in memory: no fade then.
        if hit != nil || reduceMotion {
            thumb = loaded
            backdrop = soft
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                thumb = loaded
                backdrop = soft
            }
        }
        downloading = stillDownloading
        missing = !stillDownloading && loaded == nil
    }
}

/// A saved picture that fills its space. A big one runs edge to edge on its own background
/// colour: a wide one across the full width, a tall page from its top, fading into that
/// colour at the bottom. A small or see through one sits in the middle with even room, so a
/// button keeps its shape. While it loads, the card shows the file's edge colour (or the
/// save's main colour), then a downsampled copy, never a full size decode.
struct EdgeToEdgeImage: View {
    let url: URL?
    let kind: SaveKind
    var placeholder: RGBColour? = nil
    var minInset: CGFloat = 16
    var cornerRadius: CGFloat = 9
    /// A card's picture: any picture with a background fills the whole area (aspect fill,
    /// anchored to the top so a section shows its top), with no frame, shadow or padding. Only
    /// a see through cut out (a lone icon or logo) keeps its shape in the middle, since filling
    /// would blow it up and crop it.
    var fills = false
    @Environment(\.displayScale) private var displayScale
    @Environment(\.cvReduceMotion) private var reduceMotion
    @ViewState private var thumb: ThumbnailCache.Thumb?
    @ViewState private var missing = false
    @ViewState private var downloading = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            // Decode width in steps of 160 px, so resizing the window does not decode again
            // for every point.
            let target = max(160, Int((size.width * displayScale / 160).rounded(.up)) * 160)
            ZStack {
                canvas(size)
                if let thumb {
                    placed(thumb, in: size)
                        .transition(.opacity)
                } else if downloading {
                    PreviewDownloading(edge: url.flatMap(ThumbnailCache.shared.edge))
                } else if missing {
                    PreviewMissing(kind: kind)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            // The card loads again when its file arrives from iCloud or Dropbox.
            .task(id: "\(url?.path ?? "")#\(target)#\(CloudDownloads.shared.token(for: url))") { await load(width: target) }
        }
    }

    private func isLarge(_ thumb: ThumbnailCache.Thumb, in size: CGSize) -> Bool {
        !thumb.traits.isCutOut && thumb.natural.width >= size.width * 0.75
    }

    private func fillsArea(_ thumb: ThumbnailCache.Thumb) -> Bool { fills && !thumb.traits.isCutOut }

    private func canvas(_ size: CGSize) -> Color {
        if let thumb {
            return isLarge(thumb, in: size) || fillsArea(thumb) ? thumb.traits.edge.map(Color.init) ?? Theme.surfacePage : Theme.surfaceCard
        }
        if let url, let edge = ThumbnailCache.shared.edge(url) { return Color(edge) }
        return placeholder.map(Color.init) ?? Theme.surfaceCard
    }

    @ViewBuilder
    private func placed(_ thumb: ThumbnailCache.Thumb, in size: CGSize) -> some View {
        if fillsArea(thumb) {
            Image(nsImage: thumb.image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipped()
        } else if isLarge(thumb, in: size) {
            let height = size.width * thumb.natural.height / max(thumb.natural.width, 1)
            let picture = Image(nsImage: thumb.image).resizable().interpolation(.high).frame(width: size.width, height: height)
            if height > size.height, height <= size.height * 1.4 {
                // A little taller than the card (a square image): whole, by its height.
                let width = size.height * thumb.natural.width / max(thumb.natural.height, 1)
                Image(nsImage: thumb.image).resizable().interpolation(.high).frame(width: width, height: size.height)
            } else if height > size.height {
                // A tall page: its top, fading into its own background.
                picture
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .clipped()
                    .overlay(alignment: .bottom) {
                        let fade = thumb.traits.edge.map(Color.init) ?? Theme.surfacePage
                        LinearGradient(colors: [fade.opacity(0), fade], startPoint: .top, endPoint: .bottom)
                            .frame(height: size.height * 0.3)
                    }
            } else {
                picture
            }
        } else {
            CenteredImage(image: thumb.image, cornerRadius: cornerRadius, readableShare: 0.45, naturalSize: thumb.natural)
                .padding(max(size.width * 0.1, minInset))
        }
    }

    private func load(width: Int) async {
        guard let url else { missing = true; return }
        if let hit = ThumbnailCache.shared.cached(url, width: width) { thumb = hit; downloading = false; return }
        let loaded = await ThumbnailCache.shared.load(url, width: width)
        if reduceMotion { thumb = loaded.value } else { withAnimation(.easeOut(duration: 0.2)) { thumb = loaded.value } }
        downloading = loaded.isDownloading
        missing = !downloading && loaded.value == nil
    }
}

// MARK: Downloading and missing

/// A preview still on its way from iCloud or Dropbox: the card's own canvas, in the file's
/// remembered edge colour when there is one, and one quiet icon. No spinner, no shimmer.
struct PreviewDownloading: View {
    var edge: RGBColour? = nil
    var size: CGFloat = 20

    var body: some View {
        let cloud = CloudDownloads.shared
        ZStack {
            edge.map(Color.init) ?? Theme.surfaceCard
            AppIconImage(cloud.icon, size: size)
                .foregroundStyle(Theme.textTertiary)
        }
        .accessibilityElement()
        .accessibilityLabel("Preview downloading from \(cloud.provider)")
    }
}

/// Only for an unknown kind or a missing file.
struct PreviewMissing: View {
    let kind: SaveKind

    var body: some View {
        VStack(spacing: 8) {
            KindPlaceholder(kind: kind, colourful: false, iconSize: 24)
                .frame(width: 44, height: 44)
            Text("No preview")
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
                // Redrawn in the saved font once its file is on this Mac.
                Text("Aa")
                    .font(SavedFonts.font(files: item.fontURLs, family: family, size: size, isLocal: CloudDownloads.shared.isLocalOrRequest))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .id(CloudDownloads.shared.token(for: item.fontURLs.first))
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

/// The animation's video: a frame of the recording itself as the poster (`MotionPosters`:
/// early, never a blank one), looping muted while `playing`. A video not on this Mac yet is
/// asked for and never opened: the preview picture stands in for the poster while it is
/// here, else the downloading placeholder, and hovering plays nothing until it arrives.
struct MotionPreview: View {
    let item: SavedItem
    let playing: Bool
    @ViewState private var poster: NSImage?
    @ViewState private var backdrop: NSImage?
    @ViewState private var downloading = false

    var body: some View {
        if let video = item.videoURL {
            let cloud = CloudDownloads.shared
            // Like a picture: the poster sits sharp on its blurred copy, and the video plays in
            // the poster's own frame, once it is on this Mac. The recording always shows whole:
            // a tall or square one shrinks to the card instead of running past its bottom edge.
            ZStack {
                if let poster {
                    ArtOnBackdrop(backdrop: backdrop, fallback: Theme.surfacePage, natural: poster.naturalPointSize, whole: true) {
                        ZStack {
                            Image(nsImage: poster).resizable().aspectRatio(contentMode: .fill)
                            if playing, cloud.isLocal(video) {
                                LoopingVideo(url: video)
                            }
                        }
                    }
                } else if downloading {
                    PreviewDownloading(edge: item.previewURL.flatMap(ThumbnailCache.shared.edge))
                }
            }
            .task(id: "\(video.path)#\(cloud.token(for: video))#\(cloud.token(for: item.previewURL))") {
                let videoHere = cloud.isLocalOrRequest(video)
                var first: NSImage?
                var source: URL?
                // The recording's own frame; the preview only stands in while the video is away.
                if videoHere, let url = await MotionPosters.shared.make(for: item), let image = await ImageCache.shared.load(url).value {
                    first = image
                    source = url
                }
                var preview: PreviewLoad<NSImage>?
                if first == nil, let url = item.previewURL {
                    preview = await ImageCache.shared.load(url)
                    first = preview?.value
                    source = url
                }
                var soft: NSImage?
                if let first, let source {
                    soft = BackdropCache.shared.cached(source)
                    if soft == nil { soft = await BackdropCache.shared.make(for: source, from: first) }
                }
                poster = first
                backdrop = soft
                downloading = first == nil && (!videoHere || preview?.isDownloading == true)
            }
        } else {
            CardPicture(url: item.previewURL, kind: item.kind, placeholder: item.savedColour)
        }
    }
}

// MARK: Helpers

/// Fonts made straight from saved files, cached, never registered with the system.
enum SavedFonts {
    nonisolated(unsafe) private static var descriptors: [URL: CTFontDescriptor] = [:]
    private static let lock = NSLock()

    /// Files `isLocal` says are not on this Mac yet are skipped, never handed to Core Text (it
    /// would wait for the download); the installed family, then the system font, stand in.
    static func font(files: [URL], family: String, size: CGFloat, isLocal: (URL) -> Bool = { _ in true }) -> Font {
        for url in files where isLocal(url) {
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
            layer.videoGravity = .resizeAspectFill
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

/// Under a card's picture: the name (with a small star when starred), then one quiet line with
/// where the save came from and its kind, "linear.app · Section". On a results page the reason
/// it matched follows.
struct SaveCardMeta: View {
    let item: SavedItem
    var reason: SearchReason? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if item.save.starred {
                    AppIconImage(.starFill, size: 13)
                        .foregroundStyle(Theme.accentYellowText)
                        .transition(.opacity)
                }
            }
            HStack(spacing: 6) {
                if item.kind == .book {
                    // A book: the first author, then the status. "James Clear · Reading 27%".
                    // A long name gives way before the status does.
                    let info = item.save.book ?? Save.BookInfo()
                    AppIconImage(.bookOpen, size: 14)
                        .foregroundStyle(Theme.textTertiary)
                    HStack(spacing: 0) {
                        Text(info.firstAuthorText).lineLimit(1)
                        Text(verbatim: " \u{00B7} \(info.statusText)").lineLimit(1).fixedSize().layoutPriority(1)
                    }
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityElement(children: .combine)
                } else {
                    Favicon(url: item.faviconURL, domain: item.domain, size: 14)
                    Text("\(item.domain) \u{00B7} \(item.kindName)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let reason {
                    Spacer(minLength: 6)
                    ReasonChip(reason: reason)
                }
            }
        }
        // On the page under the tile, its left edge just inside the tile's curve.
        .padding(.top, 10)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

