import AppKit
import CreativeVaultCore
import Foundation
import WebKit

/// Renders a save's code offscreen, in a web view that is never put in a window, and walks it
/// for editable layers (`DesignWalker`). The render has the Live tab's lock: no page
/// JavaScript, nothing stored, nothing from the network, and the content rules in place before
/// anything loads. The walker runs in the app's own content world.
///
/// One render runs at a time. The web view is kept between jobs and dropped after 30 seconds
/// without one, after any failed or cancelled job, or when its web content process ends. Each
/// web view has its own navigation delegate, so a job that was cancelled can never resume, or
/// walk, the document of the job after it.
@MainActor
public final class DesignRenderer {
    public static let shared = DesignRenderer(rules: .shared)

    private let rules: LiveRules
    private let idleTimeout: Duration
    private let loadTimeout: Duration
    private let walkTimeout: Duration
    private let jobTimeout: Duration
    private(set) var webView: WKWebView?
    private var navigation: NavigationHandler?
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var generation = 0

    public init(rules: LiveRules, idleTimeout: Duration = .seconds(30), loadTimeout: Duration = .seconds(10),
                walkTimeout: Duration = .seconds(10), jobTimeout: Duration = .seconds(20)) {
        self.rules = rules
        self.idleTimeout = idleTimeout
        self.loadTimeout = loadTimeout
        self.walkTimeout = walkTimeout
        self.jobTimeout = jobTimeout
    }

    /// The layout of a save's code. Throws `DesignExportError` on a timeout or a failed load.
    public func layout(_ input: DesignRenderInput) async throws -> DesignLayout {
        let arguments = DesignWalker.arguments(forceWidth: input.forceWidth, page: input.page, cutHeight: input.cutHeight)
        let value = try await run(input, script: DesignWalker.source, arguments: arguments)
        guard let json = value as? String else { throw DesignExportError.walkFailed }
        return try await Task.detached(priority: .userInitiated) {
            do { return try DesignLayout.decode(Data(json.utf8)) } catch { throw DesignExportError.walkFailed }
        }.value
    }

    /// Renders a section, page or Motion save from its code and makes its layered SVG. Only the
    /// render runs on the main actor: cropping, encoding and the XML check run detached.
    public func layeredSVG(for item: SavedItem, html: String, css: String?, options: LayeredSVG.Options = .init()) async throws -> LayeredSVG.Result {
        let shot = item.pageScreenshotURL.flatMap(ImageFiles.pixelSize)
        let input = DesignRenderInput.make(item: item, html: html, css: css, screenshotPixelSize: shot)
        let layout = try await layout(input)
        return try await Task.detached(priority: .userInitiated) {
            try LayeredSVG.make(item: item, layout: layout, options: options)
        }.value
    }

    /// The walker's raw JSON, for fixtures.
    func layoutJSON(_ input: DesignRenderInput) async throws -> String {
        let arguments = DesignWalker.arguments(forceWidth: input.forceWidth, page: input.page, cutHeight: input.cutHeight)
        guard let json = try await run(input, script: DesignWalker.source, arguments: arguments) as? String else { throw DesignExportError.walkFailed }
        return json
    }

    /// Loads the document and runs one script in the app's content world. One job at a time.
    func run(_ input: DesignRenderInput, script: String, arguments: [String: Any]) async throws -> Any? {
        await acquire()
        defer { release() }
        do {
            return try await withTimeout(jobTimeout, error: .jobTimedOut) {
                try await self.job(input, script: script, arguments: arguments)
            }
        } catch {
            // A view that failed, timed out or was left by a cancelled job may still be busy
            // with that job's document. The next job gets a fresh one.
            dropView()
            if error is CancellationError || error is DesignExportError { throw error }
            if let error = error as? WKError, [.webContentProcessTerminated, .webViewInvalidated].contains(error.code) {
                throw DesignExportError.loadFailed
            }
            throw DesignExportError.walkFailed
        }
    }

