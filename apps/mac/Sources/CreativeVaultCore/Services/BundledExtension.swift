import CryptoKit
import Foundation

/// The Chrome extension shipped inside the app, until the Chrome Web Store listing exists.
///
/// `scripts/package-app.sh` copies the built extension (`apps/extension/dist`, with the
/// manifest `key` that fixes its id) to `Contents/Resources/Chrome Extension`. Setup copies
/// it to `~/Library/Application Support/CreativeVault/Chrome Extension`, where the person
/// drags it into the browser's extensions page once; Chrome then loads it from that folder.
/// When the app updates, the folder is refreshed in place, so Chrome picks up the new
/// version on its next reload without the person doing anything again.
public enum BundledExtension {
    public static let folderName = "Chrome Extension"
    /// Written into the copy: a fingerprint of the bundled files it was made from.
    static let stampName = ".creativevault-stamp"
    /// The page to paste in the browser to load it, when the browser has no address of its own
    /// (`ChromiumBrowser.extensionsPage`).
    public static let extensionsPage = "chrome://extensions"

    /// The extensions page of `browser`, Chrome's when there is none.
    public static func extensionsPage(for browser: ChromiumBrowser?) -> String {
        browser?.extensionsPage ?? Self.extensionsPage
    }

    /// The extension inside the app, when this build carries one.
    public static func bundled(in bundle: Bundle = .main) -> URL? {
        guard let resources = bundle.resourceURL else { return nil }
        let folder = resources.appendingPathComponent(folderName, isDirectory: true)
        return isExtension(folder) ? folder : nil
    }

    /// Where the person loads it from.
    public static func installedFolder(support: URL = AppPaths.supportDirectory) -> URL {
        support.appendingPathComponent(folderName, isDirectory: true)
    }

    /// A folder with a Manifest V3 `manifest.json` that carries a `key`.
    public static func isExtension(_ folder: URL) -> Bool {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return object["manifest_version"] as? Int == 3 && (object["key"] as? String).map { !$0.isEmpty } == true
    }

    public enum InstallResult: Equatable, Sendable {
        /// The copy was missing or out of date, and is now the bundled version.
        case installed
        /// The copy already matched the bundled files.
        case upToDate
    }

    public enum InstallError: Error, LocalizedError, Equatable {
        case notAnExtension
        public var errorDescription: String? { "This copy of CreativeVault has no Chrome extension inside." }
    }

    /// Copies `source` to `destination` when the copy is missing or differs from it. The new
    /// copy is staged next to the old one and swapped in, so the browser never reads half a
    /// folder.
    @discardableResult
    public static func install(from source: URL, to destination: URL) throws -> InstallResult {
        guard isExtension(source) else { throw InstallError.notAnExtension }
        let fm = FileManager.default
        let stamp = try fingerprint(source)
        let stampURL = destination.appendingPathComponent(stampName)
        if let current = try? String(contentsOf: stampURL, encoding: .utf8), current == stamp, isExtension(destination) {
            return .upToDate
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".\(folderName)-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        try fm.copyItem(at: source, to: staging)
        try Data(stamp.utf8).write(to: staging.appendingPathComponent(stampName))
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: destination)
        }
        return .installed
    }

    /// Refreshes an existing copy after an app update. Does nothing before setup made one.
    @discardableResult
    public static func refreshIfInstalled(from source: URL?, to destination: URL) throws -> InstallResult? {
        guard let source, FileManager.default.fileExists(atPath: destination.path) else { return nil }
        return try install(from: source, to: destination)
    }

    /// SHA-256 over every file's relative path and bytes, in a fixed order.
    static func fingerprint(_ folder: URL) throws -> String {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return "" }
        let base = folder.standardizedFileURL.resolvingSymlinksInPath().path
        var files: [(String, URL)] = []
        for case let url as URL in enumerator where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            let relative = String(path.dropFirst(base.count))
            if relative.hasSuffix("/" + stampName) { continue }
            files.append((relative, url))
        }
        var hasher = SHA256()
        for (relative, url) in files.sorted(by: { $0.0 < $1.0 }) {
            hasher.update(data: Data(relative.utf8))
            hasher.update(data: try Data(contentsOf: url))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension ExtensionStatus {
    /// The extension pinged the host after `moment`. An older `extension.json` (a test ping,
    /// a browser that was removed) never counts as the extension that is being set up now.
    public func isFresh(since moment: Date) -> Bool { lastSeen > moment }
}
