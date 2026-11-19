import CreativeVaultCore
import SwiftUI

// Where a save came from: the page, its site and when it was saved, one click from the page
// itself. Every save carries a strip under its preview (`SourceStrip`); links, posts, videos
// and pages show the page itself as the main preview (`WebsitePanel`).

extension SavedItem {
    /// The page this came from, for `http` and `https` only.
    var webURL: URL? { SourceLink.webURL(save) }
    /// A file imported from this Mac, not a web page.
    var isLocal: Bool { SourceLink.isLocal(save) }
    /// The page's title, or the site when the page had none.
    var pageTitle: String {
        let title = save.source.pageTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? domain : title
    }
    /// "linear.app · 14 Nov 2026 at 08:00", the site and when it was saved.
    var sourceLine: String {
        "\(domain) · \(createdAt.formatted(date: .abbreviated, time: .shortened))"
    }
}

/// Where it came from, under every preview: one quiet line with the site and the page title
/// (Open website is the toolbar's ↗, ⇧⌘O, and the date is in the inspector). A section,
/// image or icon also shows the page as it looked when it was saved, with the part outlined;
/// a click shows it larger.
struct SourceStrip: View {
    let item: SavedItem
    @ViewState private var page: NSImage?
    @ViewState private var showingPage = false

    /// Pages, links, posts and videos already show the page as their main preview.
    private var showsPage: Bool {
        switch item.kind {
        case .link, .post, .video, .page: false
        default: item.pageScreenshotURL != nil
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            if showsPage, let page {
                Button { showingPage = true } label: {
                    PlacedScreenshot(image: page, placement: item.placement, lineWidth: 1.5)
                        .frame(maxWidth: 96, maxHeight: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.lineHairline))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show where it was on the page")
                .accessibilityLabel("Show where it was on the page")
                .popover(isPresented: $showingPage, arrowEdge: .top) {
                    PagePopover(item: item, image: page)
                }
            } else {
                Favicon(url: item.faviconURL, domain: item.domain, size: 20)
            }
            HStack(spacing: 8) {
                if showsPage, page != nil {
                    Favicon(url: item.faviconURL, domain: item.domain, size: 16)
                }
                Text(item.pageTitle)
                    .textStyle(.label)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                if item.pageTitle != item.domain {
                    Text(item.domain)
                        .textStyle(.caption).fontWeight(.regular)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Where it came from: \(item.pageTitle), \(item.domain)")
        .task(id: "\(item.pageScreenshotURL?.path ?? "")#\(CloudDownloads.shared.token(for: item.pageScreenshotURL))") {
            page = nil
            guard showsPage, let url = item.pageScreenshotURL else { return }
            page = ImageCache.shared.cached(url)
            if page == nil { page = await ImageCache.shared.load(url).value }
        }
    }
}

/// The page as it looked when the part was saved, larger, with the part outlined.
private struct PagePopover: View {
    let item: SavedItem
    let image: NSImage

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PlacedScreenshot(image: image, placement: item.placement)
                .frame(maxWidth: 720, maxHeight: 520)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.lineHairline))
            HStack(spacing: 8) {
                Favicon(url: item.faviconURL, domain: item.domain, size: 16)
                Text(item.domain).textStyle(.caption).foregroundStyle(Theme.textSecondary)
                Text(verbatim: "·").textStyle(.caption).foregroundStyle(Theme.textTertiary)
                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .textStyle(.caption).foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("The page on \(item.domain) as it was when saved, with the part outlined")
    }
}

/// `screenshot.png` with the saved part outlined: a 2 pt rounded outline in the focus colour
/// at the part's box times the screenshot's scale, the page around it softly dimmed, both
/// clipped to the image when the part reached past its edges. Without placing fields (an
/// older save) it is the screenshot alone.
struct PlacedScreenshot: View {
    let image: NSImage
    let placement: Save.Box.Placement?
    var lineWidth: CGFloat = 2

    private var pixelSize: CGSize {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return CGSize(width: cg.width, height: cg.height)
        }
        return image.size
    }