    private func job(_ input: DesignRenderInput, script: String, arguments: [String: Any]) async throws -> Any? {
        guard let list = await rules.list() else { throw DesignExportError.renderUnavailable } // never load unguarded
        // A job cancelled while the rules compiled never touches the view of the next one.
        try Task.checkCancellation()
        let (view, handler) = currentView(rules: list)
        view.stopLoading()
        view.frame = CGRect(origin: .zero, size: input.viewport)
        let document = LiveDocument.build(html: input.html, css: input.css)
        try await withTimeout(loadTimeout, error: .loadTimedOut) {
            try await handler.load(document, in: view)
        }
        try Task.checkCancellation()
        return try await withTimeout(walkTimeout, error: .walkTimedOut) {
            try await view.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .defaultClient)
        }
    }

    /// The kept web view and its own navigation delegate, made when there is none.
    private func currentView(rules list: WKContentRuleList) -> (WKWebView, NavigationHandler) {
        if let webView, let navigation { return (webView, navigation) }
        let handler = NavigationHandler()
        let view = WKWebView(frame: .zero, configuration: LockedWebConfiguration.make(rules: list))
        view.navigationDelegate = handler
        view.allowsMagnification = false
        view.allowsBackForwardNavigationGestures = false
        handler.onTerminate = { [weak self, weak view] in
            guard let self, let view, self.webView === view else { return }
            self.dropView()
        }
        webView = view
        navigation = handler
        return (view, handler)
    }

    private func dropView() {
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
        navigation?.cancel()
        navigation = nil
    }

    // MARK: One at a time

    private func acquire() async {
        generation += 1
        if !busy { busy = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func release() {
        if waiting.isEmpty {
            busy = false
            webView?.stopLoading()
            scheduleIdleDrop()
        } else {
            waiting.removeFirst().resume()
        }
    }

    private func scheduleIdleDrop() {
        let mark = generation
        let delay = idleTimeout
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !self.busy, self.generation == mark else { return }
            self.dropView()
        }
    }

    /// Runs `work`, or throws `error` when it takes longer than `limit`. Whichever finishes
    /// first resumes the caller, once. A timeout or a cancel also cancels `work`.
    private func withTimeout<T>(_ limit: Duration, error: DesignExportError, _ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let resumer = Resumer<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                resumer.set(continuation)
                let worker = Task { @MainActor in
                    do { resumer.resume(.success(try await work())) } catch { resumer.resume(.failure(error)) }
                }
                resumer.worker = worker
                let timer = Task { @MainActor in
                    try? await Task.sleep(for: limit)
                    guard !Task.isCancelled else { return }
                    if resumer.resume(.failure(error)) { worker.cancel() }
                }
                resumer.timer = timer
            }
        } onCancel: {
            Task { @MainActor in
                resumer.resume(.failure(CancellationError()))
                resumer.worker?.cancel()
            }
        }
    }
}

/// Resumes a continuation once and ignores later calls, since a second resume traps. A result
/// that arrives before the continuation is set waits for it.
@MainActor
final class Resumer<T> {
    private var continuation: CheckedContinuation<T, Error>?
    private var early: Result<T, Error>?
    private var done = false
    /// The work and the timer behind this result, when there are any.
    var worker: Task<Void, Never>?
    var timer: Task<Void, Never>?

    func set(_ continuation: CheckedContinuation<T, Error>) {
        if let early {
            self.early = nil
            continuation.resume(with: early)
        } else {
            self.continuation = continuation
        }
    }

    /// True when this call decided the result.
    @discardableResult
    func resume(_ result: Result<T, Error>) -> Bool {
        guard !done else { return false }
        done = true
        timer?.cancel()
        if let continuation {
            self.continuation = nil
            continuation.resume(with: result)
        } else {
            early = result
        }
        return true
    }
}

/// The navigation delegate of one offscreen view: only the document itself loads, and each
/// load resumes its caller once. Only the navigation of the latest load counts, so the end of
/// an older one never resolves it.
@MainActor
final class NavigationHandler: NSObject, WKNavigationDelegate {
    private var resumer: Resumer<Void>?
    private var current: WKNavigation?
    var onTerminate: (() -> Void)?

    func load(_ document: String, in webView: WKWebView) async throws {
        let resumer = Resumer<Void>()
        self.resumer?.resume(.failure(CancellationError()))
        self.resumer = resumer
        current = nil
        try await withCheckedThrowingContinuation { continuation in
            resumer.set(continuation)
            current = webView.loadHTMLString(document, baseURL: nil)
        }
    }

    func cancel() {
        resumer?.resume(.failure(DesignExportError.loadFailed))
        resumer = nil
        current = nil
    }

    /// True for a callback of the latest load. WebKit always returns a navigation for a load;
    /// without one, any callback counts, as before.
    private func isCurrent(_ navigation: WKNavigation?) -> Bool {
        current == nil || navigation === current
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(LockedWebConfiguration.allows(action.request.url) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard isCurrent(navigation) else { return }
        resumer?.resume(.success(()))
        resumer = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard isCurrent(navigation) else { return }
        resumer?.resume(.failure(DesignExportError.loadFailed))
        resumer = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard isCurrent(navigation) else { return }
        resumer?.resume(.failure(DesignExportError.loadFailed))
        resumer = nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        resumer?.resume(.failure(DesignExportError.loadFailed))
        resumer = nil
        onTerminate?()
    }
}
