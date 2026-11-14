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

/// "Open website" for a save from the web, "Reveal in Finder" for a file from this Mac.
/// Nothing for a save with neither.
struct OpenWebsiteButton: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    var kind: PillButtonStyle.Kind = .primary
    var size: PillButtonStyle.Size = .regular

    var body: some View {
        if item.isLocal {
            Button { model.showInFinder(item) } label: { Label("Reveal in Finder", systemImage: "folder") }
                .buttonStyle(PillButtonStyle(kind: kind, size: size))
                .help("Show the file in the Finder (⇧⌘O)")
                .accessibilityLabel("Reveal \(item.title) in Finder")
        } else if item.webURL != nil {
            Button { model.openSource(item) } label: { Label("Open website", systemImage: "arrow.up.right") }
                .buttonStyle(PillButtonStyle(kind: kind, size: size))
                .help("Open \(item.domain) in your browser, at the saved part when it can be found (⇧⌘O)")
                .accessibilityLabel("Open \(item.domain) in your browser")
        }
    }
}

/// The site, page title and save date with Open website, under every preview.
struct SourceStrip: View {
    let item: SavedItem

    var body: some View {
        HStack(spacing: 12) {
            Favicon(url: item.faviconURL, domain: item.domain, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.pageTitle)
                    .textStyle(.label)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(item.sourceLine)
                    .textStyle(.caption).fontWeight(.regular)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 12)
            OpenWebsiteButton(item: item)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Where it came from: \(item.pageTitle), \(item.domain)")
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

    var body: some View {
        GeometryReader { proxy in
            let padding: CGFloat = 40
            let room = CGSize(width: max(0, proxy.size.width - padding * 2), height: max(0, proxy.size.height - padding * 2))
            Group {
                if let image {
                    BrowserWindow(item: item, image: image, room: room)
                } else if loaded {
                    SiteCard(item: item)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Theme.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .task(id: item.screenshotURL) {
            if let url = item.screenshotURL {
                image = ImageCache.shared.cached(url)
                if image == nil { image = await ImageCache.shared.load(url) }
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
                Image(systemName: item.webURL?.scheme == "https" ? "lock.fill" : "globe")
                    .font(.system(size: 10, weight: .semibold))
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
