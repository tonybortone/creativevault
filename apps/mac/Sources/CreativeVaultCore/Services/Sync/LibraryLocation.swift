import Foundation

/// Where a library folder lives: on this Mac, on an external drive, or in a folder a sync service
/// keeps the same on the person's Macs (iCloud Drive, Dropbox, another provider). Worked out once
/// from the path and a few resource values (`of(_:)`), never in a view body.
public struct LibraryLocation: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case thisMac
        /// The volume's name.
        case externalDrive(String)
        case iCloudDrive
        case dropbox
        /// "Google Drive", "OneDrive", "Box", or the first word of the provider's folder.
        case otherCloud(String)
    }

    public var kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }

    /// True for iCloud Drive, Dropbox and other sync providers.
    public var isSynced: Bool {
        switch kind {
        case .iCloudDrive, .dropbox, .otherCloud: true
        case .thisMac, .externalDrive: false
        }
    }

    /// "iCloud Drive", "Dropbox", "Google Drive", or nil when the library is not synced.
    public var providerName: String? {
        switch kind {
        case .iCloudDrive: "iCloud Drive"
        case .dropbox: "Dropbox"
        case .otherCloud(let name): name
        case .thisMac, .externalDrive: nil
        }
    }

    /// What a save still downloading names: "iCloud" for iCloud Drive and for libraries that are
    /// not synced (only iCloud leaves `.icloud` placeholders), "Dropbox", or the provider's name.
    public var downloadSource: String {
        switch kind {
        case .dropbox: "Dropbox"
        case .otherCloud(let name): name
        case .iCloudDrive, .thisMac, .externalDrive: "iCloud"
        }
    }

    /// Where `url` lives, in this order, after resolving links: under `<home>/Library/Mobile
    /// Documents` (iCloud Drive); under `<home>/Library/CloudStorage/<provider>`; under a folder
    /// the older Dropbox app lists in `<home>/.dropbox/info.json`; an item iCloud keeps (Desktop
    /// and Documents in iCloud); a volume that is not inside this Mac; else this Mac.
    public static func of(
        _ url: URL,
        home: URL = AppPaths.homeDirectory,
        isUbiquitous: (URL) -> Bool = defaultIsUbiquitous,
        isInternal: (URL) -> Bool? = defaultIsInternal
    ) -> LibraryLocation {
        let path = resolvedPath(url)
        let homePath = resolvedPath(home)
        if let kind = pathKind(path, home: homePath) { return LibraryLocation(kind: kind) }
        if dropboxRoots(home: home).contains(where: { isInside(path, $0) }) { return LibraryLocation(kind: .dropbox) }
        if isUbiquitous(url) { return LibraryLocation(kind: .iCloudDrive) }
        if isInternal(url) == false { return LibraryLocation(kind: .externalDrive(volumeName(of: url))) }
        return LibraryLocation(kind: .thisMac)
    }

    /// The first two rules, from the path alone (no disk reads), also used by
    /// `AppPaths.displayName(for:)`.
    static func pathKind(_ path: String, home: String) -> Kind? {
        if isInside(path, home + "/Library/Mobile Documents") { return .iCloudDrive }
        let cloud = home + "/Library/CloudStorage/"
        guard path.hasPrefix(cloud), let folder = path.dropFirst(cloud.count).split(separator: "/").first else { return nil }
        return cloudKind(folder: String(folder))
    }

    /// A folder of `~/Library/CloudStorage`: `Dropbox`, `Dropbox-Personal`, `GoogleDrive-<account>`,
    /// `OneDrive-<account>`, `Box-<account>`. The account part (often an email) is never shown.
    static func cloudKind(folder: String) -> Kind {
        if folder == "Dropbox" || folder.hasPrefix("Dropbox-") { return .dropbox }
        if folder.hasPrefix("GoogleDrive") { return .otherCloud("Google Drive") }
        if folder.hasPrefix("OneDrive") { return .otherCloud("OneDrive") }
        if folder == "Box" || folder.hasPrefix("Box-") { return .otherCloud("Box") }
        let first = folder.split(separator: "-").first.map(String.init) ?? folder
        return .otherCloud(first.isEmpty ? "Cloud" : first)
    }

    /// The folders the older Dropbox app syncs, from `<home>/.dropbox/info.json`.
    static func dropboxRoots(home: URL) -> [String] {
        let file = home.appendingPathComponent(".dropbox/info.json")
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return ["personal", "business"].compactMap { account in
            ((object[account] as? [String: Any])?["path"] as? String).map { resolvedPath(URL(fileURLWithPath: $0, isDirectory: true)) }
        }
    }

    static func resolvedPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func isInside(_ path: String, _ base: String) -> Bool {
        path == base || path.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }

    /// `isUbiquitousItem` of the folder, or of its nearest folder that exists (a library chosen in
    /// setup may not exist yet).
    public static let defaultIsUbiquitous: @Sendable (URL) -> Bool = { url in
        let existing = nearestExisting(url)
        return (try? existing.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true
    }

    /// Whether the volume is inside this Mac; nil when it cannot be read.
    public static let defaultIsInternal: @Sendable (URL) -> Bool? = { url in
        try? nearestExisting(url).resourceValues(forKeys: [.volumeIsInternalKey]).volumeIsInternal
    }

    static func volumeName(of url: URL) -> String {
        let values = try? nearestExisting(url).resourceValues(forKeys: [.volumeLocalizedNameKey, .volumeNameKey])
        return values?.volumeLocalizedName ?? values?.volumeName ?? "an external drive"
    }

    static func nearestExisting(_ url: URL) -> URL {
        var current = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: current.path), current.path != "/" {
            current = current.deletingLastPathComponent()
        }
        return current
    }
}
