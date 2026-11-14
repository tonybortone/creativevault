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
                if let override = ProcessInfo.processInfo.environment["CREATIVEVAULT_LIBRARY"], !override.isEmpty {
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

        let payload: SaveFilesPayload
        do {
            payload = try Self.files(from: request["files"] as? [String: Any] ?? [:])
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

    static func files(from object: [String: Any]) throws -> SaveFilesPayload {
        var payload = SaveFilesPayload()
        if let screenshot = object["screenshot"] as? String { payload.screenshot = try DataURL.decode(screenshot).blob }
        if let preview = object["preview"] as? String { payload.preview = try DataURL.decode(preview).blob }
        if let video = object["video"] as? String { payload.video = try DataURL.decode(video).blob }
        if let favicon = object["favicon"] as? String { payload.favicon = try DataURL.decode(favicon).blob }
        payload.html = object["html"] as? String
        payload.css = object["css"] as? String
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

/// `data:image/png;base64,…` URLs as sent by the extension.
public enum DataURL {
    public struct Decoded {
        public var mimeType: String
        public var data: Data
        public var blob: FileBlob { FileBlob(data: data, fileExtension: DataURL.fileExtension(for: mimeType)) }
    }

    public enum DecodeError: Error, Equatable { case notADataURL, badBase64 }

    public static func decode(_ string: String) throws -> Decoded {
        guard string.hasPrefix("data:"), let comma = string.firstIndex(of: ",") else { throw DecodeError.notADataURL }
        let header = string[string.index(string.startIndex, offsetBy: 5)..<comma]
        let body = String(string[string.index(after: comma)...])
        let parts = header.split(separator: ";").map(String.init)
        let mime = parts.first.flatMap { $0.isEmpty ? nil : $0.lowercased() } ?? "text/plain"
        if parts.contains("base64") {
            guard let data = Data(base64Encoded: body, options: .ignoreUnknownCharacters) else { throw DecodeError.badBase64 }
            return Decoded(mimeType: mime, data: data)
        }
        return Decoded(mimeType: mime, data: Data((body.removingPercentEncoding ?? body).utf8))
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
