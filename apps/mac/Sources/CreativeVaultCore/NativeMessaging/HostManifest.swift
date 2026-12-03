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
            "Dia/User Data",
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

    /// The files `install` writes: Chrome's always, the others when that browser is installed.
    public static func destinations(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> [URL] {
        let fm = FileManager.default
        return browserDirectories(home: home).enumerated().compactMap { index, dir in
            index == 0 || fm.fileExists(atPath: dir.deletingLastPathComponent().path)
                ? dir.appendingPathComponent("\(NativeHost.hostName).json") : nil
        }
    }
}

/// Keeps Chrome's host manifest pointing at the `creativevault-host` inside this copy of the app.
/// The app runs it on every launch and again in the setup Chrome step, so a normal install
/// connects without any script, and moving the app rewrites the path.
public enum HostInstaller {
    /// The unpacked extension's id, fixed by the `key` in its manifest: the copy setup adds, the
    /// release zip and a build of the source all have it (`EXTENSION_ID` in packages/core).
    public static let unpackedExtensionID = "mlpepodlbdlfobmbcnfmamochhhnohgg"

    /// The id the Chrome Web Store gave the CreativeVault item, nil until the item exists
    /// (docs/chrome-web-store.md). The Store copy is built without the `key`, so its id differs.
    /// Same as `STORE_EXTENSION_ID` in packages/core: `npm run check -- root` compares them.
    public static let storeExtensionID: String? = nil

    /// Every id the host manifest lets in, the unpacked copy's first.
    public static let extensionIDs = [unpackedExtensionID] + [storeExtensionID].compactMap { $0 }

    public enum Outcome: Equatable, Sendable {
        case unchanged
        case installed([URL])
    }

    public enum InstallError: Error, Equatable, LocalizedError {
        case helperMissing(String)
        case writeFailed(String)
        case temporaryLocation(String)

        public var errorDescription: String? {
            switch self {
            case .helperMissing: "Part of CreativeVault is missing, so Chrome can\u{2019}t reach it. Download the app again and replace this copy."
            case .writeFailed: "CreativeVault couldn\u{2019}t connect to Chrome. Quit and reopen the app. If that doesn\u{2019}t help, install it again."
            case .temporaryLocation: "Move CreativeVault to your Applications folder, then open it again. Chrome can\u{2019}t reach it while it runs from a disk image or a temporary copy."
            }
        }
    }

    /// True when the app runs from somewhere that will not last: a translocated copy (opened
    /// from Downloads without moving it, under `/AppTranslocation/`) or a read only volume such
    /// as a disk image. Nothing is pointed at such a path.
    public static func isTemporaryLocation(_ appExecutable: URL) -> Bool {
        let path = appExecutable.resolvingSymlinksInPath().path
        if path.contains("/AppTranslocation/") { return true }
        let readOnly = (try? appExecutable.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly
        return readOnly == true
    }

    /// The home folder whose browser folders get the manifest. `CREATIVEVAULT_HOME` points it
    /// elsewhere, so test runs of the app never change the real Chrome setup.
    public static var home: URL {
        if let override = DevEnvironment.value("CREATIVEVAULT_HOME") {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory())
    }

    /// The host sits next to the app's executable, in `CreativeVault.app/Contents/MacOS`.
    public static func helperURL(appExecutable: URL) -> URL {
        appExecutable.resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("creativevault-host")
    }

    /// Writes the manifest when it is missing, points somewhere else, or lacks one of our ids.
    /// Ids another tool added (for example `scripts/install-host.sh <id>`) are kept.
    @discardableResult
    public static func ensureInstalled(
        appExecutable: URL,
        home: URL = HostInstaller.home,
        extensionIDs: [String] = HostInstaller.extensionIDs
    ) throws -> Outcome {
        guard !isTemporaryLocation(appExecutable) else { throw InstallError.temporaryLocation(appExecutable.path) }
        let helper = helperURL(appExecutable: appExecutable)
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw InstallError.helperMissing(helper.path) }
        var manifest = HostManifest(executable: helper, extensionIDs: extensionIDs)
        for origin in HostManifest.installed(home: home)?.allowed_origins ?? [] where !manifest.allowed_origins.contains(origin) {
            manifest.allowed_origins.append(origin)
        }
        let current = HostManifest.destinations(home: home).map { try? JSONFiles.read(HostManifest.self, from: $0) }
        if current.allSatisfy({ $0 == manifest }) { return .unchanged }
        do {
            return .installed(try manifest.install(home: home))
        } catch {
            throw InstallError.writeFailed(error.localizedDescription)
        }
    }
}
