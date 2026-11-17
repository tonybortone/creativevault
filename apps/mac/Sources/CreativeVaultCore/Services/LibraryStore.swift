import Foundation

public enum LibraryError: Error, Equatable, LocalizedError {
    case notFound(String)
    case spaceNotFound(String)
    case spaceExists(String)
    case invalidName(String)
    case writeFailed(String)
    case fileTooBig(String)
    case folderExists(String)
    /// The disk that holds the library has no room for the save.
    case diskFull(needed: Int64, free: Int64)
    /// A prompt or code save came without its text.
    case missingText
    /// A text file over its kind's limit: 1 MB for a prompt, 2 MB for code.
    case textTooLong(name: String, limitMB: Int)
    /// The text file changed while it was being edited (another app, another Mac).
    case changedElsewhere

    public var errorDescription: String? {
        switch self {
        case .notFound: "Your library folder can\u{2019}t be found."
        case .spaceNotFound: "That space is no longer in your library. It may have been moved or deleted in the Finder."
        case .spaceExists(let name): "You already have a space called \(name). Try another name."
        case .invalidName: "That name can\u{2019}t be used. Avoid / and :, and don\u{2019}t start it with a dot."
        case .writeFailed: "Couldn\u{2019}t write to your library folder. Check that its drive is connected, then try again."
        case .folderExists(let name): "This space already has a folder called \(name). Try another name."
        case .fileTooBig(let name): "\(name) is over \(LibraryStore.maxImportBytes / (1024 * 1024)) MB, too big to import."
        case .diskFull(let needed, let free):
            "The disk with your library is almost full, \(DiskSpace.text(free)) left. Free up some space, then save again."
        case .missingText: "There\u{2019}s no text in this save, so it wasn\u{2019}t kept. Copy or select the text again, then save."
        case .textTooLong(let name, let limitMB):
            "\(name) is over \(limitMB) MB, too long for one save. Split it into smaller files, then import them."
        case .changedElsewhere: "This prompt changed in another app. Open it again to see the new version."
        }
    }
}

/// A file to write into a save folder: bytes in memory, or a file on disk that is copied
/// without being read into memory (imports).
public struct FileBlob: Sendable, Hashable {
    public enum Content: Sendable, Hashable {
        case data(Data)
        case file(URL)
    }

    public var content: Content
    /// Without the dot, for example `png` or `webp`.
    public var fileExtension: String

    public init(data: Data, fileExtension: String) {
        self.content = .data(data)
        self.fileExtension = fileExtension
    }

    public init(copying url: URL, fileExtension: String) {
        self.content = .file(url)
        self.fileExtension = fileExtension
    }

    public var byteCount: Int {
        switch content {
        case .data(let data): data.count
        case .file(let url): ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize) ?? 0
        }
    }

    func write(to destination: URL) throws {
        switch content {
        case .data(let data): try data.write(to: destination)
        case .file(let url): try FileManager.default.copyItem(at: url, to: destination)
        }
    }
}

/// The files that come with a new save.
public struct SaveFilesPayload: Sendable {
    public var preview: FileBlob?
    public var screenshot: FileBlob?
    public var html: String?
    public var css: String?
    public var video: FileBlob?
    public var favicon: FileBlob?
    /// Font files by file name, written to `fonts/`.
    public var fonts: [String: FileBlob]
    /// The original image of an image save, written to `image.<ext>`.
    public var image: FileBlob?
    /// The text of a prompt or a code save, written to `TextFiles.path(for:)`.
    public var text: String?
    /// What a prompt made, written to `results/<n>.<ext>` in order.
    public var results: [FileBlob]
    /// A board's pictures, written to `board/<n>.<ext>` in order.
    public var board: [BoardImage]

    public init(
        preview: FileBlob? = nil, screenshot: FileBlob? = nil, html: String? = nil, css: String? = nil, video: FileBlob? = nil,
        favicon: FileBlob? = nil, fonts: [String: FileBlob] = [:], image: FileBlob? = nil,
        text: String? = nil, results: [FileBlob] = [], board: [BoardImage] = []
    ) {
        self.preview = preview
        self.screenshot = screenshot
        self.html = html
        self.css = css
        self.video = video
        self.favicon = favicon
        self.fonts = fonts
        self.image = image
        self.text = text
        self.results = results
        self.board = board
    }

