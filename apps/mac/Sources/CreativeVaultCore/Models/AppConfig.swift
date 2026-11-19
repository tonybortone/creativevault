import CryptoKit
import Foundation

/// Environment overrides for development and tests: `CREATIVEVAULT_SUPPORT_DIR`,
/// `CREATIVEVAULT_HOME`, `CREATIVEVAULT_LIBRARY`. Only debug builds read them; a release build
/// ignores them all, so they can never move the licence or the library of a shipped app.
///
/// The licence's own, for trying Polar's sandbox (docs/spec.md, section 7), apply only when
/// `CREATIVEVAULT_SUPPORT_DIR` is set too, so the licence is the test file vault in that folder:
/// `CREATIVEVAULT_POLAR_ENV`, `CREATIVEVAULT_POLAR_ORG`, `CREATIVEVAULT_POLAR_PORTAL` and
/// `CREATIVEVAULT_POLAR_CHECKOUT` (`PolarConfig`), `CREATIVEVAULT_MACHINE_FINGERPRINT` and
/// `CREATIVEVAULT_MACHINE_NAME` (`LicenceStore.machineIdentity`, one simulated Mac per run), and
/// `CREATIVEVAULT_NOW_OFFSET` in seconds (`LicenceClock`, never the system clock).
public enum DevEnvironment {
    public static func value(_ name: String) -> String? {
        #if DEBUG
        guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else { return nil }
        return value
        #else
        return nil
        #endif
    }
}

