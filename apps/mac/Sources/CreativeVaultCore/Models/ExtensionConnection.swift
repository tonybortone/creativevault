import Foundation

/// How the Chrome extension last reached the app, for Settings › Capture. Connected means it
/// talked to the app in the last 24 hours; an older contact only says when, since the extension
/// may have stopped working since.
public enum ExtensionConnection: Equatable, Sendable {
    /// The extension never reached the app on this Mac.
    case notSeen
    /// Seen in the last 24 hours.
    case connected(lastSeen: Date)
    /// Seen, but not in the last 24 hours.
    case quiet(lastSeen: Date)

    public static let recentWindow: TimeInterval = 24 * 3600

    public init(status: ExtensionStatus?, now: Date) {
        guard let status, status.lastSeen > .distantPast else { self = .notSeen; return }
        self = now.timeIntervalSince(status.lastSeen) < Self.recentWindow ? .connected(lastSeen: status.lastSeen) : .quiet(lastSeen: status.lastSeen)
    }

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var hasBeenSeen: Bool { self != .notSeen }

    /// The badge on the row: "Connected" (green in the app), "Last seen 4 days ago" (neutral),
    /// or none before the extension was ever seen.
    public func badge(now: Date) -> String? {
        switch self {
        case .notSeen: return nil
        case .connected: return "Connected"
        case .quiet(let lastSeen):
            let days = max(1, Int(now.timeIntervalSince(lastSeen) / (24 * 3600)))
            return days == 1 ? "Last seen 1 day ago" : "Last seen \(days) days ago"
        }
    }

    /// The setup button, always there: "Set up again" once the extension was seen, else
    /// "Set up Chrome" (or the browser in use).
    public func setUpTitle(browser: String) -> String {
        hasBeenSeen ? "Set up again" : "Set up \(browser)"
    }

    /// One line of help under the row while the extension has not talked to the app in the last
    /// 24 hours, with the browser's own extensions page (`ChromiumBrowser.extensionsPage`).
    public func help(browser: String, extensionsPage: String) -> String? {
        isConnected ? nil : "If capturing doesn\u{2019}t start in \(browser), open \(extensionsPage) and click the reload arrow on CreativeVault."
    }
}
