import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Error codes the host returns, as listed in `docs/messaging.md`.
public enum HostErrorCode: String, Sendable {
    /// No library chosen yet, or its folder is missing.
    case libraryMissing = "library_missing"
    case noSpace = "no_space"
    case tooBig = "too_big"
    case writeFailed = "write_failed"
    case trialEnded = "trial_ended"
    case badRequest = "bad_request"
}

/// What the host needs from the outside world. Resolved for every message,
/// so a library chosen in the app after the host started is picked up.
public struct HostEnvironment: Sendable {
    public var libraryURL: @Sendable () -> URL?
    public var licence: LicenceStore
    public var extensionStatusURL: URL
    public var origin: String?
    public var now: @Sendable () -> Date
    public var trasher: LibraryStore.Trasher
    /// Free bytes on the disk that holds a folder, nil when it cannot be read.
    public var freeSpace: @Sendable (URL) -> Int64?
    /// Opens one of the app's own links. Nothing by default, so a test never opens the app.
    public var openURL: @Sendable (URL) -> Bool
    /// Tells files not downloaded yet apart in a synced library.
    public var probe: any CloudFileProbe
    /// Where a library lives, worked out for the store made on each message.
    public var location: @Sendable (URL) -> LibraryLocation

    public init(
        libraryURL: @escaping @Sendable () -> URL?,
        licence: LicenceStore,
        extensionStatusURL: URL,
        origin: String? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        trasher: @escaping LibraryStore.Trasher = LibraryStore.systemTrash,
        freeSpace: @escaping @Sendable (URL) -> Int64? = { DiskSpace.of($0)?.free },
        openURL: @escaping @Sendable (URL) -> Bool = { _ in false },
        probe: any CloudFileProbe = SystemCloudFileProbe.shared,
        location: @escaping @Sendable (URL) -> LibraryLocation = { LibraryLocation.of($0) }
    ) {
        self.libraryURL = libraryURL
        self.licence = licence
        self.extensionStatusURL = extensionStatusURL
        self.origin = origin
        self.now = now
        self.trasher = trasher
        self.freeSpace = freeSpace
        self.openURL = openURL
        self.probe = probe
        self.location = location
    }

    /// The real environment: `CREATIVEVAULT_LIBRARY` if set, else the library chosen in the app.
    public static func live(origin: String?) -> HostEnvironment {
        HostEnvironment(
            libraryURL: {
                if let override = DevEnvironment.value("CREATIVEVAULT_LIBRARY") {
                    return URL(fileURLWithPath: override, isDirectory: true)
                }
                return AppConfigStore().load().libraryURL
            },
            licence: LicenceStore.live(),
            extensionStatusURL: AppPaths.extensionStatus(),
            origin: origin,
            openURL: { url in
                #if canImport(AppKit)
                NSWorkspace.shared.open(url)
                #else
                false
                #endif
            }
        )
    }
}

/// Handles one native messaging request and returns the JSON response.
///
/// - `{"type":"ping","shortcut":"⌃⇧C"}` → `{"ok":true,"version":"1","freeSavesLeft":N}` (`freeSavesLeft`
///   left out once licensed; `shortcut`, optional, is the picker shortcut set in Chrome, kept for the app:
///   no field keeps the known one, an empty one clears it)
/// - `{"type":"listSpaces"}` → `{"ok":true,"spaces":[{"name","folder","colour","count"}]}`
/// - `{"type":"createSpace","name"}` → `{"ok":true,"created":true,"space":{…}}`, or the space with the
///   same name (ignoring case) and `created` false
/// - `{"type":"open","url"}` → `{"ok":true}` for `creativevault://open`, `settings` or `save/<ULID>`
///   (`bad_request` for anything else, `write_failed` when macOS does not take the link)
/// - `{"type":"save","save":{…},"files":{"screenshot","preview","html","css"}}` → `{"ok":true,"id","path"}`
/// - errors → `{"ok":false,"error":{"code","message"}}`
public struct NativeHost: Sendable {
    public static let hostName = "com.designcheer.creativevault"
    public static let protocolVersion = "1"
    /// Largest save we accept once its files are decoded.
    public static let maxSaveBytes = 50 * 1024 * 1024

    public let environment: HostEnvironment
    public let maxSaveBytes: Int

