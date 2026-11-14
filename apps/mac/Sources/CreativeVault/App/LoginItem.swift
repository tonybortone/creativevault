import AppKit
import CreativeVaultCore
import ServiceManagement

/// Settings › General › Open at login. Off by default. Uses SMAppService; when macOS refuses
/// it (an ad hoc signed app), falls back to a LaunchAgent in ~/Library/LaunchAgents.
enum LoginItem {
    static let agentLabel = "com.designcheer.creativevault.login"

    static var agentURL: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    static var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval: return true
        default: return FileManager.default.fileExists(atPath: agentURL.path)
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled, let executable = Bundle.main.executableURL, HostInstaller.isTemporaryLocation(executable) {
            throw HostInstaller.InstallError.temporaryLocation(executable.path)
        }
        if enabled {
            do {
                try SMAppService.mainApp.register()
            } catch {
                try writeAgent()
            }
        } else {
            try? SMAppService.mainApp.unregister()
            if FileManager.default.fileExists(atPath: agentURL.path) {
                try FileManager.default.removeItem(at: agentURL)
            }
        }
    }

    /// Opens this copy of the app at login, in the background like a login item.
    private static func writeAgent() throws {
        let plist: [String: Any] = [
            "Label": agentLabel,
            "ProgramArguments": ["/usr/bin/open", "-g", "-a", Bundle.main.bundlePath],
            "RunAtLoad": true,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: agentURL, options: .atomic)
    }
}