/// Where per Mac files live: `~/Library/Application Support/CreativeVault`.
/// Debug builds can use another folder with `CREATIVEVAULT_SUPPORT_DIR` (tests, development).
public enum AppPaths {
    public static var supportDirectory: URL {
        if let override = DevEnvironment.value("CREATIVEVAULT_SUPPORT_DIR") {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("CreativeVault", isDirectory: true)
    }

    public static func config(in dir: URL = supportDirectory) -> URL { dir.appendingPathComponent("config.json") }
    public static func licence(in dir: URL = supportDirectory) -> URL { dir.appendingPathComponent("licence.json") }
    public static func extensionStatus(in dir: URL = supportDirectory) -> URL { dir.appendingPathComponent("extension.json") }

    /// The home folder: `CREATIVEVAULT_HOME` in debug builds (as `HostManifest` reads it), else the
    /// user's own. Where libraries are looked for and named.
    public static var homeDirectory: URL {
        if let override = DevEnvironment.value("CREATIVEVAULT_HOME") {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    /// The default library: iCloud Drive › CreativeVault.
    public static var defaultLibrary: URL {
        homeDirectory.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/CreativeVault", isDirectory: true)
    }

    /// Short name for a library path, from the path alone: `iCloud Drive › CreativeVault`,
    /// `Dropbox › CreativeVault`, `Google Drive › CreativeVault` (never the account in the
    /// provider's folder name), or the folders under the home folder.
    public static func displayName(for url: URL) -> String {
        let path = url.standardizedFileURL.path
        let homeURL = homeDirectory.standardizedFileURL
        let home = homeURL.path
        let icloud = homeURL.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs").path
        if path.hasPrefix(icloud) {
            let rest = path.dropFirst(icloud.count).split(separator: "/").map(String.init)
            return (["iCloud Drive"] + rest).joined(separator: " › ")
        }
        let cloud = homeURL.appendingPathComponent("Library/CloudStorage").path + "/"
        if path.hasPrefix(cloud) {
            let parts = path.dropFirst(cloud.count).split(separator: "/").map(String.init)
            if let folder = parts.first {
                let provider: String
                switch LibraryLocation.cloudKind(folder: folder) {
                case .dropbox: provider = "Dropbox"
                case .otherCloud(let name): provider = name
                default: provider = folder
                }
                return ([provider] + parts.dropFirst()).joined(separator: " › ")
            }
        }
        if path.hasPrefix(home) {
            let rest = path.dropFirst(home.count).split(separator: "/").map(String.init)
            return rest.isEmpty ? "Home" : rest.joined(separator: " › ")
        }
        return path.split(separator: "/").map(String.init).joined(separator: " › ")
    }

    /// The Dropbox folder, when there is one: `~/Library/CloudStorage/Dropbox`, else a folder the
    /// older Dropbox app lists. For setup's "Use Dropbox instead" only.
    public static var dropboxFolder: URL? {
        let fm = FileManager.default
        let cloud = homeDirectory.appendingPathComponent("Library/CloudStorage/Dropbox", isDirectory: true)
        if fm.fileExists(atPath: cloud.path) { return cloud }
        return LibraryLocation.dropboxRoots(home: homeDirectory)
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            .first { fm.fileExists(atPath: $0.path) }
    }

    // MARK: Per Mac caches of a library

    /// Where this Mac keeps a library's search records, never inside the library, so nothing
    /// extra syncs: `<support>/Libraries/<first 16 hex of SHA 256 of the resolved path>/`.
    public static func libraryCacheDirectory(for root: URL, in support: URL) -> URL {
        let path = root.resolvingSymlinksInPath().standardizedFileURL.path
        let hex = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        return support.appendingPathComponent("Libraries", isDirectory: true).appendingPathComponent(String(hex.prefix(16)), isDirectory: true)
    }

    /// Marks a library's cache folder as used today: makes it, writes `library.txt` with the
    /// library's path (keeping a `migrated:` line), and sets its date to `now`. Called when the
    /// library opens.
    public static func markLibraryCacheUsed(for root: URL, in support: URL, now: Date) {
        let folder = libraryCacheDirectory(for: root, in: support)
        let file = folder.appendingPathComponent("library.txt")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let migrated = old.split(separator: "\n").first { $0.hasPrefix("migrated: ") }
        let text = (["path: \(root.standardizedFileURL.path)"] + (migrated.map { [String($0)] } ?? [])).joined(separator: "\n") + "\n"
        if text != old { try? Data(text.utf8).write(to: file, options: .atomic) }
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
    }

    /// Removes the cache folders of libraries not opened for 90 days: those whose `library.txt`
    /// is older. The open library's folder (`keeping`) is never removed, nor any folder whose name
    /// is not 16 hex characters, nor one without a `library.txt`.
    public static func removeOldLibraryCaches(in support: URL, keeping current: URL?, now: Date) {
        let fm = FileManager.default
        let libraries = support.appendingPathComponent("Libraries", isDirectory: true)
        let kept = current.map { libraryCacheDirectory(for: $0, in: support).lastPathComponent }
        let hex = Set("0123456789abcdef")
        for folder in (try? fm.contentsOfDirectory(at: libraries, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? [] {
            let name = folder.lastPathComponent
            guard name.count == 16, name.allSatisfy(hex.contains), name != kept,
                  let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true,
                  let used = try? folder.appendingPathComponent("library.txt").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { continue }
            if now.timeIntervalSince(used) > 90 * 24 * 3600 { try? fm.removeItem(at: folder) }
        }
    }

    /// At most the last two folders, after a leading "…": `… › onb-light › library`.
    /// Short names such as `iCloud Drive › CreativeVault` stay whole.
    public static func shortDisplayName(for url: URL) -> String {
        let parts = displayName(for: url).components(separatedBy: " › ")
        guard parts.count > 2 else { return parts.joined(separator: " › ") }
        return (["…"] + parts.suffix(2)).joined(separator: " › ")
    }

    /// True under `<home>/Library/Mobile Documents/`, from the path alone (no disk reads).
    /// `LibraryLocation.of` also knows Desktop and Documents in iCloud.
    public static func isInICloudDrive(_ url: URL) -> Bool {
        let base = homeDirectory.standardizedFileURL.appendingPathComponent("Library/Mobile Documents").path + "/"
        return url.standardizedFileURL.path.hasPrefix(base)
    }

    /// The library that stays on this Mac: `~/CreativeVault`. The home folder itself is never
    /// synced by iCloud (unlike Desktop and Documents, which can be).
    public static var localLibrary: URL {
        homeDirectory.appendingPathComponent("CreativeVault", isDirectory: true)
    }

    /// True when iCloud Drive is turned on for this user, so its folder exists.
    public static var iCloudDriveAvailable: Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: defaultLibrary.deletingLastPathComponent().path, isDirectory: &isFolder) && isFolder.boolValue
    }
}

/// Per Mac settings: where the library is, setup state, appearance, profile.
public struct AppConfig: Codable, Hashable, Sendable {
    public enum Theme: String, Codable, CaseIterable, Sendable { case light, dark, auto }

    public var libraryPath: String?
    public var setupComplete: Bool
    public var theme: Theme
    public var profileName: String?
    /// Banners and notices the user closed.
    public var dismissedNotices: [String]
    /// The library's view and grid card size, remembered between launches.
    public var viewMode: ViewMode
    public var cardSize: CardSize
    /// Each page's sort, by `SaveSort.pageKey`. Pages sorted newest first are left out.
    public var sorts: [String: SaveSort]

    public init(
        libraryPath: String? = nil,
        setupComplete: Bool = false,
        theme: Theme = .auto,
        profileName: String? = nil,
        dismissedNotices: [String] = [],
        viewMode: ViewMode = .grid,
        cardSize: CardSize = .medium,
        sorts: [String: SaveSort] = [:]
    ) {
        self.libraryPath = libraryPath
        self.setupComplete = setupComplete
        self.theme = theme
        self.profileName = profileName
        self.dismissedNotices = dismissedNotices
        self.viewMode = viewMode
        self.cardSize = cardSize
        self.sorts = sorts
    }

    enum CodingKeys: String, CodingKey {
        case libraryPath, setupComplete, theme, profileName, dismissedNotices, viewMode, cardSize, sorts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        libraryPath = try c.decodeIfPresent(String.self, forKey: .libraryPath)
        setupComplete = try c.decodeIfPresent(Bool.self, forKey: .setupComplete) ?? false
        theme = (try? c.decodeIfPresent(Theme.self, forKey: .theme)) ?? .auto
        profileName = try c.decodeIfPresent(String.self, forKey: .profileName)
        dismissedNotices = try c.decodeIfPresent([String].self, forKey: .dismissedNotices) ?? []
        // A value from a newer app falls back to the default instead of losing the config.
        viewMode = (try? c.decodeIfPresent(ViewMode.self, forKey: .viewMode)) ?? .grid
        cardSize = (try? c.decodeIfPresent(CardSize.self, forKey: .cardSize)) ?? .medium
        sorts = (try? c.decodeIfPresent([String: SaveSort].self, forKey: .sorts)) ?? [:]
    }

    public var libraryURL: URL? { libraryPath.map { URL(fileURLWithPath: $0, isDirectory: true) } }
}

/// Reads and writes `config.json`. Shared by the app and the messaging host.
public struct AppConfigStore: Sendable {
    public let url: URL

    public init(url: URL = AppPaths.config()) {
        self.url = url
    }

    public func load() -> AppConfig {
        guard let data = try? Data(contentsOf: url) else { return AppConfig() }
        return (try? JSONDecoder().decode(AppConfig.self, from: data)) ?? AppConfig()
    }

    public func save(_ config: AppConfig) throws {
        try JSONFiles.write(config, to: url)
    }
}

/// What the messaging host last heard from the extension.
public struct ExtensionStatus: Codable, Hashable, Sendable {
    public var lastSeen: Date
    public var origin: String?
    /// The picker shortcut set in Chrome, when the extension sent it with its ping.
    public var shortcut: String?

    public init(lastSeen: Date, origin: String? = nil, shortcut: String? = nil) {
        self.lastSeen = lastSeen
        self.origin = origin
        self.shortcut = shortcut
    }

    enum CodingKeys: String, CodingKey { case lastSeen, origin, shortcut }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastSeen = ISODate.parse(try c.decode(String.self, forKey: .lastSeen)) ?? .distantPast
        origin = try c.decodeIfPresent(String.self, forKey: .origin)
        shortcut = try? c.decodeIfPresent(String.self, forKey: .shortcut)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ISODate.format(lastSeen), forKey: .lastSeen)
        try c.encodeIfPresent(origin, forKey: .origin)
        try c.encodeIfPresent(shortcut, forKey: .shortcut)
    }

    public static func load(from url: URL = AppPaths.extensionStatus()) -> ExtensionStatus? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ExtensionStatus.self, from: data)
    }
}

/// Pretty printed, atomic JSON writes.
public enum JSONFiles {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = try encoder().encode(value)
        data.append(0x0A)
        try data.write(to: url, options: .atomic)
    }

    public static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
}