    public init(environment: HostEnvironment, maxSaveBytes: Int = NativeHost.maxSaveBytes) {
        self.environment = environment
        self.maxSaveBytes = maxSaveBytes
    }

    public func handle(_ message: Data) -> Data {
        guard let object = try? JSONSerialization.jsonObject(with: message), let request = object as? [String: Any] else {
            return Self.error(.badRequest, "The message is not a JSON object.")
        }
        switch request["type"] as? String {
        case "ping": return ping(request)
        case "listSpaces": return listSpaces()
        case "createSpace": return createSpace(request)
        case "open": return open(request)
        case "save": return save(request)
        case let other?: return Self.error(.badRequest, "Unknown message type \(other).")
        case nil: return Self.error(.badRequest, "The message has no type.")
        }
    }

    // MARK: Requests

    private func ping(_ request: [String: Any]) -> Data {
        // No shortcut field (an older extension, the popup) keeps the one already known; an
        // empty one means none is set in Chrome, so the stored one goes; one over 32
        // characters or with a control character is ignored. Never an error.
        let known = ExtensionStatus.load(from: environment.extensionStatusURL)?.shortcut
        let shortcut: String?
        switch request["shortcut"] {
        case nil, is NSNull: shortcut = known
        case let text as String where text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty: shortcut = nil
        case let value: shortcut = Self.shortcut(value) ?? known
        }
        let status = ExtensionStatus(lastSeen: environment.now(), origin: environment.origin, shortcut: shortcut)
        try? JSONFiles.write(status, to: environment.extensionStatusURL)
        // The kinds this app writes from a save request. Boards, notes and books are made in the app.
        var reply: [String: Any] = ["ok": true, "version": Self.protocolVersion, "kinds": SaveKind.hostWritable.map(\.rawValue)]
        if let left = environment.licence.status.freeSavesLeft { reply["freeSavesLeft"] = left }
        return Self.json(reply)
    }

    private static let libraryMissingMessage = "No library folder yet, or it was moved. Open CreativeVault to choose where it lives."

    private func listSpaces() -> Data {
        guard let store = openLibrary() else {
            return Self.error(.libraryMissing, Self.libraryMissingMessage)
        }
        let spaces = store.load().spaces.map(Self.spaceObject)
        return Self.json(["ok": true, "spaces": spaces])
    }