    var body: some View {
        let pixels = pixelSize
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(pixels, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    if let placement, pixels.width > 0, let outline = placement.visibleOutline(imageSize: pixels) {
                        let scale = proxy.size.width / pixels.width
                        let rect = CGRect(x: outline.minX * scale, y: outline.minY * scale, width: outline.width * scale, height: outline.height * scale)
                        ZStack(alignment: .topLeading) {
                            OutsideOf(hole: rect, radius: 4)
                                .fill(Shadows.dim, style: FillStyle(eoFill: true))
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Theme.lineFocus, lineWidth: lineWidth)
                                .frame(width: rect.width, height: rect.height)
                                .offset(x: rect.minX, y: rect.minY)
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

/// The whole area with a rounded hole, for dimming everything but the part.
private struct OutsideOf: Shape {
    let hole: CGRect
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRoundedRect(in: hole, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        return path
    }
}

/// The page a link, post, video or page save came from, as the main preview: a plain browser
/// window with the page as it was captured, in the middle of the stage with the same room on
/// every side. The window hugs the page; a page taller than the stage scrolls inside it. A
/// save without a picture of the page shows its site instead. The site, title and Open
/// website sit in the `SourceStrip` under it, like every other save.
struct WebsitePanel: View {
    let item: SavedItem
    @ViewState private var image: NSImage?
    @ViewState private var loaded = false
    @ViewState private var downloading = false

    var body: some View {
        GeometryReader { proxy in
            let padding: CGFloat = 40
            let room = CGSize(width: max(0, proxy.size.width - padding * 2), height: max(0, proxy.size.height - padding * 2))
            Group {
                if let image {
                    BrowserWindow(item: item, image: image, room: room)
                } else if downloading {
                    PreviewDownloading(size: 28)
                } else if loaded {
                    SiteCard(item: item)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Theme.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .task(id: "\(item.screenshotURL?.path ?? "")#\(CloudDownloads.shared.token(for: item.screenshotURL))") {
            if let url = item.screenshotURL {
                image = ImageCache.shared.cached(url)
                if image == nil {
                    let result = await ImageCache.shared.load(url)
                    image = result.value
                    downloading = result.isDownloading
                }
            }
            loaded = true
        }
    }
}

/// The address on top, the captured page below, as big as the stage allows.
private struct BrowserWindow: View {
    let item: SavedItem
    let image: NSImage
    let room: CGSize
    private let bar: CGFloat = 48

    private var address: String {
        guard let url = item.webURL else { return item.domain }
        let path = url.path == "/" ? "" : url.path
        return (url.host ?? item.domain) + path
    }

    var body: some View {
        let natural = image.naturalPointSize
        let width = min(room.width, natural.width)
        let pageHeight = natural.width > 0 ? (width * natural.height / natural.width).rounded() : 0
        let shown = max(0, min(pageHeight, room.height - bar - 1))
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                AppIconImage(item.webURL?.scheme == "https" ? .lockFill : .globeSimple, size: 12)
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityHidden(true)
                Text(address)
                    .font(CVFonts.mono(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: min(420, width - 24), minHeight: 28, maxHeight: 28)
            .background(Theme.surfaceCard, in: Capsule())
            .frame(height: bar)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Address \(address)")
            Rectangle().fill(Theme.lineHairline).frame(height: 1)
            ScrollView(.vertical) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: width, height: pageHeight)
            }
            .scrollIndicators(pageHeight > shown ? .visible : .never)
            .frame(width: width, height: shown)
            .accessibilityLabel("The page on \(item.domain) as it was saved")
        }
        .frame(width: width)
        .background(Theme.surfacePage)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.lineHairline))
        .shadow(color: Shadows.floatColor, radius: 10, y: 5)
    }
}

/// A save with no picture of its page: the site's icon, the page title and the site.
private struct SiteCard: View {
    let item: SavedItem

    var body: some View {
        VStack(spacing: 16) {
            Favicon(url: item.faviconURL, domain: item.domain, size: 64)
            VStack(spacing: 4) {
                Text(item.pageTitle)
                    .textStyle(.callout)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Text(item.domain)
                    .textStyle(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(32)
        .frame(maxWidth: 360)
        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.lineHairline))
        .shadow(color: Shadows.floatColor, radius: 10, y: 5)
        .accessibilityElement(children: .combine)
    }
}
