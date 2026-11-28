import CreativeVaultCore
import Foundation
import WebKit

/// The one lock for every WebKit render of saved website code: the Live tab and the offscreen
/// walk behind Copy for Figma. The page runs no JavaScript, keeps nothing, opens no windows and
/// plays nothing by itself. `LiveRules` blocks every load that is not `about:` or `data:`, and
/// it is added before anything loads. Navigation away is cancelled (`allows`).
@MainActor
public enum LockedWebConfiguration {
    /// A fresh configuration with the lock. Pass the compiled rules when they are ready; else
    /// add them with `install(_:in:)` before the first load.
    public static func make(rules: WKContentRuleList? = nil) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.suppressesIncrementalRendering = true
        if let rules { configuration.userContentController.add(rules) }
        return configuration
    }

    /// Puts the rule list on a web view, replacing any other, before it loads a document.
    public static func install(_ rules: WKContentRuleList, in webView: WKWebView) {
        let controller = webView.configuration.userContentController
        controller.removeAllContentRuleLists()
        controller.add(rules)
    }

    /// The navigation policy: only the document itself (no address, `about:` or `data:`).
    nonisolated public static func allows(_ url: URL?) -> Bool {
        let scheme = url?.scheme?.lowercased()
        return scheme == nil || scheme == "about" || scheme == "data"
    }
}

/// The compiled `LiveDocument.contentRules`. The app compiles them once per run into the
/// default store; tests pass a store in a temporary folder.
@MainActor
public final class LiveRules {
    public static let shared = LiveRules(store: .default())
    private let store: WKContentRuleListStore?
    private var compiled: WKContentRuleList?

    public init(store: WKContentRuleListStore?) {
        self.store = store
    }

    /// The rule list, or nil when it cannot be compiled. Never load without it.
    public func list() async -> WKContentRuleList? {
        if let compiled { return compiled }
        guard let store else { return nil }
        let list = try? await store.compileContentRuleList(
            forIdentifier: "creativevault-live-offline",
            encodedContentRuleList: LiveDocument.contentRules
        )
        compiled = list
        return list
    }
}