    /// A shortcut as Chrome shows it ("⌃⇧C"): short, printable text, or nothing.
    static func shortcut(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              text.count <= 32, !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return nil }
        return text
    }

    /// Makes a space the way the app does: the same name rules, the next colour, never two
    /// spaces with the same name ignoring case (that space comes back with created false).
    private func createSpace(_ request: [String: Any]) -> Data {
        guard let raw = request["name"] as? String, let name = LibraryStore.validSpaceName(raw) else {
            return Self.error(.badRequest, "A space name is 1 to 100 characters, with no control characters.")
        }
        guard let store = openLibrary() else {
            return Self.error(.libraryMissing, Self.libraryMissingMessage)
        }
        if let same = Self.space(named: name, in: store) {
            return Self.json(["ok": true, "created": false, "space": Self.spaceObject(same)])
        }
        do {
            let space = try store.createSpace(name: name, now: environment.now())
            return Self.json(["ok": true, "created": true, "space": Self.spaceObject(space)])
        } catch LibraryError.spaceExists {
            // Made by the app in the meantime.
            if let same = Self.space(named: name, in: store) {
                return Self.json(["ok": true, "created": false, "space": Self.spaceObject(same)])
            }
            return Self.error(.writeFailed, "Couldn\u{2019}t create that space. Try again.")
        } catch {
            return Self.error(.writeFailed, "Couldn\u{2019}t create that space. Check that the library\u{2019}s drive is connected, then try again.")
        }
    }

    private static func space(named name: String, in store: LibraryStore) -> Space? {
        store.load().spaces.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    private static func spaceObject(_ space: Space) -> [String: Any] {
        ["name": space.name, "folder": space.folder, "colour": space.colour.rawValue, "count": space.saveCount]
    }

    /// Opens one of the app's own links, exactly as the app writes them, so the extension
    /// never needs Chrome's "Open CreativeVault?" prompt or an empty tab.
    private func open(_ request: [String: Any]) -> Data {
        guard let text = request["url"] as? String, let url = URL(string: text),
              let link = AppLink(url: url), link.url.absoluteString == text else {
            return Self.error(.badRequest, "Not a CreativeVault link.")
        }
        // creativevault://licence is the app's own, for the browser: never opened for Chrome.
        guard link.isOpenableFromChrome else {
            return Self.error(.badRequest, "Not a CreativeVault link.")
        }
        guard environment.openURL(link.url) else {
            // A valid link macOS did not take: write_failed (bad_request is only for a
            // malformed request). Either way the extension opens it through Chrome instead.
            return Self.error(.writeFailed, "CreativeVault couldn\u{2019}t open that link.")
        }
        return Self.json(["ok": true])
    }

    private func save(_ request: [String: Any]) -> Data {
        guard let saveObject = request["save"] as? [String: Any],
              let saveData = try? JSONSerialization.data(withJSONObject: saveObject) else {
            return Self.error(.badRequest, "The message has no save object.")
        }
        let save: Save
        do {
            save = try JSONDecoder().decode(Save.self, from: saveData)
            try save.validate()
        } catch SaveValidationError.missingSpace {
            return Self.error(.noSpace, "Pick a space to save to.")
        } catch {
            return Self.error(.badRequest, "The save does not match save.schema.json: \(error)")
        }
        if save.kind == .board {
            return Self.error(.badRequest, "Boards are made in the CreativeVault app.")
        }
        if save.kind == .note {
            return Self.error(.badRequest, "Notes are written in the CreativeVault app.")
        }
        if save.kind == .book {
            return Self.error(.badRequest, "Books are added in the CreativeVault app.")
        }

        guard let store = openLibrary() else {
            return Self.error(.libraryMissing, Self.libraryMissingMessage)
        }
        guard store.spaceExists(save.space) else {
            return Self.error(.noSpace, "The space \(save.space) is not in the library.")
        }

        if let files = request["files"], !(files is NSNull), !(files is [String: Any]) {
            return Self.error(.badRequest, "files must be an object.")
        }
        let payload: SaveFilesPayload
        do {
            payload = try Self.files(from: request["files"] as? [String: Any] ?? [:])
        } catch DataURL.DecodeError.tooBig(slot: DataURL.Slot.result.rawValue, _) {
            // save-kinds.md 6.1 fixes this one string.
            return Self.error(.tooBig, "A result is over 20 MB.")
        } catch DataURL.DecodeError.tooBig(let slot, let limit) {
            return Self.error(.tooBig, "The \(slot) is over \(DataURL.sizeText(limit)).")
        } catch DataURL.DecodeError.tooMany(let slot, let limit) {
            return Self.error(.tooBig, "A save can carry at most \(limit) \(slot).")
        } catch {
            return Self.error(.badRequest, "A file in the save couldn\u{2019}t be read.")
        }
        if save.kind == .prompt || save.kind == .code {
            guard let text = payload.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return Self.error(.badRequest, "A prompt or code save needs its text.")
            }
            if TextFiles.tooLong(TextFiles.normaliseLineEnds(text), for: save.kind) {
                return Self.error(.tooBig, save.kind == .code ? "The code is over 2 MB." : "The prompt is over 1 MB.")
            }
        }
        guard payload.byteCount <= maxSaveBytes else {
            return Self.error(.tooBig, Self.tooLargeAdvice(bytes: payload.byteCount))
        }

        do {
            // `id` is an idempotency key: a retry of a save that was already written gets the
            // existing path, with nothing written or counted. Checked under the licence lock,
            // before the trial, so a retry never ends in trial_ended.
            // The room check sits inside the write, after the retry check, so a retry of a save
            // that is already there still gets `ok` on a full disk. Nothing is counted when it fails.
            let item = try environment.licence.performSave(
                existing: { store.existingSave(id: save.id, inSpace: save.space) },
                undo: { _ = try? store.trash($0) },
                {
                    try ensureRoom(for: Int64(payload.byteCount), in: store.root)
                    return try store.write(save, files: payload)
                }
            )
            return Self.json(["ok": true, "id": item.save.id, "path": item.libraryPath])
        } catch LicenceError.trialEnded {
            return Self.error(.trialEnded, "You've used your \(Licence.freeSaves) free saves. Unlock CreativeVault to keep saving.")
        } catch let error as LibraryError {
            if case .spaceNotFound = error { return Self.error(.noSpace, error.localizedDescription) }
            return Self.error(.writeFailed, error.localizedDescription)
        } catch {
            return Self.error(.writeFailed, error.localizedDescription)
        }
    }

    /// Advice for a save over `maxSaveBytes`, worded as what to do next.
    static func tooLargeAdvice(bytes: Int) -> String {
        let megabytes = max(1, Int((Double(bytes) / 1_000_000).rounded()))
        return "This part is very large (\(megabytes) MB). Pick a smaller part or save the page in pieces."
    }

    /// A save needs its own size plus `DiskSpace.saveMargin` free on the library's disk. The
    /// library itself has no limit. When the free space cannot be read, the write goes ahead.
    private func ensureRoom(for bytes: Int64, in folder: URL) throws {
        guard let free = environment.freeSpace(folder) else { return }
        guard free >= bytes + DiskSpace.saveMargin else {
            throw LibraryError.diskFull(needed: bytes, free: max(0, free))
        }
    }

    private func openLibrary() -> LibraryStore? {
        guard let url = environment.libraryURL() else { return nil }
        let store = LibraryStore(root: url, trasher: environment.trasher, probe: environment.probe, location: environment.location(url))
        guard store.exists else { return nil }
        try? store.prepare()
        return store
    }

    // MARK: Files

    /// Reads `files`. Each data URL is decoded for its own slot (`DataURL.Slot`), `html` and
    /// `css` must be text within `DataURL.maxTextBytes`. A value of the wrong kind is an error,
    /// never skipped.
    static func files(from object: [String: Any]) throws -> SaveFilesPayload {
        func value(_ key: String) -> Any? {
            guard let value = object[key], !(value is NSNull) else { return nil }
            return value
        }
        func file(_ slot: DataURL.Slot) throws -> FileBlob? {
            guard let raw = value(slot.rawValue) else { return nil }
            guard let string = raw as? String else { throw DataURL.DecodeError.notADataURL }
            return try DataURL.decode(string, as: slot).blob
        }
        func text(_ key: String) throws -> String? {
            guard let raw = value(key) else { return nil }
            guard let string = raw as? String else { throw DataURL.DecodeError.notText(key) }
            guard string.utf8.count <= DataURL.maxTextBytes else { throw DataURL.DecodeError.tooBig(slot: key, limit: DataURL.maxTextBytes) }
            return string
        }
        var payload = SaveFilesPayload()
        payload.screenshot = try file(.screenshot)
        payload.preview = try file(.preview)
        payload.video = try file(.video)
        payload.favicon = try file(.favicon)
        payload.image = try file(.image)
        payload.html = try text("html")
        payload.css = try text("css")
        payload.fonts = try fonts(value("fonts"))
        // The text of a prompt or code save: a string, never a data URL. Its limit depends on
        // the kind, so `save` checks it.
        if let raw = value("text") {
            guard let string = raw as? String else { throw DataURL.DecodeError.notText("text") }
            payload.text = string
        }
        payload.results = try results(value("results"))
        return payload
    }

    /// Reads `files.results`: a list of at most 12 image data URLs, each up to 20 MB.
    static func results(_ raw: Any?) throws -> [FileBlob] {
        guard let raw else { return [] }
        guard let list = raw as? [Any] else { throw DataURL.DecodeError.notADataURL }
        guard list.count <= Save.Limits.results else { throw DataURL.DecodeError.tooMany(slot: "results", limit: Save.Limits.results) }
        return try list.map { entry in
            guard let string = entry as? String else { throw DataURL.DecodeError.notADataURL }
            return try DataURL.decode(string, as: .result).blob
        }
    }

    /// Reads `files.fonts`: a list of at most `DataURL.maxFonts` `{ name, data }` objects. Each
    /// name is a plain file name (`DataURL.isValidFontName`), unique in the save ignoring case
    /// and normalisation (the library usually sits on a disk that ignores both), and its data is
    /// a font of the type the name ends in, up to `DataURL.Slot.font.maxBytes`.
    static func fonts(_ raw: Any?) throws -> [String: FileBlob] {
        guard let raw else { return [:] }
        guard let list = raw as? [Any] else { throw DataURL.DecodeError.badFontList }
        guard list.count <= DataURL.maxFonts else { throw DataURL.DecodeError.tooMany(slot: "fonts", limit: DataURL.maxFonts) }
        var fonts: [String: FileBlob] = [:]
        var seen = Set<String>()
        for entry in list {
            guard let object = entry as? [String: Any], let name = object["name"] as? String, let data = object["data"] as? String else {
                throw DataURL.DecodeError.badFontList
            }
            guard DataURL.isValidFontName(name), let type = DataURL.fontType(forName: name),
                  seen.insert(name.precomposedStringWithCanonicalMapping.lowercased()).inserted else {
                throw DataURL.DecodeError.badFontName(name)
            }
            let decoded = try DataURL.decode(data, as: .font)
            guard decoded.mimeType == type else { throw DataURL.DecodeError.wrongType(slot: name, mimeType: decoded.mimeType) }
            fonts[name] = decoded.blob
        }
        return fonts
    }

    // MARK: JSON

    static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{\"ok\":false}".utf8)
    }

    public static func error(_ code: HostErrorCode, _ message: String) -> Data {
        json(["ok": false, "error": ["code": code.rawValue, "message": message]])
    }
}

