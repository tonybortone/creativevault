import CreativeVaultCore
import SwiftUI
import WebKit

/// The Live tab of a section or page: its saved HTML and CSS rendered for real, at a width
/// the person picks (375, 768, 1280, 1440 or as captured) or drags, with Compare to slide
/// between the screenshot and the render. The render runs no JavaScript, keeps nothing and
/// loads nothing from the network (`LiveDocument`).
struct LiveView: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var width = 1280
    @ViewState private var dragStart: Int?
    @ViewState private var contentHeight: Double = 0
    @ViewState private var compare = false
    @ViewState private var split = 0.5
    @ViewState private var screenshot: NSImage?
    @ViewState private var document: String?
    /// Images or fonts the code points to on the website, which the render cannot show.
    @ViewState private var missingNote: String?
    /// The HTML or CSS is still downloading from iCloud or Dropbox.
    @ViewState private var downloading = false

    private var captured: Int { LiveDocument.capturedWidth(item.save) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            widthBar
            GeometryReader { proxy in
                let padding: CGFloat = 24
                let zoom = LiveDocument.zoom(cssWidth: width, available: Double(proxy.size.width - padding * 2))
                let frameWidth = CGFloat(Double(width) * zoom)
                // Tall enough for the render, and for the screenshot while comparing.
                let shotHeight = compare ? shotSize(zoom: zoom).height : 0
                let frameHeight = max(CGFloat((contentHeight * zoom).rounded(.up)), shotHeight, 120)
                if downloading {
                    PreviewDownloading(size: 28)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                ScrollView(.vertical) {
                    ZStack(alignment: .topLeading) {
                        if let document {
                            LockedWebView(document: document, zoom: zoom) { contentHeight = min($0, 20_000) }
                                .frame(width: frameWidth, height: frameHeight)
                        }
                        if compare, let screenshot {
                            comparison(screenshot, zoom: zoom, frameWidth: frameWidth, frameHeight: frameHeight)
                        }
                    }
                    .frame(width: frameWidth, height: frameHeight, alignment: .topLeading)
                    // Rounded by the web view's own layer: a SwiftUI clip or mask over it would
                    // blank WebKit's out of process drawing.
                    .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.lineHairline))
                    .overlay(alignment: .trailing) { handle(zoom: zoom).offset(x: 14) }
                    .padding(padding)
                    // In the middle of the stage both ways, like previews; a taller render
                    // scrolls with the stage, never inside itself.
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollIndicators(frameHeight + padding * 2 > proxy.size.height ? .automatic : .hidden)
                .scrollBounceBehavior(.basedOnSize)
                }
            }
            .background(Theme.surfaceCard)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            if let missingNote {
                AppLabel(missingNote, icon: .info)
                    .textStyle(.caption).fontWeight(.regular)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 4)
            }
            compareBar
        }
        .task(id: "\(item.id)#\(CloudDownloads.shared.token(for: item.htmlURL))#\(CloudDownloads.shared.token(for: item.cssURL))") {
            width = captured
            if let asked = model.launchLiveWidth, asked > 0 { width = LiveDocument.clamp(asked) }
            compare = model.launchCompare
            contentHeight = 0
            // Code not on this Mac yet is asked for; the render waits for it.
            downloading = !CloudDownloads.shared.notLocal([item.htmlURL, item.cssURL].compactMap { $0 }).isEmpty
            if downloading { document = nil; missingNote = nil; return }
            let html = model.store?.readText(item.htmlURL, limit: 4 * 1024 * 1024) ?? ""
            let css = model.store?.readText(item.cssURL, limit: 4 * 1024 * 1024)
            document = LiveDocument.build(html: html, css: css)
            missingNote = LiveDocument.missingNote(LiveDocument.missing(html: html, css: css))
            screenshot = await Self.partPicture(item)
        }
    }

    /// The part as it looked, to compare with the render: cut from the page screenshot at
    /// its box when the save is placed (that screenshot is the whole visible page), else the
    /// older save's screenshot, which was the part itself.
    private static func partPicture(_ item: SavedItem) async -> NSImage? {
        if let placement = item.placement, let url = item.pageScreenshotURL,
           let page = await ImageCache.shared.load(url).value,
           let cg = page.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let rect = placement.visibleOutline(imageSize: CGSize(width: cg.width, height: cg.height)),
           let part = cg.cropping(to: rect.integral) {
            return NSImage(cgImage: part, size: NSSize(width: part.width, height: part.height))
        }
        guard let url = item.screenshotURL else { return nil }
        return await ImageCache.shared.load(url).value
    }

    // MARK: Width

    private var widthBar: some View {
        HStack(spacing: 8) {
            ForEach(LiveDocument.presetWidths, id: \.self) { preset in
                Pill(title: "\(preset)", isSelected: width == preset && !compare, size: .small) { setWidth(preset) }
                    .fixedSize()
                    .accessibilityLabel("\(preset) pixels wide")
            }
            Pill(title: "As captured", isSelected: width == captured, size: .small) { setWidth(captured) }
                .fixedSize()
                .accessibilityLabel("As captured, \(captured) pixels wide")
            Spacer(minLength: 8)
            Text(verbatim: "\(width) px")
                .font(CVFonts.mono(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize()
                .accessibilityHidden(true)
        }
    }

    /// Compare with the screenshot, and the slider between the two while it is on.
    private var compareBar: some View {
        HStack(spacing: 12) {
            CVToggle(label: "Compare with the screenshot", isOn: Binding(
                get: { compare },
                set: { on in
                    withCVAnimation {
                        compare = on
                        // The screenshot was taken at the captured width, so compare there.
                        if on { width = captured }
                    }
                }
            ))
            .disabled(item.screenshotURL == nil)
            .help(item.screenshotURL == nil ? "This save has no screenshot to compare with" : "Slide between the screenshot and the live render")
            Text("Compare").textStyle(.caption).foregroundStyle(Theme.textSecondary).fixedSize().accessibilityHidden(true)
            if compare {
                Text("Screenshot").textStyle(.caption).foregroundStyle(Theme.textTertiary).fixedSize()
                Slider(value: $split, in: 0...1)
                    .accessibilityLabel("Compare the screenshot with the live render")
                    .accessibilityValue("\(Int((split * 100).rounded())) percent screenshot")
                Text("Live").textStyle(.caption).foregroundStyle(Theme.textTertiary).fixedSize()
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 4)
    }

    private func setWidth(_ value: Int) {
        withCVAnimation { width = LiveDocument.clamp(value) }
    }

    /// Drag the right edge to any width; arrow keys step it by 40 px.
    private func handle(zoom: Double) -> some View {
        Capsule()
            .fill(Theme.lineStrong)
            .frame(width: 6, height: 44)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let start = dragStart ?? width
                        if dragStart == nil { dragStart = width }
                        // Both edges move as the frame stays centred, so the edge moves half.
                        width = LiveDocument.clamp(start + Int((value.translation.width * 2 / zoom).rounded()))
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .accessibilityElement()
            .accessibilityLabel("Width")
            .accessibilityValue("\(width) pixels")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: setWidth(width + 40)
                case .decrement: setWidth(width - 40)
                @unknown default: break
                }
            }
            .help("Drag to change the width")
    }

    // MARK: Compare

    /// The screenshot drawn at the render's scale: exactly as wide as the part was on the page
    /// (the captured width) times the zoom, whatever the capture's pixel ratio, so the two
    /// line up and the slider swaps like for like.
    private func shotSize(zoom: Double) -> CGSize {
        guard let screenshot else { return .zero }
        let natural = screenshot.naturalPointSize
        guard natural.width > 0 else { return .zero }
        let width = Double(captured) * zoom
        return CGSize(width: width, height: (width * natural.height / natural.width).rounded())
    }

    /// The screenshot over the render, shown up to the split, with a line where they meet.
    private func comparison(_ image: NSImage, zoom: Double, frameWidth: CGFloat, frameHeight: CGFloat) -> some View {
        let shown = shotSize(zoom: zoom)
        let line = frameWidth * split
        return ZStack(alignment: .topLeading) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: shown.width, height: shown.height)
                .frame(width: frameWidth, height: frameHeight, alignment: .topLeading)
                .background(Theme.surfacePage)
                .mask(alignment: .leading) { Rectangle().frame(width: line) }
            Rectangle()
                .fill(Theme.accentBlueSolid)
                .frame(width: 2, height: frameHeight)
                .offset(x: line - 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A WKWebView that renders one document with no JavaScript, no stored data and no network:
/// every load but `about:` and `data:` is blocked by a content rule list before the document
/// loads, and every navigation away is cancelled. It reports the document's height.
struct LockedWebView: NSViewRepresentable {
    let document: String
    let zoom: Double
    var onHeight: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onHeight: onHeight) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.suppressesIncrementalRendering = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        webView.wantsLayer = true
        webView.layer?.cornerRadius = 9
        webView.layer?.cornerCurve = .continuous
        webView.layer?.masksToBounds = true
        webView.pageZoom = zoom
        context.coordinator.load(document, in: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onHeight = onHeight
        if webView.pageZoom != zoom { webView.pageZoom = zoom }
        if context.coordinator.loaded != document { context.coordinator.load(document, in: webView) }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var onHeight: (Double) -> Void
        var loaded: String?

        init(onHeight: @escaping (Double) -> Void) { self.onHeight = onHeight }

        /// The rule list is compiled once per run and added before anything loads.
        func load(_ document: String, in webView: WKWebView) {
            loaded = document
            Task { @MainActor in
                guard let rules = await LiveRules.shared.list() else { return } // never load unguarded
                let controller = webView.configuration.userContentController
                controller.removeAllContentRuleLists()
                controller.add(rules)
                webView.loadHTMLString(document, baseURL: nil)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            let scheme = action.request.url?.scheme?.lowercased()
            decisionHandler(scheme == nil || scheme == "about" || scheme == "data" ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // The app may measure the page even with the page's own JavaScript off.
            webView.evaluateJavaScript("Math.ceil(Math.max(document.documentElement.scrollHeight, document.body ? document.body.scrollHeight : 0, document.documentElement.getBoundingClientRect().height))") { [weak self] value, _ in
                if let height = value as? Double { self?.onHeight(height) }
                else if let height = value as? Int { self?.onHeight(Double(height)) }
            }
        }
    }
}

/// The compiled `LiveDocument.contentRules`, shared by every Live tab.
@MainActor
final class LiveRules {
    static let shared = LiveRules()
    private var compiled: WKContentRuleList?

    func list() async -> WKContentRuleList? {
        if let compiled { return compiled }
        let list = try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "creativevault-live-offline",
            encodedContentRuleList: LiveDocument.contentRules
        )
        compiled = list
        return list
    }
}
