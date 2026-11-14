import Foundation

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

    public init(
        libraryURL: @escaping @Sendable () -> URL?,
        licence: LicenceStore,
        extensionStatusURL: URL,
        origin: String? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        trasher: @escaping LibraryStore.Trasher = LibraryStore.systemTrash
    ) {
        self.libraryURL = libraryURL
        self.licence = licence
        self.extensionStatusURL = extensionStatusURL
        self.origin = origin
        self.now = now
        self.trasher = trasher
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
            origin: origin
        )
    }
}

/// Handles one native messaging request and returns the JSON response.
///
/// - `{"type":"ping"}` → `{"ok":true,"version":"1","freeSavesLeft":N}` (`freeSavesLeft` left out once licensed)
/// - `{"type":"listSpaces"}` → `{"ok":true,"spaces":[{"name","folder","colour","count"}]}`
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
        case "ping": return ping()
        case "listSpaces": return listSpaces()
        case "save": return save(request)
        case let other?: return Self.error(.badRequest, "Unknown message type \(other).")
        case nil: return Self.error(.badRequest, "The message has no type.")
        }
    }

    // MARK: Requests

    private func ping() -> Data {
        let status = ExtensionStatus(lastSeen: environment.now(), origin: environment.origin)
        try? JSONFiles.write(status, to: environment.extensionStatusURL)
        var reply: [String: Any] = ["ok": true, "version": Self.protocolVersion]
        if let left = environment.licence.status.freeSavesLeft { reply["freeSavesLeft"] = left }
        return Self.json(reply)
    }

    private static let libraryMissingMessage = "No library folder yet, or it was moved. Open CreativeVault to choose where it lives."

    private func listSpaces() -> Data {
        guard let store = openLibrary() else {
            return Self.error(.libraryMissing, Self.libraryMissingMessage)
        }
        let spaces = store.load().spaces.map { space -> [String: Any] in
            ["name": space.name, "folder": space.folder, "colour": space.colour.rawValue, "count": space.saveCount]
        }
        return Self.json(["ok": true, "spaces": spaces])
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
        } catch DataURL.DecodeError.tooBig(let slot, let limit) {
            return Self.error(.tooBig, "The \(slot) is over \(limit / 1024) KB.")
        } catch {
            return Self.error(.badRequest, "A file could not be read: \(error)")
        }
        guard payload.byteCount <= maxSaveBytes else {
            return Self.error(.tooBig, "This save is \(payload.byteCount / 1_000_000) MB. The limit is \(maxSaveBytes / 1_000_000) MB.")
        }

        do {
            // `id` is an idempotency key: a retry of a save that was already written gets the
            // existing path, with nothing written or counted. Checked under the licence lock,
            // before the trial, so a retry never ends in trial_ended.
            let item = try environment.licence.performSave(
                existing: { store.existingSave(id: save.id, inSpace: save.space) },
                undo: { _ = try? store.trash($0) },
                { try store.write(save, files: payload) }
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

    private func openLibrary() -> LibraryStore? {
        guard let url = environment.libraryURL() else { return nil }
        let store = LibraryStore(root: url, trasher: environment.trasher)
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
        payload.html = try text("html")
        payload.css = try text("css")
        return payload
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

        public var description: String {
            switch self {
            case .notADataURL: "not a data URL"
            case .badBase64: "the base64 data is not valid"
            case .badPercentEncoding: "the percent encoding is not valid"
            case .notText(let slot): "\(slot) must be text"
            case .wrongType(let slot, let mime): "\(slot) cannot be \(mime)"
            case .contentMismatch(let slot, let mime): "\(slot) is not a real \(mime) file"
            case .tooBig(let slot, let limit): "\(slot) is over \(limit / 1024) KB"
            }
        }
    }

    /// The files a save can carry, with the types and sizes each one accepts.
    public enum Slot: String, CaseIterable, Sendable {
        case preview, screenshot, favicon, video

        public var allowedTypes: Set<String> {
            switch self {
            case .preview, .screenshot: ["image/webp", "image/png", "image/jpeg", "image/jpg"]
            case .favicon: ["image/png", "image/webp", "image/jpeg", "image/jpg", "image/gif", "image/x-icon", "image/vnd.microsoft.icon"]
            case .video: ["video/webm", "video/mp4", "video/quicktime"]
            }
        }

        public var maxBytes: Int {
            switch self {
            case .preview: 20_000_000
            case .screenshot: 40_000_000
            case .favicon: 512 * 1024
            case .video: 50_000_000
            }
        }
    }

    /// Text files (`html`, `css`) accepted up to this size each.
    public static let maxTextBytes = 10_000_000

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
        let bytes = [UInt8](data.prefix(12))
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
        case "video/webm": return starts([0x1A, 0x45, 0xDF, 0xA3])
        case "video/mp4": return starts(ascii("ftyp"), at: 4)
        case "video/quicktime": return ["ftyp", "moov", "mdat", "wide", "free", "skip"].contains { starts(ascii($0), at: 4) }
        default: return false
        }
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
        default: "bin"
        }
    }
}
