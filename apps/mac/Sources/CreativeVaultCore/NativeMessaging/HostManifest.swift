import Foundation

/// The JSON file that tells Chrome, and the other browsers in `ChromiumBrowser.all`, where the
/// native messaging host is.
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
        description = "CreativeVault: saves what you capture in your browser to your library folder."
        path = executable.standardizedFileURL.path
        type = "stdio"
        allowed_origins = extensionIDs.map { "chrome-extension://\($0)/" }
    }

    public var fileName: String { "\(name).json" }

    /// Whether a browser that reads `file` starts the same host and lets in every extension this
    /// manifest lets in. The description and any ids `file` adds do not matter.
    public func isMet(by file: HostManifest) -> Bool {
        file.name == name && file.type == type && file.path == path && Set(allowed_origins).isSubset(of: file.allowed_origins)
    }

    /// Chrome extension ids are 32 letters from a to p.
    public static func isValidExtensionID(_ id: String) -> Bool {
        id.count == 32 && id.allSatisfy { ("a"..."p").contains($0) }
    }

    /// Each browser's own `NativeMessagingHosts` folder, the one the app writes for it, one per
    /// browser in `ChromiumBrowser.all`, Chrome's first. Where each browser reads is its `lookup`.
    public static func browserDirectories(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> [URL] {
        ChromiumBrowser.all.map { hostDirectory(for: $0, home: home) }
    }

    /// `NativeMessagingHosts` in a browser's own folder.
    static func hostDirectory(for browser: ChromiumBrowser, home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support")
            .appendingPathComponent(browser.folder)
            .appendingPathComponent("NativeMessagingHosts", isDirectory: true)
    }

    /// The manifest file in a browser's own folder.
    public static func manifestURL(for browser: ChromiumBrowser, home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> URL {
        hostDirectory(for: browser, home: home).appendingPathComponent("\(NativeHost.hostName).json")
    }

    /// The browser folders `install` could not write, in the order of `ChromiumBrowser.all`, and
    /// the files it did write.
    public struct WriteError: Error, Equatable, LocalizedError {
        public struct Failure: Equatable, Sendable {
            public let browser: ChromiumBrowser
            public let reason: String
        }

        public let failures: [Failure]
        public let written: [URL]

        public var errorDescription: String? { failures.map { "\($0.browser.name): \($0.reason)" }.joined(separator: "\n") }
    }

    /// The browsers whose folder gets the manifest, with the file in it: Chrome's and the capture
    /// browser's always, even before that browser has run once, and any other once the browser
    /// has made its folder.
    static func targets(home: URL, captureBrowser: ChromiumBrowser?) -> [(browser: ChromiumBrowser, file: URL)] {
        let fm = FileManager.default
        var found: [(browser: ChromiumBrowser, file: URL)] = []
        for (index, browser) in ChromiumBrowser.all.enumerated()
        where index == 0 || browser == captureBrowser || fm.fileExists(atPath: hostDirectory(for: browser, home: home).deletingLastPathComponent().path) {
            found.append((browser: browser, file: manifestURL(for: browser, home: home)))
        }
        return found
    }

    /// Writes the manifest into Chrome's folder, the capture browser's and every other browser
    /// folder that exists (`targets`), and makes each file readable (mode 644): a file that is
    /// replaced keeps its mode, so one left unreadable would stay unreadable. A folder that cannot
    /// be written does not stop the others: once they are written, every failure is thrown in one
    /// `WriteError`. Returns the files written.
    @discardableResult
    public func install(home: URL = URL(fileURLWithPath: NSHomeDirectory()), captureBrowser: ChromiumBrowser? = nil) throws -> [URL] {
        var written: [URL] = []
        var failures: [WriteError.Failure] = []
        for target in Self.targets(home: home, captureBrowser: captureBrowser) {
            do {
                try JSONFiles.write(self, to: target.file)
                try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.file.path)
                written.append(target.file)
            } catch {
                failures.append(WriteError.Failure(browser: target.browser, reason: error.localizedDescription))
            }
        }
        if !failures.isEmpty { throw WriteError(failures: failures, written: written) }
        return written
    }

    /// Where Chrome reads the manifest from.
    public static func chromeManifestURL(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> URL {
        manifestURL(for: ChromiumBrowser.all[0], home: home)
    }

    /// The manifest Chrome would read today, if any.
    public static func installed(home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> HostManifest? {
        try? JSONFiles.read(HostManifest.self, from: chromeManifestURL(home: home))
    }

    /// The files `install` writes: Chrome's and the capture browser's always, the others when that
    /// browser has made its folder.
    public static func destinations(home: URL = URL(fileURLWithPath: NSHomeDirectory()), captureBrowser: ChromiumBrowser? = nil) -> [URL] {
        targets(home: home, captureBrowser: captureBrowser).map { $0.file }
    }
}

/// Keeps the host manifest of Chrome, of the capture browser and of every other browser in
/// `ChromiumBrowser.all` whose folder exists pointing at the `creativevault-host` inside this copy
/// of the app. The app runs it on every launch and again in the setup Chrome step, so a normal
/// install connects without any script, and moving the app rewrites the path.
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
        /// The capture browser, as `ChromiumBrowser` names it, when a folder it reads could not
        /// be written.
        case writeFailed(String)
        case temporaryLocation(String)

        public var errorDescription: String? {
            switch self {
            case .helperMissing: "Part of CreativeVault is missing, so your browser can\u{2019}t reach it. Download the app again and replace this copy."
            case .writeFailed(let browser): "CreativeVault couldn\u{2019}t connect to \(browser). Quit and reopen the app. If that doesn\u{2019}t help, install it again."
            case .temporaryLocation: "Move CreativeVault to your Applications folder, then open it again. Your browser can\u{2019}t reach it while it runs from a disk image or a temporary copy."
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

    /// The home folder whose browser folders get the manifest, for the app and for
    /// `creativevault-host --install`. `CREATIVEVAULT_HOME` points it elsewhere in debug builds,
    /// so test runs never change the real browser setup.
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
    ///
    /// `captureBrowser` is the browser the person captures in, nil when none is installed. Its
    /// folder is written even before it has run once. After writing, the app reads what is in the
    /// capture browser's own folder and in Chrome's, and it is an error only when the capture
    /// browser may then miss the host (`ChromiumBrowser.mayMissHost`), for example when a folder
    /// it could not write holds an old file that Vivaldi would read first. Another browser's
    /// folder that cannot be written is left as it is, and counts once that browser is the
    /// capture browser.
    @discardableResult
    public static func ensureInstalled(
        appExecutable: URL,
        home: URL = HostInstaller.home,
        extensionIDs: [String] = HostInstaller.extensionIDs,
        captureBrowser: ChromiumBrowser?
    ) throws -> Outcome {
        guard !isTemporaryLocation(appExecutable) else { throw InstallError.temporaryLocation(appExecutable.path) }
        let helper = helperURL(appExecutable: appExecutable)
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw InstallError.helperMissing(helper.path) }
        let wanted = HostManifest(executable: helper, extensionIDs: extensionIDs)
        var manifest = wanted
        for origin in HostManifest.installed(home: home)?.allowed_origins ?? [] where !manifest.allowed_origins.contains(origin) {
            manifest.allowed_origins.append(origin)
        }
        let current = HostManifest.destinations(home: home, captureBrowser: captureBrowser).map { try? JSONFiles.read(HostManifest.self, from: $0) }
        if current.allSatisfy({ $0 == manifest }) { return .unchanged }
        let written: [URL]
        do {
            written = try manifest.install(home: home, captureBrowser: captureBrowser)
        } catch let failed as HostManifest.WriteError {
            written = failed.written
        }
        if let captureBrowser, captureBrowser.mayMissHost(
            own: hostFile(at: HostManifest.manifestURL(for: captureBrowser, home: home), wanted: wanted),
            chrome: hostFile(at: HostManifest.chromeManifestURL(home: home), wanted: wanted)
        ) {
            throw InstallError.writeFailed(captureBrowser.name)
        }
        return .installed(written)
    }

    /// What a browser finds at `url`: a manifest that `wanted` is met by, another file, or nothing.
    static func hostFile(at url: URL, wanted: HostManifest) -> ChromiumBrowser.HostFile {
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        guard let found = try? JSONFiles.read(HostManifest.self, from: url), wanted.isMet(by: found) else { return .stale }
        return .reaches
    }
}
