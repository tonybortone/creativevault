import CreativeVaultCore
import Foundation

/// Settings › AI apps: connects the AI apps on this Mac to `creativevault-mcp`, the helper inside
/// this copy of the app, and removes it again. The settings files are read and written off the
/// main thread, by `AIConnections` in Core.
extension AppModel {
    /// The connections of this copy of the app. Nil only when the app has no executable.
    nonisolated static func aiConnections(claudeCode: ClaudeCodeCLI = .live) -> AIConnections? {
        guard let executable = Bundle.main.executableURL else { return nil }
        return AIConnections(appExecutable: executable, claudeCode: claudeCode)
    }

    /// Reads every app's state again. Finding Claude Code may start a shell, so it runs off the
    /// main thread, and the tool is looked for once per check.
    func refreshAIApps() {
        aiAppsCheck += 1
        let check = aiAppsCheck
        Task.detached(priority: .utility) {
            let live = ClaudeCodeCLI.live
            let tool = live.locate()
            guard let connections = AppModel.aiConnections(claudeCode: ClaudeCodeCLI(locate: { tool }, run: live.run)) else { return }
            let states = Dictionary(uniqueKeysWithValues: AIApp.allCases.map { ($0, connections.state(of: $0)) })
            await MainActor.run { [weak self] in
                guard let self, self.aiAppsCheck == check else { return }
                self.aiApps = states
                self.claudeCodeFound = tool != nil
            }
        }
    }

    /// Connect, or Connect again for a copy that moved: adds this helper to the app's settings.
    func connectAIApp(_ app: AIApp) {
        change(app, success: "Connected to \(app.name). \(app.afterConnecting)") { try $0.connect(app) }
    }

    /// Remove: takes only CreativeVault out of the app's settings.
    func disconnectAIApp(_ app: AIApp) {
        change(app, success: "Removed from \(app.name)") { try $0.disconnect(app) }
    }

    /// For an app CreativeVault doesn't know: the MCP settings to paste in it. Like Connect, it
    /// refuses a copy of the app that runs from a disk image or a temporary place, whose helper
    /// path would soon be gone.
    func copyAISettings() {
        guard let connections = readyConnections() else { return }
        copyText(connections.settingsJSON, confirmation: "Settings copied. Paste them in your AI app\u{2019}s MCP settings.")
    }

    /// For Claude Code when its command line tool isn't found: the command to run in Terminal.
    /// It replaces any earlier CreativeVault entry, so it also repairs one for a moved app.
    func copyClaudeCodeCommand() {
        guard let connections = readyConnections() else { return }
        copyText(connections.claudeCodeCommand, confirmation: "Command copied. Paste it in Terminal and press Return.")
    }

    /// The connections, once the helper is checked as Connect checks it; else the error is shown.
    private func readyConnections() -> AIConnections? {
        guard let connections = AppModel.aiConnections() else { return nil }
        do {
            try connections.checkReady()
        } catch {
            showError(error.localizedDescription)
            return nil
        }
        return connections
    }

    /// On launch: settings that point at this helper where an earlier copy of the app was
    /// follow it to this copy. Silent, since it never fails; the page shows what it finds.
    func repairAIApps() {
        guard let connections = AppModel.aiConnections() else { return }
        Task.detached(priority: .utility) {
            let repaired = connections.repairMovedCopies()
            guard !repaired.isEmpty else { return }
            await MainActor.run { [weak self] in
                guard let self, !self.aiApps.isEmpty else { return }
                self.refreshAIApps()
            }
        }
    }

    /// One change at a time: the page disables its buttons while `aiAppBusy` is set. The work
    /// runs off the main thread, then the page reads every state again.
    private func change(_ app: AIApp, success: String, _ work: @escaping @Sendable (AIConnections) throws -> Void) {
        guard aiAppBusy == nil, let connections = AppModel.aiConnections() else { return }
        aiAppBusy = app
        Task.detached(priority: .userInitiated) {
            var failure: String?
            var cannotRun = false
            do {
                try work(connections)
            } catch {
                failure = error.localizedDescription
                if case AIConnectionError.claudeCodeCannotRun = error { cannotRun = true }
            }
            await MainActor.run { [weak self, failure, cannotRun] in
                guard let self else { return }
                self.aiAppBusy = nil
                if cannotRun { self.claudeCodeCannotRun = true }
                if let failure {
                    self.showError(failure)
                } else {
                    self.show(Toast(style: .success, message: success))
                }
                self.refreshAIApps()
            }
        }
    }
}
