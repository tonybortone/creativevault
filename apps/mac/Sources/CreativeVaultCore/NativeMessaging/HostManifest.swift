import Foundation

/// The JSON file that tells Chrome where the native messaging host is.
/// https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging
public struct HostManifest: Codable, Hashable, Sendable {
    public var name: String
    public var description: String
    /// Absolute path to the host executable.
    public var path: String
    public var type: String
    public var allowed_origins: [String]

    public init(executable: URL, extensionIDs: [String]) {
        name = NativeHost.hostName
        description = "CreativeVault: saves what you capture in Chrome to your library folder."
        path = executable.standardizedFileURL.path
        type = "stdio"
        allowed_origins = extensionIDs.map { "chrome-extension://\($0)/" }
    }

    public var fileName: String { "\(name).json" }

    /// Chrome extension ids are 32 letters from a to p.
    public static func isValidExtensionID(_ id: String) -> Bool {
        id.count == 32 && id.allSatisfy { ("a"..."p").contains($0) }
    }

    /// Per user folders where Chromium based browsers look for host manifests.
    public static func browserDirectories(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> [URL] {
        let support = home.appendingPathComponent("Library/Application Support")
        return [
            "Google/Chrome",
            "Google/Chrome Beta",
            "Google/Chrome Dev",
            "Google/Chrome Canary",
            "Chromium",
            "BraveSoftware/Brave-Browser",
            "Microsoft Edge",
            "Arc/User Data",
        ].map { support.appendingPathComponent($0).appendingPathComponent("NativeMessagingHosts", isDirectory: true) }
    }

    /// Writes the manifest into every browser folder whose browser is installed
    /// (its parent folder exists). Chrome's folder is always written. Returns the files written.
    @discardableResult
    public func install(home: URL = URL(fileURLWithPath: NSHomeDirectory())) throws -> [URL] {
        let fm = FileManager.default
        var written: [URL] = []
        for (index, dir) in Self.browserDirectories(home: home).enumerated() {
            let browserExists = fm.fileExists(atPath: dir.deletingLastPathComponent().path)
            guard index == 0 || browserExists else { continue }
            let file = dir.appendingPathComponent(fileName)
            try JSONFiles.write(self, to: file)
            written.append(file)
        }
        return written
    }

    /// Where Chrome reads the manifest from.
    public static func chromeManifestURL(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> URL {
        browserDirectories(home: home)[0].appendingPathComponent("\(NativeHost.hostName).json")
    }

    /// The manifest Chrome would read today, if any.
    public static func installed(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> HostManifest? {
        try? JSONFiles.read(HostManifest.self, from: chromeManifestURL(home: home))
    }
}