/// `data:image/png;base64,…` URLs as sent by the extension. Read strictly: each file slot
/// accepts only its own types, up to its own size, and the bytes must start like that type.
public enum DataURL {
    public struct Decoded {
        public var mimeType: String
        public var data: Data
        public var blob: FileBlob { FileBlob(data: data, fileExtension: DataURL.fileExtension(for: mimeType)) }
    }

    public enum DecodeError: Error, Equatable, CustomStringConvertible {
        case notADataURL
        case badBase64
        case badPercentEncoding
        case notText(String)
        case wrongType(slot: String, mimeType: String)
        case contentMismatch(slot: String, mimeType: String)
        case tooBig(slot: String, limit: Int)
        case tooMany(slot: String, limit: Int)
        case badFontList
        case badFontName(String)

        public var description: String {
            switch self {
            case .notADataURL: "not a data URL"
            case .badBase64: "the base64 data is not valid"
            case .badPercentEncoding: "the percent encoding is not valid"
            case .notText(let slot): "\(slot) must be text"
            case .wrongType(let slot, let mime): "\(slot) cannot be \(mime)"
            case .contentMismatch(let slot, let mime): "\(slot) is not a real \(mime) file"
            case .tooBig(let slot, let limit): "\(slot) is over \(DataURL.sizeText(limit))"
            case .tooMany(let slot, let limit): "more than \(limit) \(slot)"
            case .badFontList: "fonts must be a list of { name, data } objects"
            case .badFontName(let name): "\(name) is not a plain font file name, or is there twice"
            }
        }
    }

