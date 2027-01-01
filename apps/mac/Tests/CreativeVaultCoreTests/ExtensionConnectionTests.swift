import Foundation
import Testing
@testable import CreativeVaultCore

/// Settings › Capture: Connected only when Chrome talked to the app in the last 24 hours, a
/// setup button whatever the state, and a line of help when it has been quiet.
@Suite("Extension connection")
struct ExtensionConnectionTests {
    let now = Date(timeIntervalSince1970: 1_794_600_000)
    let help = "If capturing doesn\u{2019}t start in Chrome, open chrome://extensions and click the reload arrow on CreativeVault."

    func connection(seen ago: TimeInterval?) -> ExtensionConnection {
        ExtensionConnection(status: ago.map { ExtensionStatus(lastSeen: now.addingTimeInterval(-$0)) }, now: now)
    }

    @Test("the help line names the browser's own extensions page")
    func helpPage() {
        let state = connection(seen: nil)
        #expect(state.help(browser: "Edge", extensionsPage: "edge://extensions")
            == "If capturing doesn\u{2019}t start in Edge, open edge://extensions and click the reload arrow on CreativeVault.")
        #expect(connection(seen: 60).help(browser: "Edge", extensionsPage: "edge://extensions") == nil)
    }

    @Test("seen in the last 24 hours: Connected, Set up again, no help")
    func connected() {
        let state = connection(seen: 2 * 3600)
        #expect(state == .connected(lastSeen: now.addingTimeInterval(-2 * 3600)))
        #expect(state.isConnected)
        #expect(state.badge(now: now) == "Connected")
        #expect(state.setUpTitle(browser: "Chrome") == "Set up again")
        #expect(state.help(browser: "Chrome", extensionsPage: "chrome://extensions") == nil)
    }

    @Test("seen 4 days ago: a neutral last seen badge, Set up again and the help line")
    func quiet() {
        let state = connection(seen: 4 * 24 * 3600 + 600)
        #expect(!state.isConnected)
        #expect(state.hasBeenSeen)
        #expect(state.badge(now: now) == "Last seen 4 days ago")
        #expect(state.setUpTitle(browser: "Chrome") == "Set up again")
        #expect(state.help(browser: "Chrome", extensionsPage: "chrome://extensions") == help)

        // 24 hours is no longer connected.
        let day = connection(seen: 24 * 3600)
        #expect(!day.isConnected)
        #expect(day.badge(now: now) == "Last seen 1 day ago")
    }

    @Test("never seen: no badge, Set up Chrome and the help line")
    func notSeen() {
        let state = connection(seen: nil)
        #expect(state == .notSeen)
        #expect(!state.hasBeenSeen)
        #expect(state.badge(now: now) == nil)
        #expect(state.setUpTitle(browser: "Chrome") == "Set up Chrome")
        #expect(state.help(browser: "Chrome", extensionsPage: "chrome://extensions") == help)
        // A status file whose date can't be read counts as never seen.
        #expect(ExtensionConnection(status: ExtensionStatus(lastSeen: .distantPast), now: now) == .notSeen)
    }
}