    public var byteCount: Int {
        [preview?.byteCount, screenshot?.byteCount, video?.byteCount, favicon?.byteCount, image?.byteCount].compactMap { $0 }.reduce(0, +)
            + (html?.utf8.count ?? 0) + (css?.utf8.count ?? 0) + fonts.values.reduce(0) { $0 + $1.byteCount }
            + (text?.utf8.count ?? 0) + results.reduce(0) { $0 + $1.byteCount } + board.reduce(0) { $0 + $1.blob.byteCount }
    }
}

/// One picture for a board, with what the board keeps about it.
public struct BoardImage: Sendable, Hashable {
    public var blob: FileBlob
    public var caption: String?
    /// Where it came from, kept only when it is an http or https address.
    public var sourceURL: String?
    /// The id of the save it was copied from.
    public var from: String?
    public var width: Double?
    public var height: Double?

    public init(blob: FileBlob, caption: String? = nil, sourceURL: String? = nil, from: String? = nil, width: Double? = nil, height: Double? = nil) {
        self.blob = blob
        self.caption = caption
        self.sourceURL = sourceURL
        self.from = from
        self.width = width
        self.height = height
    }
}

/// Reads and writes the library folder exactly as docs/spec.md, section 1 describes.
///
/// ```
/// CreativeVault/
///   library.json
///   spaces/<space>/space.json
///   spaces/<space>/<date>-<slug>-<id>/save.json (+ preview, screenshot, code/, fonts/)
///   .creativevault/            cache, safe to delete
/// ```
/// The folder is always the truth. Nothing is kept only in memory.
public final class LibraryStore: @unchecked Sendable {
    public typealias Trasher = @Sendable (URL) throws -> URL?

    public let root: URL
    let trasher: Trasher
    let fm = FileManager.default

    public var spacesURL: URL { root.appendingPathComponent("spaces", isDirectory: true) }
    public var manifestURL: URL { root.appendingPathComponent("library.json") }
    public var cacheURL: URL { root.appendingPathComponent(".creativevault", isDirectory: true) }

    /// Moves a file or folder to the macOS Trash and returns where it went.
    public static let systemTrash: Trasher = { url in
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        return resulting as URL?
    }

    public init(root: URL, trasher: @escaping Trasher = LibraryStore.systemTrash) {
        self.root = root.standardizedFileURL
        self.trasher = trasher
    }

    // MARK: Library

    public var exists: Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: root.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Creates `library.json`, `spaces/` and `.creativevault/` when missing. Removes nothing
    /// but staging folders older than a day.
    public func prepare() throws {
        try fm.createDirectory(at: spacesURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: manifestURL.path) {
            try JSONFiles.write(LibraryManifest(), to: manifestURL)
        }
        removeStaleStaging()
    }

    public func loadManifest() -> LibraryManifest {
        (try? JSONFiles.read(LibraryManifest.self, from: manifestURL)) ?? LibraryManifest()
    }

    public func saveManifest(_ manifest: LibraryManifest) throws {
        try JSONFiles.write(manifest, to: manifestURL)
    }

    // MARK: Reading