    /// The files a save can carry, with the types and sizes each one accepts. `font` is one
    /// entry of `files.fonts`.
    public enum Slot: String, CaseIterable, Sendable {
        case preview, screenshot, favicon, video, image, font
        /// One of a prompt's results: an image of the `image` types. Videos come later.
        case result

        public var allowedTypes: Set<String> {
            switch self {
            case .preview, .screenshot: ["image/webp", "image/png", "image/jpeg", "image/jpg"]
            case .favicon: ["image/png", "image/webp", "image/jpeg", "image/jpg", "image/gif", "image/x-icon", "image/vnd.microsoft.icon"]
            case .video: ["video/webm", "video/mp4", "video/quicktime"]
            case .image, .result: [
                "image/png", "image/jpeg", "image/jpg", "image/gif", "image/webp", "image/avif",
                "image/svg+xml", "image/x-icon", "image/vnd.microsoft.icon",
            ]
            case .font: ["font/woff2", "font/woff", "font/ttf", "font/otf"]
            }
        }

        public var maxBytes: Int {
            switch self {
            case .preview: 20_000_000
            case .screenshot: 40_000_000
            case .favicon: 512 * 1024
            case .video: 50_000_000
            case .image, .result: 20_000_000
            case .font: 5_000_000
            }
        }
    }

    /// Text files (`html`, `css`) accepted up to this size each.
    public static let maxTextBytes = 10_000_000

