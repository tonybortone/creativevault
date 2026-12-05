import Foundation

/// Where the MCP helper finds the library, worked out again for every tool call, so a library
/// changed in the app is picked up without restarting the AI app. In this order:
/// 1. `--library <path>`;
/// 2. `CREATIVEVAULT_LIBRARY`, trimmed, when not empty (a documented option of the helper, so
///    release builds read it too, unlike `DevEnvironment`);
/// 3. `libraryPath` in the app's `config.json`, trimmed, when not empty;
/// 4. the default library, iCloud Drive › CreativeVault.
public struct MCPLibraryLocator: Sendable {
    public var argument: String?
    public var environment: @Sendable () -> [String: String]
    public var configURL: URL
    public var defaultLibrary: URL

    public static let environmentKey = "CREATIVEVAULT_LIBRARY"

    public init(
        argument: String? = nil,
        environment: @escaping @Sendable () -> [String: String] = { ProcessInfo.processInfo.environment },
        configURL: URL = AppPaths.config(),
        defaultLibrary: URL = AppPaths.defaultLibrary
    ) {
        self.argument = argument
        self.environment = environment
        self.configURL = configURL
        self.defaultLibrary = defaultLibrary
    }

    public func root() -> URL {
        if let argument, !argument.isEmpty { return Self.folder(argument) }
        if let value = Self.trimmed(environment()[Self.environmentKey]) { return Self.folder(value) }
        if let path = Self.trimmed(AppConfigStore(url: configURL).load().libraryPath) { return Self.folder(path) }
        return defaultLibrary.standardizedFileURL
    }

    static func trimmed(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    static func folder(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
    }
}

/// The library as one tool call reads it: one `LibraryStore.load()`, nothing kept between
/// calls. Strictly read only: no `prepare()`, no writer, no lock, no index, no cache. Only
/// files on this Mac are read; one that is not here yet is asked for and skipped.
struct MCPLibrary {
    let root: URL
    let store: LibraryStore
    let snapshot: LibrarySnapshot

    var probe: any CloudFileProbe { store.probe }

    /// A library is there when `<root>/spaces` is a folder.
    static func exists(at root: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: root.appendingPathComponent("spaces").path, isDirectory: &isFolder) && isFolder.boolValue
    }

    init(root: URL, probe: any CloudFileProbe, location: LibraryLocation?) {
        self.root = root
        store = LibraryStore(root: root, probe: probe, location: location)
        snapshot = store.load()
    }

    // MARK: Spaces

    /// The space a name or folder name refers to: the exact folder, else a folder, else a
    /// space name, ignoring case, spaces, `_` and `-` (the Node server's rule).
    func findSpace(_ name: String) -> Space? {
        let spaces = snapshot.spaces.sorted { $0.folder < $1.folder }
        let wanted = Self.key(name)
        return spaces.first { $0.folder == name }
            ?? spaces.first { Self.key($0.folder) == wanted }
            ?? spaces.first { Self.key($0.name) == wanted }
    }

    static func key(_ text: String) -> String {
        String(text.lowercased().filter { !$0.isWhitespace && $0 != "_" && $0 != "-" })
    }

    /// The name the app shows; a blank name falls back to the folder's display name.
    static func name(of space: Space) -> String {
        space.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? SpaceFolder(name: space.folder, saveCount: 0).displayName
            : space.name
    }

    /// " from iCloud", " from Dropbox", or nothing for a library on this Mac.
    var downloadSource: String {
        store.location.isSynced ? " from \(store.location.downloadSource)" : ""
    }

    // MARK: Files

    /// A file a save lists: inside the save folder once links are resolved
    /// (`SavedItem.fileURL`), there, and a regular file. Its contents may still be in the cloud.
    static func file(_ path: String?, of item: SavedItem) -> URL? {
        guard let url = item.fileURL(path) else { return nil }
        var info = stat()
        guard stat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return url
    }

    /// Picture files in the save's `board/` folder, in number order: `board/2.png` before
    /// `board/10.png`. For a board whose `save.json` lists no pictures.
    static func boardFiles(of item: SavedItem) -> [String] {
        let folder = item.folderURL.appendingPathComponent(TextFiles.boardFolder, isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names
            .filter { !$0.hasPrefix(".") && TextFiles.isPicture($0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { "\(TextFiles.boardFolder)/\($0)" }
    }

    /// A text file cut to `max` characters, never inside a character. Nil when the file is not
    /// there or not on this Mac yet (then it is asked for).
    func readText(_ url: URL?, max: Int) -> (text: String, cut: Bool)? {
        guard let url else { return nil }
        switch probe.state(of: url) {
        case .local: break
        case .notDownloaded, .downloading:
            probe.requestDownload(url)
            return nil
        case .missing: return nil
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        // A character takes at least one byte, and the first `max` characters of a text that
        // needs more than this many bytes are cut anyway.
        let limit = (max + 1) * 4
        guard let data = try? handle.read(upToCount: limit + 1) else { return nil }
        return Self.cut(data.prefix(limit), complete: data.count <= limit, max: max)
    }

    static func cut(_ data: Data, complete: Bool, max: Int) -> (text: String, cut: Bool) {
        var text = String(decoding: data, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        if let end = text.index(text.startIndex, offsetBy: max, limitedBy: text.endIndex), end < text.endIndex {
            return (String(text[..<end]), true)
        }
        guard complete else {
            // The bytes read may end inside the last character: leave it out.
            if !text.isEmpty { text.removeLast() }
            return (text, true)
        }
        return (text, false)
    }
}
