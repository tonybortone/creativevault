import CreativeVaultCore
import Foundation
import Testing
import WebKit

/// A cleaned SVG opened the way Safari opens a dragged `.svg` file: a plain web view, with
/// nothing of the Live tab's lock. Whatever the website wrote into it, no request may reach a
/// server. The raw markup goes first, to show that it does reach one.
@Suite("Cleaned SVG files in a plain web view", .serialized, .enabled(if: ProcessInfo.processInfo.environment["CV_SKIP_WEBKIT_TESTS"] == nil))
@MainActor
struct SanitizedSVGLoadTests {
    /// Ways past a word list, each with an address on the test server.
    static func hostile(_ origin: String) -> [String] {
        [
            "<style>@imp<!-- x -->ort \"\(origin)/a.css\";</style>",
            "<style>@\\69mport \"\(origin)/b.css\";</style>",
            "<style>svg { background-image: \\75rl(\(origin)/c.png) }</style>",
            "<style>svg { background-image: image-set(\"\(origin)/d.png\" 1x) }</style>",
            "<style>svg { background-image: -webkit-image-set(\"\(origin)/e.png\" 1x) }</style>",
            "<style>svg { cursor: \\75rl(\(origin)/f.png), auto }</style>",
            "<rect width=\"100\" height=\"100\" mask=\"image-set('\(origin)/g.png' 1x)\"/>",
            "<rect width=\"10\" height=\"10\" filter=\"\\75rl(\(origin)/h.svg#f)\"/>",
            "<rect width=\"10\" height=\"10\" cursor=\"\\75rl(\(origin)/i.png), auto\"/>",
            "<image href=\"\(origin)/j.png\" width=\"10\" height=\"10\"/>",
        ]
    }

    @Test("a cleaned icon, image or nested SVG asks nothing of a server", .timeLimit(.minutes(1)))
    func cleanedSVGLoadsNothing() async throws {
        let server = try await LoopbackServer()
        defer { server.stop() }
        #expect(try await server.checkCounts())
        let origin = "http://127.0.0.1:\(server.port)"
        let folder = try RenderSupport.tempFolder("cv-svg-load")
        let opener = PlainOpener()

        // The raw markup reaches the server, so a count that stays put later means something.
        let raw = "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" viewBox=\"0 0 100 100\" width=\"100\" height=\"100\">"
            + Self.hostile(origin).joined() + "<rect width=\"50\" height=\"50\"/></svg>"
        let before = server.connections
        try await opener.open(raw, in: folder, name: "raw.svg")
        #expect(server.connections > before, "the plain view must load the raw markup's addresses")

        for (index, piece) in Self.hostile(origin).enumerated() {
            let markup = "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" viewBox=\"0 0 100 100\" width=\"100\" height=\"100\">"
                + piece + "<rect width=\"50\" height=\"50\"/></svg>"
            let outputs = [
                IconSVG.standalone(html: markup, title: "Icon"),
                SVGSanitizer.clean(markup, mode: .nested),
                try LayeredSVG.make(Self.layout(markup), title: "Layers", crops: nil, background: nil).svg,
            ]
            for (kind, output) in outputs.enumerated() {
                let svg = try #require(output, "piece \(index), output \(kind)")
                let start = server.connections
                try await opener.open(svg, in: folder, name: "clean-\(index)-\(kind).svg")
                #expect(server.connections == start, "piece \(index), output \(kind) reached the server: \(svg)")
            }
        }
    }

    /// A section holding one inline SVG.
    static func layout(_ markup: String) -> DesignLayout {
        DesignLayout(size: [200, 100], viewport: [1280, 900], backdrop: "rgb(255, 255, 255)",
                     root: .init(tag: "section", r: [0, 0, 200, 100], s: ["display": "block"],
                                 k: [.element(.init(tag: "svg", r: [10, 10, 100, 100], s: ["display": "inline"], svg: markup))]))
    }
}

/// Opens SVG files in a plain web view and waits until they and their loads are done.
@MainActor
final class PlainOpener: NSObject, WKNavigationDelegate {
    private let view: WKWebView
    private var finished: CheckedContinuation<Void, Never>?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: configuration)
        super.init()
        view.navigationDelegate = self
    }

    func open(_ svg: String, in folder: URL, name: String) async throws {
        let url = folder.appendingPathComponent(name)
        try svg.write(to: url, atomically: true, encoding: .utf8)
        await withCheckedContinuation { continuation in
            finished = continuation
            view.loadFileURL(url, allowingReadAccessTo: folder)
        }
        // Subresources such as an imported sheet or a cursor load after the document.
        try await Task.sleep(for: .milliseconds(400))
    }

    private func done() {
        finished?.resume()
        finished = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { done() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { done() }
}