    /// Reads every space and save. Folders that can't be read are listed in `problems`.
    public func load() -> LibrarySnapshot {
        var spaces: [Space] = []
        var items: [SavedItem] = []
        var problems: [LibraryProblem] = []
        var pending: [PendingSave] = []

        // A `spaces` folder that is a link, or leads out of the library, is not read.
        let spaceFolders = isRealFolder(spacesURL, inside: root) ? directories(in: spacesURL) : []
        for (index, spaceURL) in spaceFolders.enumerated() {
            let folder = spaceURL.lastPathComponent
            let info = readSpaceInfo(at: spaceURL) ?? SpaceInfo(
                name: SpaceFolder(name: folder, saveCount: 0).displayName,
                colour: SpaceColour.allCases[index % SpaceColour.allCases.count],
                created: creationDate(of: spaceURL)
            )
            var count = 0
            var folders: [SpaceFolder] = []
            for child in directories(in: spaceURL) {
                if isSaveFolder(child) {
                    if let item = readItem(at: child, space: folder, subfolder: nil, problems: &problems) {
                        items.append(item)
                        count += 1
                    }
                } else if isPendingSave(child) {
                    pending.append(PendingSave(folderURL: child, spaceFolder: folder, fallbackDate: creationDate(of: child)))
                } else {
                    var inner = 0
                    for grandchild in directories(in: child) {
                        if isSaveFolder(grandchild) {
                            if let item = readItem(at: grandchild, space: folder, subfolder: child.lastPathComponent, problems: &problems) {
                                items.append(item)
                                inner += 1
                            }
                        } else if isPendingSave(grandchild) {
                            pending.append(PendingSave(folderURL: grandchild, spaceFolder: folder, subfolder: child.lastPathComponent, fallbackDate: creationDate(of: grandchild)))
                        }
                    }
                    folders.append(SpaceFolder(name: child.lastPathComponent, saveCount: inner))
                    count += inner
                }
            }
            spaces.append(Space(folder: folder, info: info, url: spaceURL, saveCount: count, folders: folders.sorted { $0.name < $1.name }))
        }

        spaces.sort { lhs, rhs in
            if lhs.info.pinned != rhs.info.pinned { return lhs.info.pinned }
            if lhs.info.created != rhs.info.created { return lhs.info.created < rhs.info.created }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        items.sort { $0.createdAt > $1.createdAt }
        for save in pending { try? fm.startDownloadingUbiquitousItem(at: save.folderURL.appendingPathComponent("save.json")) }
        return LibrarySnapshot(spaces: spaces, items: items, problems: problems, pending: pending)
    }

    /// True only for a real space folder: not a symbolic link, and inside `spaces/` once every
    /// link on the way is resolved. A shared or synced library can never send saves elsewhere.
    public func spaceExists(_ folder: String) -> Bool {
        guard FolderNames.isSafeComponent(folder), isRealFolder(spacesURL, inside: root) else { return false }
        return isRealFolder(spacesURL.appendingPathComponent(folder, isDirectory: true), inside: spacesURL)
    }

    /// A folder that is not a symbolic link and, resolved, sits inside `base` (also resolved).
    func isRealFolder(_ url: URL, inside base: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]),
              values.isSymbolicLink != true, values.isDirectory == true else { return false }
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let basePath = base.resolvingSymlinksInPath().standardizedFileURL.path
        return path.hasPrefix(basePath.hasSuffix("/") ? basePath : basePath + "/")
    }

    /// The save with this id in a space, at its top level or one folder down.
    /// Folder names end in the id, so only folders whose name holds it are opened.
    public func existingSave(id: String, inSpace folder: String) -> SavedItem? {
        let key = FolderNames.slug(id, maxLength: 32).uppercased()
        guard !key.isEmpty, spaceExists(folder) else { return nil }
        let space = spacesURL.appendingPathComponent(folder, isDirectory: true)
        var candidates: [(url: URL, subfolder: String?)] = []
        for child in directories(in: space) {
            if isSaveFolder(child) {
                candidates.append((child, nil))
            } else {
                candidates += directories(in: child).map { ($0, child.lastPathComponent) }
            }
        }
        for candidate in candidates where candidate.url.lastPathComponent.uppercased().contains(key) {
            if let save = try? JSONFiles.read(Save.self, from: candidate.url.appendingPathComponent("save.json")), save.id == id {
                return SavedItem(save: save, folderURL: candidate.url, spaceFolder: folder, subfolder: candidate.subfolder)
            }
        }
        return nil
    }

    /// Reads a text file, at most `limit` bytes. Used for code and the search index.
    public func readText(_ url: URL?, limit: Int = 512 * 1024) -> String? {
        guard let url, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Total size of the library folder on disk, in bytes.
    public func diskUsage() -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return total
    }

    // MARK: Spaces

    @discardableResult
    /// A space name the app and the extension both take: trimmed, 1 to 100 characters, no
    /// control characters. Nil when it can't be used.
    public static func validSpaceName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.unicodeScalars.count <= 100,
              !trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else { return nil }
        return trimmed
    }

    public func createSpace(name: String, colour: SpaceColour? = nil, now: Date = Date()) throws -> Space {
        guard let trimmed = Self.validSpaceName(name) else { throw LibraryError.invalidName(name) }
        try prepare()
        let snapshot = load()
        if snapshot.spaces.contains(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) {
            throw LibraryError.spaceExists(trimmed)
        }
        let existing = Set(directories(in: spacesURL).map(\.lastPathComponent))
        let folder = FolderNames.spaceFolder(for: trimmed, existing: existing)
        let url = spacesURL.appendingPathComponent(folder, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        let info = SpaceInfo(name: trimmed, colour: colour ?? SpaceColour.next(after: snapshot.spaces.map(\.colour)), created: now)
        try JSONFiles.write(info, to: url.appendingPathComponent("space.json"))
        return Space(folder: folder, info: info, url: url)
    }

    /// Rewrites `space.json`. The folder keeps its name so saves keep their `space` value.
    public func updateSpace(_ folder: String, info: SpaceInfo) throws {
        guard spaceExists(folder) else { throw LibraryError.spaceNotFound(folder) }
        try JSONFiles.write(info, to: spacesURL.appendingPathComponent(folder).appendingPathComponent("space.json"))
    }

    /// Moves a whole space to the Trash.
    @discardableResult
    public func trashSpace(_ folder: String) throws -> URL? {
        guard spaceExists(folder) else { throw LibraryError.spaceNotFound(folder) }
        return try trasher(spacesURL.appendingPathComponent(folder))
    }

    // MARK: Writing saves

    /// Writes a new save. Files are staged in `.creativevault/tmp` and moved into place in one step,
    /// so the folder watcher never sees a half written save.
    @discardableResult
    public func write(_ save: Save, files: SaveFilesPayload = SaveFilesPayload(), subfolder: String? = nil) throws -> SavedItem {
        try save.validate()
        guard spaceExists(save.space) else { throw LibraryError.spaceNotFound(save.space) }
        if let subfolder, !FolderNames.isSafeComponent(subfolder) { throw LibraryError.invalidName(subfolder) }

        if save.kind == .prompt || save.kind == .code {
            // A prompt or code save is its text: without it nothing is kept.
            guard let text = files.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw LibraryError.missingText }
            if TextFiles.tooLong(TextFiles.normaliseLineEnds(text), for: save.kind) {
                throw LibraryError.textTooLong(name: save.displayTitle, limitMB: TextFiles.limit(for: save.kind) / 1_000_000)
            }
        }

        var save = save
        // File paths are the store's to set, from what it writes below. Whatever the caller put
        // in `files`, `source.favicon`, `motion.video` or `board.items[].file` is dropped.
        save.files = nil
        save.source.favicon = nil
        save.motion?.video = nil
        let staging = makeStaging()
        defer { staging.cleanUp() }
        do {
            try fm.createDirectory(at: staging.folder, withIntermediateDirectories: true)
            var written = Save.Files()
            if let preview = files.preview {
                let name = "preview.\(safeExtension(preview.fileExtension, fallback: "webp"))"
                try preview.write(to: staging.folder.appendingPathComponent(name))
                written.preview = name
            }
            if let screenshot = files.screenshot {
                let name = "screenshot.\(safeExtension(screenshot.fileExtension, fallback: "png"))"
                try screenshot.write(to: staging.folder.appendingPathComponent(name))
                written.screenshot = name
            }
            if let image = files.image {
                let name = "image.\(safeExtension(image.fileExtension, fallback: "png"))"
                try image.write(to: staging.folder.appendingPathComponent(name))
                written.image = name
            }
            if files.html != nil || files.css != nil {
                try fm.createDirectory(at: staging.folder.appendingPathComponent("code"), withIntermediateDirectories: true)
            }
            if let html = files.html {
                try Data(html.utf8).write(to: staging.folder.appendingPathComponent("code/index.html"))
                written.html = "code/index.html"
            }
            if let css = files.css {
                try Data(css.utf8).write(to: staging.folder.appendingPathComponent("code/styles.css"))
                written.css = "code/styles.css"
            }
            if let video = files.video {
                let name = "motion.\(safeExtension(video.fileExtension, fallback: "mp4"))"
                try video.write(to: staging.folder.appendingPathComponent(name))
                written.video = name
                if save.motion != nil { save.motion?.video = name }
            }
            if let favicon = files.favicon {
                let name = "favicon.\(safeExtension(favicon.fileExtension, fallback: "png"))"
                try favicon.write(to: staging.folder.appendingPathComponent(name))
                save.source.favicon = name
            }
            if !files.fonts.isEmpty {
                try fm.createDirectory(at: staging.folder.appendingPathComponent("fonts"), withIntermediateDirectories: true)
                var paths: [String] = []
                for (name, blob) in files.fonts.sorted(by: { $0.key < $1.key }) where FolderNames.isSafeComponent(name) {
                    try blob.write(to: staging.folder.appendingPathComponent("fonts").appendingPathComponent(name))
                    paths.append("fonts/\(name)")
                }
                written.fonts = paths.isEmpty ? nil : paths
            }
            try writeKindFiles(&save, written: &written, files: files, in: staging.folder)
            save.files = written.isEmpty ? nil : written
            try writeSaveJSON(save, in: staging.folder)

            var parent = spacesURL.appendingPathComponent(save.space, isDirectory: true)
            guard spaceExists(save.space) else { throw LibraryError.spaceNotFound(save.space) }
            if let subfolder {
                let space = parent
                parent = parent.appendingPathComponent(subfolder, isDirectory: true)
                if !fm.fileExists(atPath: parent.path) {
                    try fm.createDirectory(at: parent, withIntermediateDirectories: false)
                }
                guard isRealFolder(parent, inside: space) else { throw LibraryError.invalidName(subfolder) }
            }
            let destination = uniqueURL(in: parent, name: FolderNames.saveFolder(title: save.displayTitle, id: save.id, date: save.createdAt))
            try fm.moveItem(at: staging.folder, to: destination)
            return SavedItem(save: save, folderURL: destination, spaceFolder: save.space, subfolder: subfolder)
        } catch let error as LibraryError {
            throw error
        } catch let error where DiskSpace.isOutOfSpace(error) {
            throw LibraryError.diskFull(needed: Int64(files.byteCount), free: DiskSpace.of(root)?.free ?? 0)
        } catch {
            throw LibraryError.writeFailed(error.localizedDescription)
        }
    }

    /// Rewrites `save.json` of an existing save (star, title, note).
    @discardableResult
    public func update(_ item: SavedItem, with save: Save) throws -> SavedItem {
        var save = save
        save.space = item.spaceFolder
        try save.validate()
        try writeSaveJSON(save, in: item.folderURL)
        var updated = item
        updated.save = save
        return updated
    }

    /// Moves a save folder to another space, or into one of its folders (`subfolder`, which
    /// must already exist), and updates its `space`. Already there: nothing changes.
    @discardableResult
    public func move(_ item: SavedItem, toSpace folder: String, subfolder: String? = nil) throws -> SavedItem {
        guard spaceExists(folder) else { throw LibraryError.spaceNotFound(folder) }
        if folder == item.spaceFolder && item.subfolder == subfolder { return item }
        let space = spacesURL.appendingPathComponent(folder, isDirectory: true)
        var parent = space
        if let subfolder {
            guard FolderNames.isSafeComponent(subfolder) else { throw LibraryError.invalidName(subfolder) }
            parent = space.appendingPathComponent(subfolder, isDirectory: true)
            guard isRealFolder(parent, inside: space) else { throw LibraryError.notFound(subfolder) }
        }
        let destination = uniqueURL(in: parent, name: item.folderURL.lastPathComponent)
        try fm.moveItem(at: item.folderURL, to: destination)
        var save = item.save
        save.space = folder
        try writeSaveJSON(save, in: destination)
        return SavedItem(save: save, folderURL: destination, spaceFolder: folder, subfolder: subfolder)
    }

    // MARK: Folders inside spaces

    /// Makes a folder inside a space. Its folder name is a slug of `name` ("Dark heroes" is
    /// dark-heroes), unique among the space's folders and saves. Returns that folder name.
    @discardableResult
    public func createFolder(named name: String, inSpace space: String) throws -> String {
        guard spaceExists(space) else { throw LibraryError.spaceNotFound(space) }
        let slug = try folderSlug(name)
        let spaceURL = spacesURL.appendingPathComponent(space, isDirectory: true)
        guard !fm.fileExists(atPath: spaceURL.appendingPathComponent(slug).path) else {
            throw LibraryError.folderExists(name.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        try fm.createDirectory(at: spaceURL.appendingPathComponent(slug, isDirectory: true), withIntermediateDirectories: false)
        return slug
    }

    /// Renames a folder of a space, keeping every save inside it. Returns the new folder name.
    @discardableResult
    public func renameFolder(_ folder: String, inSpace space: String, to name: String) throws -> String {
        let url = try folderURL(folder, inSpace: space)
        let slug = try folderSlug(name)
        if slug == folder { return folder }
        let destination = url.deletingLastPathComponent().appendingPathComponent(slug, isDirectory: true)
        guard !fm.fileExists(atPath: destination.path) else {
            throw LibraryError.folderExists(name.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        try fm.moveItem(at: url, to: destination)
        return slug
    }

    /// Moves a folder of a space, with its saves, to the macOS Trash.
    @discardableResult
    public func trashFolder(_ folder: String, inSpace space: String) throws -> URL? {
        try trasher(try folderURL(folder, inSpace: space))
    }

    private func folderSlug(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = FolderNames.slug(trimmed)
        guard !trimmed.isEmpty, !slug.isEmpty, FolderNames.isSafeComponent(slug) else { throw LibraryError.invalidName(name) }
        return slug
    }

    private func folderURL(_ folder: String, inSpace space: String) throws -> URL {
        guard spaceExists(space) else { throw LibraryError.spaceNotFound(space) }
        guard FolderNames.isSafeComponent(folder) else { throw LibraryError.invalidName(folder) }
        let spaceURL = spacesURL.appendingPathComponent(space, isDirectory: true)
        let url = spaceURL.appendingPathComponent(folder, isDirectory: true)
        guard isRealFolder(url, inside: spaceURL), !fm.fileExists(atPath: url.appendingPathComponent("save.json").path) else {
            throw LibraryError.notFound(folder)
        }
        return url
    }

    /// Puts a save folder back from the Trash where it was, for Undo. When something already
    /// sits at that place, it comes back next to it under a unique name. Only places inside
    /// this library's spaces are accepted.
    @discardableResult
    public func restore(trashed: URL, to original: URL) throws -> URL {
        let spaces = spacesURL.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let parent = original.standardizedFileURL.deletingLastPathComponent()
        guard (parent.resolvingSymlinksInPath().standardizedFileURL.path + "/").hasPrefix(spaces), fm.fileExists(atPath: trashed.path) else {
            throw LibraryError.notFound(original.lastPathComponent)
        }
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let destination = fm.fileExists(atPath: original.path) ? uniqueURL(in: parent, name: original.lastPathComponent) : original.standardizedFileURL
        try fm.moveItem(at: trashed, to: destination)
        return destination
    }

    /// Copies a save with a new id and " copy" added to its title. The copy is staged with its
    /// new save.json and moved into place last, so a failure never leaves a second folder
    /// with the original id.
    @discardableResult
    public func duplicate(_ item: SavedItem, now: Date = Date()) throws -> SavedItem {
        var save = item.save
        save.id = ULID.make(date: now)
        save.title = String((save.displayTitle + " copy").prefix(200))
        save.createdAt = now
        let staging = makeStaging()
        defer { staging.cleanUp() }
        do {
            try fm.createDirectory(at: staging.folder.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: item.folderURL, to: staging.folder)
            try writeSaveJSON(save, in: staging.folder)
            let parent = item.folderURL.deletingLastPathComponent()
            let destination = uniqueURL(in: parent, name: FolderNames.saveFolder(title: save.title, id: save.id, date: now))
            try fm.moveItem(at: staging.folder, to: destination)
            return SavedItem(save: save, folderURL: destination, spaceFolder: item.spaceFolder, subfolder: item.subfolder)
        } catch {
            throw LibraryError.writeFailed(error.localizedDescription)
        }
    }

    /// Moves a save folder to the macOS Trash. Returns where it went.
    @discardableResult
    public func trash(_ item: SavedItem) throws -> URL? {
        try trasher(item.folderURL)
    }

    /// Moves every save to the Trash. Spaces stay. Returns how many saves moved.
    @discardableResult
    public func trashAllSaves() throws -> Int {
        let items = load().items
        for item in items { _ = try trasher(item.folderURL) }
        return items.count
    }

    // MARK: Importing files

    public enum ImportKind: Sendable {
        case image, icon, font, video
        /// `.md`, `.markdown` and `.txt`: a prompt.
        case text
        /// A file of code: a code save.
        case code

        /// The code files imported as code saves. Not `svg` (an icon), nor `plist`, `sqlite` or
        /// any other alias that is not a file of text.
        public static let codeExtensions: Set<String> = [
            "html", "htm", "xml", "css", "scss", "sass", "less", "js", "mjs", "cjs", "jsx", "ts", "mts", "cts", "tsx", "json",
            "jsonc", "swift", "py", "rb", "go", "rs", "java", "kt", "kts", "c", "h", "cpp", "cc", "hpp", "cs", "php", "sh",
            "bash", "zsh", "sql", "yaml", "yml", "graphql", "gql", "glsl", "frag", "vert", "wgsl", "vue", "svelte", "dart",
        ]

        public static func of(_ url: URL) -> ImportKind? {
            let ext = url.pathExtension.lowercased()
            switch ext {
            case "png", "jpg", "jpeg", "gif", "webp", "heic", "tif", "tiff", "avif": return .image
            case "svg": return .icon
            case "ttf", "otf", "woff", "woff2": return .font
            case "mp4", "mov", "m4v", "webm": return .video
            case "md", "markdown", "txt": return .text
            default: return codeExtensions.contains(ext) ? .code : nil
            }
        }
    }

    /// Largest file that can be imported.
    public static let maxImportBytes = 500 * 1024 * 1024

    /// Turns dropped files into saves (Drop files, Import files). Pictures, fonts and videos
    /// are copied, never read into memory. Text and code files become prompts and code saves;
    /// a folder with a `SKILL.md` gives that skill. Unknown types and files that cannot be read
    /// are skipped; a file over `maxImportBytes` throws `fileTooBig`, a text over its kind's
    /// limit `textTooLong`. Only the file name is kept, never its path.
    public func importFiles(_ urls: [URL], into space: String, now: Date = Date()) throws -> (saved: [SavedItem], skipped: [URL]) {
        var saved: [SavedItem] = []
        var skipped: [URL] = []
        for (offset, original) in urls.enumerated() {
            let url = Self.skillFile(in: original) ?? original
            guard let kind = ImportKind.of(url), fm.isReadableFile(atPath: url.path) else {
                skipped.append(original)
                continue
            }
            let created = now.addingTimeInterval(Double(offset) / 1000)
            if kind == .text || kind == .code {
                guard let item = try importText(url, kind: kind, into: space, created: created) else {
                    skipped.append(original)
                    continue
                }
                saved.append(item)
                continue
            }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= Self.maxImportBytes else { throw LibraryError.fileTooBig(url.lastPathComponent) }
            let data = FileBlob(copying: url, fileExtension: url.pathExtension.lowercased())
            let title = Self.title(fromFileName: url.deletingPathExtension().lastPathComponent)
            var save = Save(
                id: ULID.make(date: created),
                kind: .image,
                title: title,
                source: Save.Source(url: Self.localSourceURL(fileName: url.lastPathComponent), domain: Self.localDomain),
                space: space,
                createdAt: created
            )
            var files = SaveFilesPayload()
            switch kind {
            case .image, .icon:
                save.kind = kind == .icon ? .icon : .image
                files.screenshot = data
                files.preview = data
            case .font:
                save.kind = .font
                save.fonts = [Save.FontInfo(family: title)]
                files.fonts = [url.lastPathComponent: data]
            case .video:
                save.kind = .motion
                save.motion = Save.Motion()
                files.video = data
            case .text, .code:
                continue
            }
            saved.append(try write(save, files: files))
        }
        return (saved, skipped)
    }

    /// Domain shown for files that came from this Mac instead of a website.
    public static let localDomain = "This Mac"

    /// `file:` plus the file name only, so no folder or user name ends up in the save
    /// (and from there in Copy for AI).
    public static func localSourceURL(fileName: String) -> String {
        "file:" + (fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? "file")
    }

    static func title(fromFileName name: String) -> String {
        let spaced = name.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        let words = spaced.split(separator: " ")
        guard let first = words.first else { return "Untitled" }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst().map(String.init)).joined(separator: " ")
    }

    // MARK: Helpers

    /// Where a save is put together before it is moved into place in one step.
    struct Staging {
        /// Not created yet.
        let folder: URL
        /// A temporary folder of our own around it, removed afterwards.
        let container: URL?

        func cleanUp() {
            try? FileManager.default.removeItem(at: container ?? folder)
        }
    }

    /// Stages on the library's volume but outside the library, so iCloud never uploads a half
    /// written save. Falls back to `.creativevault/tmp` when the volume has no such folder.
    func makeStaging() -> Staging {
        if let container = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: root, create: true) {
            return Staging(folder: container.appendingPathComponent(UUID().uuidString, isDirectory: true), container: container)
        }
        // The fallback only when `.creativevault/tmp` is a real folder of this library.
        try? fm.createDirectory(at: stagingFallbackURL, withIntermediateDirectories: true)
        if isRealFolder(cacheURL, inside: root), isRealFolder(stagingFallbackURL, inside: cacheURL) {
            return Staging(folder: stagingFallbackURL.appendingPathComponent(UUID().uuidString, isDirectory: true), container: nil)
        }
        let container = fm.temporaryDirectory.appendingPathComponent("CreativeVault-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: container, withIntermediateDirectories: true)
        return Staging(folder: container.appendingPathComponent(UUID().uuidString, isDirectory: true), container: container)
    }

    var stagingFallbackURL: URL { cacheURL.appendingPathComponent("tmp", isDirectory: true) }

    /// Removes staging folders a crash or a killed host left in the library, once they are a day
    /// old. Only when `.creativevault` and `tmp` are real folders of this library (never links),
    /// and only real folders named by a UUID, which is all `makeStaging` ever creates.
    private func removeStaleStaging(now: Date = Date()) {
        guard isRealFolder(cacheURL, inside: root), isRealFolder(stagingFallbackURL, inside: cacheURL) else { return }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isSymbolicLinkKey, .isDirectoryKey]
        for url in (try? fm.contentsOfDirectory(at: stagingFallbackURL, includingPropertiesForKeys: Array(keys))) ?? [] {
            guard UUID(uuidString: url.lastPathComponent) != nil,
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isSymbolicLink != true, values.isDirectory == true else { continue }
            let modified = values.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(modified) > 24 * 3600 { try? fm.removeItem(at: url) }
        }
    }

    func writeSaveJSON(_ save: Save, in folder: URL) throws {
        try JSONFiles.write(save, to: folder.appendingPathComponent("save.json"))
    }

    private func readSpaceInfo(at url: URL) -> SpaceInfo? {
        try? JSONFiles.read(SpaceInfo.self, from: url.appendingPathComponent("space.json"))
    }

    private func readItem(at url: URL, space: String, subfolder: String?, problems: inout [LibraryProblem]) -> SavedItem? {
        do {
            let save = try JSONFiles.read(Save.self, from: url.appendingPathComponent("save.json"))
            return SavedItem(save: save, folderURL: url, spaceFolder: space, subfolder: subfolder)
        } catch {
            problems.append(LibraryProblem(url: url, reason: String(describing: error)))
            return nil
        }
    }

    private func isSaveFolder(_ url: URL) -> Bool {
        fm.fileExists(atPath: url.appendingPathComponent("save.json").path)
    }

    /// A save folder whose save.json has not arrived yet: iCloud delivers a new save's files in
    /// any order, and shows a file it has not downloaded as `.save.json.icloud`.
    func isPendingSave(_ url: URL) -> Bool {
        fm.fileExists(atPath: url.appendingPathComponent(".save.json.icloud").path)
            || url.lastPathComponent.range(of: #"^\d{4}-\d{2}-\d{2}-.+-[0-9A-Za-z]{10,26}(-\d+)?$"#, options: .regularExpression) != nil
    }

    /// Visible sub folders, sorted by name. Symbolic links are refused, so a synced or shared
    /// folder cannot point the app outside the library.
    private func directories(in url: URL) -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return [] }
        return children
            .filter {
                let values = try? $0.resourceValues(forKeys: keys)
                return values?.isDirectory == true && values?.isSymbolicLink != true
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func creationDate(of url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date(timeIntervalSince1970: 0)
    }

    func uniqueURL(in parent: URL, name: String) -> URL {
        var candidate = parent.appendingPathComponent(name, isDirectory: true)
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(name)-\(n)", isDirectory: true)
            n += 1
        }
        return candidate
    }

    func safeExtension(_ ext: String, fallback: String) -> String {
        let cleaned = ext.lowercased().filter { $0.isLetter || $0.isNumber }
        return cleaned.isEmpty || cleaned.count > 5 ? fallback : cleaned
    }
}
