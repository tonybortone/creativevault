import Foundation

/// Free for the first 20 saves, then 49 € once (docs/spec.md, section 7).
/// Saves are counted locally on this Mac. Deleting a save does not give it back.
public enum LicenceStatus: Equatable, Sendable {
    case trial(used: Int, left: Int)
    case trialEnded
    case licensed

    public var canSave: Bool {
        switch self {
        case .trial: true
        case .trialEnded: false
        case .licensed: true
        }
    }

    public var freeSavesLeft: Int? {
        if case .trial(_, let left) = self { return left }
        if case .trialEnded = self { return 0 }
        return nil
    }
}

/// The `licence.json` file in Application Support.
public struct LicenceState: Codable, Hashable, Sendable {
    public var savesMade: Int
    public var licenceKey: String?
    public var activatedAt: Date?

    public init(savesMade: Int = 0, licenceKey: String? = nil, activatedAt: Date? = nil) {
        self.savesMade = savesMade
        self.licenceKey = licenceKey
        self.activatedAt = activatedAt
    }

    enum CodingKeys: String, CodingKey { case savesMade, licenceKey, activatedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        savesMade = max(0, try c.decodeIfPresent(Int.self, forKey: .savesMade) ?? 0)
        licenceKey = try c.decodeIfPresent(String.self, forKey: .licenceKey)
        activatedAt = try c.decodeIfPresent(String.self, forKey: .activatedAt).flatMap(ISODate.parse)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(savesMade, forKey: .savesMade)
        try c.encodeIfPresent(licenceKey, forKey: .licenceKey)
        try c.encodeIfPresent(activatedAt.map(ISODate.format), forKey: .activatedAt)
    }

    public var status: LicenceStatus {
        if licenceKey != nil { return .licensed }
        if savesMade >= Licence.freeSaves { return .trialEnded }
        return .trial(used: savesMade, left: Licence.freeSaves - savesMade)
    }
}

public enum Licence {
    public static let freeSaves = 20
    public static let price = "49 €"
    public static let maxMacs = 3
}

public enum LicenceError: Error, Equatable, LocalizedError {
    case trialEnded
    case invalidKey
    case activationUnavailable
    case lockUnavailable

    public var errorDescription: String? {
        switch self {
        case .trialEnded: "You've used your \(Licence.freeSaves) free saves."
        case .invalidKey: "That licence key doesn't look right."
        case .activationUnavailable: "Licence keys can be activated once payments open with version 1."
        case .lockUnavailable: "CreativeVault could not open its licence file."
        }
    }
}

/// Reads and updates `licence.json`. The app and the messaging host both use it,
/// so every change happens under a file lock.
public struct LicenceStore: Sendable {
    public let url: URL

    public init(url: URL = AppPaths.licence()) {
        self.url = url
    }

    public func load() -> LicenceState {
        (try? JSONFiles.read(LicenceState.self, from: url)) ?? LicenceState()
    }

    public var status: LicenceStatus { load().status }

    /// Counts one save. Throws `trialEnded` when the free saves are used up.
    @discardableResult
    public func recordSave() throws -> LicenceState {
        try withLock {
            var state = load()
            guard state.status.canSave else { throw LicenceError.trialEnded }
            state.savesMade += 1
            try JSONFiles.write(state, to: url)
            return state
        }
    }

    /// Checks before writing, so a save that will be refused is never written.
    public func ensureCanSave() throws {
        guard load().status.canSave else { throw LicenceError.trialEnded }
    }

    /// Checks, saves and counts in one step under the file lock, so the app and the
    /// messaging host can never both use the last free save. Nothing is counted when
    /// `write` throws, and nothing is written when the free saves are used up.
    /// When `existing` finds the save already written (a retry), it is returned before the
    /// trial check, and nothing is written or counted.
    @discardableResult
    public func performSave<T>(existing: () -> T? = { nil }, _ write: () throws -> T) throws -> T {
        try withLock {
            if let found = existing() { return found }
            var state = load()
            guard state.status.canSave else { throw LicenceError.trialEnded }
            let result = try write()
            state.savesMade += 1
            try JSONFiles.write(state, to: url)
            return result
        }
    }

    /// Stores a key that an activator already verified.
    public func storeActivatedKey(_ key: String, at date: Date = Date()) throws {
        try withLock {
            var state = load()
            state.licenceKey = key
            state.activatedAt = date
            try JSONFiles.write(state, to: url)
        }
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lockPath = url.path + ".lock"
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { throw LicenceError.lockUnavailable }
        defer { close(fd) }
        flock(fd, LOCK_EX)
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
}

/// Checks a licence key once online, then the app works offline (docs/spec.md, section 7).
/// The payment provider is not chosen yet (docs/decisions.md), so nothing is verified today.
public protocol LicenceActivator: Sendable {
    func activate(key: String) async throws
}

public struct UnavailableLicenceActivator: LicenceActivator {
    public init() {}

    public func activate(key: String) async throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8 else { throw LicenceError.invalidKey }
        throw LicenceError.activationUnavailable
    }
}