    /// Most font files one save can carry.
    public static let maxFonts = 10

    /// "20 MB" for whole megabytes (1 MB is 1 000 000 bytes, as in docs/messaging.md), else KB.
    public static func sizeText(_ bytes: Int) -> String {
        bytes >= 1_000_000 && bytes % 1_000_000 == 0 ? "\(bytes / 1_000_000) MB" : "\(bytes / 1024) KB"
    }

    /// The type a font file name asks for: `font/woff2`, `font/woff`, `font/ttf` or `font/otf`.
    public static func fontType(forName name: String) -> String? {
        switch (name as NSString).pathExtension.lowercased() {
        case "woff2": "font/woff2"
        case "woff": "font/woff"
        case "ttf": "font/ttf"
        case "otf": "font/otf"
        default: nil
        }
    }

    /// A plain font file name: at most 100 characters, no folder separators or control
    /// characters, not hidden, with a name before a font extension. Anything else could write
    /// outside the save folder or hide a file, so it is refused, never cleaned up.
    public static func isValidFontName(_ name: String) -> Bool {
        guard name.count <= 100, FolderNames.isSafeComponent(name), !name.contains("\\") else { return false }
        guard !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return false }
        guard fontType(forName: name) != nil else { return false }
        return !(name as NSString).deletingPathExtension.isEmpty
    }

    /// Decodes `string` for `slot`: the type must be one the slot accepts, the size within its
    /// limit (checked from the encoded length before anything is decoded) and the bytes must
    /// start with that type's signature.
    public static func decode(_ string: String, as slot: Slot) throws -> Decoded {
        let decoded = try decode(string, maxBytes: slot.maxBytes, slot: slot.rawValue)
        guard slot.allowedTypes.contains(decoded.mimeType) else {
            throw DecodeError.wrongType(slot: slot.rawValue, mimeType: decoded.mimeType)
        }
        guard hasSignature(decoded.data, of: decoded.mimeType) else {
            throw DecodeError.contentMismatch(slot: slot.rawValue, mimeType: decoded.mimeType)
        }
        return decoded
    }

    /// Parses any data URL. The scheme and the `base64` flag are case insensitive; base64 must
    /// be exact (no stray characters), and plain data is percent decoded to bytes.
    public static func decode(_ string: String, maxBytes: Int = .max, slot: String = "file") throws -> Decoded {
        let utf8 = string.utf8
        guard utf8.count >= 5, String(string.prefix(5)).lowercased() == "data:",
              let comma = utf8.firstIndex(of: UInt8(ascii: ",")) else { throw DecodeError.notADataURL }
        let header = String(string[string.index(string.startIndex, offsetBy: 5)..<comma])
        let body = string[string.index(after: comma)...]
        let parts = header.split(separator: ";", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let mime = parts.first.flatMap { $0.isEmpty ? nil : $0 } ?? "text/plain"
        guard mime.split(separator: "/").count == 2 else { throw DecodeError.notADataURL }
        let encodedLength = body.utf8.count

        if parts.dropFirst().contains("base64") {
            guard encodedLength / 4 * 3 - 2 <= maxBytes else { throw DecodeError.tooBig(slot: slot, limit: maxBytes) }
            guard let data = Data(base64Encoded: String(body)) else { throw DecodeError.badBase64 }
            guard data.count <= maxBytes else { throw DecodeError.tooBig(slot: slot, limit: maxBytes) }
            return Decoded(mimeType: mime, data: data)
        }
        // Each byte takes one to three characters (`%XX`).
        guard encodedLength / 3 <= maxBytes else { throw DecodeError.tooBig(slot: slot, limit: maxBytes) }
        let data = try percentDecoded(body.utf8)
        guard data.count <= maxBytes else { throw DecodeError.tooBig(slot: slot, limit: maxBytes) }
        return Decoded(mimeType: mime, data: data)
    }

    static func percentDecoded<C: Collection>(_ bytes: C) throws -> Data where C.Element == UInt8 {
        func hex(_ byte: UInt8) -> UInt8? {
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
            case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
            case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
            default: nil
            }
        }
        var out = Data()
        out.reserveCapacity(bytes.count)
        var index = bytes.startIndex
        while index != bytes.endIndex {
            let byte = bytes[index]
            if byte == UInt8(ascii: "%") {
                let first = bytes.index(after: index)
                guard first != bytes.endIndex else { throw DecodeError.badPercentEncoding }
                let second = bytes.index(after: first)
                guard second != bytes.endIndex, let high = hex(bytes[first]), let low = hex(bytes[second]) else {
                    throw DecodeError.badPercentEncoding
                }
                out.append(high << 4 | low)
                index = bytes.index(after: second)
            } else {
                out.append(byte)
                index = bytes.index(after: index)
            }
        }
        return out
    }

    /// True when `data` starts the way a file of `mime` does.
    static func hasSignature(_ data: Data, of mime: String) -> Bool {
        let bytes = [UInt8](data.prefix(64))
        func starts(_ prefix: [UInt8], at offset: Int = 0) -> Bool {
            bytes.count >= offset + prefix.count && Array(bytes[offset..<offset + prefix.count]) == prefix
        }
        func ascii(_ text: String) -> [UInt8] { Array(text.utf8) }
        switch mime {
        case "image/png": return starts([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        case "image/jpeg", "image/jpg": return starts([0xFF, 0xD8, 0xFF])
        case "image/webp": return starts(ascii("RIFF")) && starts(ascii("WEBP"), at: 8)
        case "image/gif": return starts(ascii("GIF87a")) || starts(ascii("GIF89a"))
        case "image/x-icon", "image/vnd.microsoft.icon": return starts([0x00, 0x00, 0x01, 0x00])
        case "image/avif": return starts(ascii("ftyp"), at: 4) && ftypBrands(bytes).contains { $0 == "avif" || $0 == "avis" }
        case "image/svg+xml": return looksLikeSVG(data)
        case "font/woff2": return starts(ascii("wOF2"))
        case "font/woff": return starts(ascii("wOFF"))
        // Both extensions are used for both outline flavours, so either sfnt version is fine.
        case "font/ttf", "font/otf": return starts([0x00, 0x01, 0x00, 0x00]) || starts(ascii("true")) || starts(ascii("OTTO"))
        case "video/webm": return starts([0x1A, 0x45, 0xDF, 0xA3])
        case "video/mp4": return starts(ascii("ftyp"), at: 4)
        case "video/quicktime": return ["ftyp", "moov", "mdat", "wide", "free", "skip"].contains { starts(ascii($0), at: 4) }
        default: return false
        }
    }

    /// The major and compatible brands of an ISO media `ftyp` box at the start of `bytes`.
    static func ftypBrands(_ bytes: [UInt8]) -> [String] {
        guard bytes.count >= 12 else { return [] }
        let size = Int(bytes[0]) << 24 | Int(bytes[1]) << 16 | Int(bytes[2]) << 8 | Int(bytes[3])
        let end = min(max(size, 12), bytes.count)
        var brands = [String(decoding: bytes[8..<12], as: UTF8.self)]
        var offset = 16
        while offset + 4 <= end {
            brands.append(String(decoding: bytes[offset..<offset + 4], as: UTF8.self))
            offset += 4
        }
        return brands
    }

    /// SVG is text: after an optional byte order mark and white space it starts with an XML
    /// declaration, a comment, a doctype or the `<svg` element, and has an `<svg` element.
    static func looksLikeSVG(_ data: Data) -> Bool {
        var head = data.prefix(4096)
        if head.starts(with: [0xEF, 0xBB, 0xBF]) { head = head.dropFirst(3) }
        let text = String(decoding: head, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard ["<?xml", "<!--", "<!doctype svg", "<svg"].contains(where: { text.hasPrefix($0) }) else { return false }
        return text.contains("<svg")
    }

    public static func fileExtension(for mime: String) -> String {
        switch mime {
        case "image/png": "png"
        case "image/webp": "webp"
        case "image/jpeg", "image/jpg": "jpg"
        case "image/gif": "gif"
        case "image/svg+xml": "svg"
        case "image/avif": "avif"
        case "image/x-icon", "image/vnd.microsoft.icon": "ico"
        case "video/webm": "webm"
        case "video/mp4": "mp4"
        case "video/quicktime": "mov"
        case "font/woff2": "woff2"
        case "font/woff": "woff"
        case "font/ttf": "ttf"
        case "font/otf": "otf"
        default: "bin"
        }
    }
}
