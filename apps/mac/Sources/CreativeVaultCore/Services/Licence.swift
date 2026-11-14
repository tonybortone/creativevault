import Foundation
import Security

/// Free for the first 20 saves, then 49 € once (docs/spec.md, section 7).
/// Saves are counted locally on this Mac. Deleting a save does not give it back.
public enum LicenceStatus: Equatable, Sendable {
    case trial(used: Int, left: Int)
    case trialEnded
    case licensed
    /// The licence record could not be read, even after a retry (a locked Keychain, a denied
    /// prompt). Never shown as "trial ended": the app asks to try again, and nothing is saved
    /// until it can be read.
    case unreadable

    public var canSave: Bool {
        switch self {
        case .trial: true
        case .trialEnded: false
        case .licensed: true
        case .unreadable: false
        }
    }

    public var freeSavesLeft: Int? {
        if case .trial(_, let left) = self { return left }
        if case .trialEnded = self { return 0 }
        return nil
    }
}

/// What the payment provider returned when a key was activated, kept as it came.
/// A `LicenceVerifier` checks it every time the status is read, so a record typed in by
/// hand never unlocks anything.
public struct ActivationRecord: Codable, Hashable, Sendable {
    public var key: String
    /// The provider's signed response or signature, verbatim.
    public var proof: Data
    public var activatedAt: Date

    public init(key: String, proof: Data, activatedAt: Date) {
        self.key = key
        self.proof = proof
        self.activatedAt = activatedAt
    }
}

/// The licence record: the save counter and the activation, if any.
/// Lives in the Keychain (`KeychainLicenceVault`), never in a plain file.
public struct LicenceState: Codable, Hashable, Sendable {
    public var savesMade: Int
    public var activation: ActivationRecord?
    /// True when the record could not be read; never stored.
    public var readFailed = false

    public init(savesMade: Int = 0, activation: ActivationRecord? = nil, readFailed: Bool = false) {
        self.savesMade = savesMade
        self.activation = activation
        self.readFailed = readFailed
    }

    enum CodingKeys: String, CodingKey { case savesMade, activation }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        savesMade = max(0, try c.decode(Int.self, forKey: .savesMade))
        activation = try c.decodeIfPresent(ActivationRecord.self, forKey: .activation)
    }
}

/// Which build this is. The owner build is compiled with `-D CREATIVEVAULT_OWNER`
/// (`scripts/install-owner.sh`) for the owner's own Mac: licensed, no save limit, but only on
/// that Mac (`OwnerBinding`). Only a compile flag can make it, never a file, and
/// `scripts/make-app.sh` refuses to package it.
public enum BuildInfo {
    /// True for a binary compiled as the owner build, on any Mac.
    #if CREATIVEVAULT_OWNER
    public static let isOwnerBinary = true
    #else
    public static let isOwnerBinary = false
    #endif

    /// True when the owner licence applies: an owner binary running on the Mac it was built for.
    public static let isOwnerBuild: Bool = {
        #if CREATIVEVAULT_OWNER
        return OwnerBinding.matches(OwnerMachine.fingerprint, uuid: OwnerBinding.platformUUID())
        #else
        return false
        #endif
    }()

    /// Printed by `creativevault-host --version` and checked by `make-app.sh`.
    public static var edition: String {
        guard isOwnerBinary else { return "standard build" }
        return isOwnerBuild ? "owner build, this Mac" : "owner build, another Mac (standard licence)"
    }
}

public enum Licence {
    /// What the price does not include yet, said plainly wherever the price is shown.
    public static let comingNext = "Coming in 1.1: motion capture and AI connections."
    public static let freeSaves = 20
    public static let price = "49 €"
    public static let maxMacs = 3
}

public enum LicenceError: Error, Equatable, LocalizedError {
    case trialEnded
    case invalidKey
    case activationUnavailable
    case lockUnavailable
    case storeUnavailable(Int32)

    public var errorDescription: String? {
        switch self {
        case .trialEnded: "You've used your \(Licence.freeSaves) free saves."
        case .invalidKey: "That key doesn\u{2019}t look right. Copy it again from your receipt email and paste it here."
        case .activationUnavailable: "Unlocking opens with version 1. Until then, everything you saved stays yours to open and copy."
        case .lockUnavailable: "Couldn\u{2019}t check your licence just now. Quit and reopen CreativeVault, then try again."
        case .storeUnavailable: "Couldn\u{2019}t check your licence just now. Click Try again."
        }
    }
}

// MARK: Verifying

/// Decides whether an activation record is genuine, for example by checking the payment
/// provider's signature. The only way to `.licensed`.
public protocol LicenceVerifier: Sendable {
    func isValid(_ record: ActivationRecord) -> Bool
}

/// The payment provider is not chosen yet (docs/decisions.md), so nothing verifies and
/// nothing unlocks. Replace with the provider's verifier when payments open.
public struct NoPaymentProviderVerifier: LicenceVerifier {
    public init() {}
    public func isValid(_ record: ActivationRecord) -> Bool { false }
}

// MARK: Storage

/// Where the licence record is kept.
public protocol LicenceVault: Sendable {
    /// The stored bytes, or nil when nothing was stored yet. Throws when the store cannot be read.
    func read() throws -> Data?
    func write(_ data: Data) throws
}

/// A generic password in the login Keychain, not synchronised to other Macs.
/// The app and its messaging host are both trusted to read it without a prompt.
public struct KeychainLicenceVault: LicenceVault {
    public static let service = "com.designcheer.creativevault.licence"
    public let account: String
    /// Executables allowed to read the item without asking, besides the one that creates it.
    public let trustedPaths: [String]

    public init(account: String = "licence", trustedPaths: [String] = KeychainLicenceVault.siblingExecutables()) {
        self.account = account
        self.trustedPaths = trustedPaths
    }

    /// The app and the host sit together in `CreativeVault.app/Contents/MacOS`.
    public static func siblingExecutables(of executable: URL? = Bundle.main.executableURL) -> [String] {
        guard let folder = executable?.resolvingSymlinksInPath().deletingLastPathComponent() else { return [] }
        return ["CreativeVault", "creativevault-host"]
            .map { folder.appendingPathComponent($0).path }
            .filter { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }

    public func read() throws -> Data? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw LicenceError.storeUnavailable(status) }
        return result as? Data
    }

    public func write(_ data: Data) throws {
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw LicenceError.storeUnavailable(status) }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrLabel as String] = "CreativeVault licence"
        if let access = makeAccess() { item[kSecAttrAccess as String] = access }
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw LicenceError.storeUnavailable(added) }
    }

    /// Trusts this process and the other CreativeVault executable, so Chrome's host and the
    /// app share the record. These Keychain calls are deprecated but are the only way to share
    /// an item between two executables before the app is signed with a team id.
    private func makeAccess() -> SecAccess? {
        var apps: [SecTrustedApplication] = []
        var me: SecTrustedApplication?
        if SecTrustedApplicationCreateFromPath(nil, &me) == errSecSuccess, let me { apps.append(me) }
        for path in trustedPaths {
            var app: SecTrustedApplication?
            if SecTrustedApplicationCreateFromPath(path, &app) == errSecSuccess, let app { apps.append(app) }
        }
        var access: SecAccess?
        guard SecAccessCreate("CreativeVault licence" as CFString, apps as CFArray, &access) == errSecSuccess else { return nil }
        return access
    }

    /// Removes the item. Tests only.
    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

/// A JSON file. Only for tests, and for debug builds started with `CREATIVEVAULT_SUPPORT_DIR`
/// (the extension's end to end tests), so they never touch the real count in the Keychain.
public struct FileLicenceVault: LicenceVault {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func read() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    public func write(_ data: Data) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

// MARK: Store

/// Reads and updates the licence record. The app and the messaging host both use it,
/// so every change happens under a file lock in Application Support.
public struct LicenceStore: Sendable {
    public let vault: any LicenceVault
    public let verifier: any LicenceVerifier
    public let lockURL: URL
    /// The `licence.json` of earlier builds. Its count is carried over once, never its key.
    public let legacyURL: URL?

    public init(vault: any LicenceVault, verifier: any LicenceVerifier = NoPaymentProviderVerifier(), lockURL: URL, legacyURL: URL? = nil) {
        self.vault = vault
        self.verifier = verifier
        self.lockURL = lockURL
        self.legacyURL = legacyURL
    }

    /// The real store: the Keychain. Only debug builds started with `CREATIVEVAULT_SUPPORT_DIR`
    /// use a file in that folder instead; release builds ignore the variable (`DevEnvironment`).
    public static func live() -> LicenceStore {
        let support = AppPaths.supportDirectory
        let lock = support.appendingPathComponent("licence.lock")
        if DevEnvironment.value("CREATIVEVAULT_SUPPORT_DIR") != nil {
            return LicenceStore(vault: FileLicenceVault(url: support.appendingPathComponent("licence-test.json")), lockURL: lock)
        }
        return LicenceStore(vault: KeychainLicenceVault(account: "licence"), lockURL: lock, legacyURL: AppPaths.licence(in: support))
    }

    /// The record for display. One that cannot be read, even after a retry, is marked
    /// `readFailed` and shows as `.unreadable`: never as a fresh trial, and never as "trial
    /// ended" to someone who may have paid.
    public func load() -> LicenceState {
        (try? loadForWrite()) ?? LicenceState(readFailed: true)
    }

    public var status: LicenceStatus { status(of: load()) }

    public func status(of state: LicenceState) -> LicenceStatus {
        if BuildInfo.isOwnerBuild { return .licensed }
        if state.readFailed { return .unreadable }
        if let activation = state.activation, verifier.isValid(activation) { return .licensed }
        if state.savesMade >= Licence.freeSaves { return .trialEnded }
        return .trial(used: state.savesMade, left: Licence.freeSaves - state.savesMade)
    }

    /// Counts one save. Throws `trialEnded` when the free saves are used up.
    @discardableResult
    public func recordSave() throws -> LicenceState {
        try withLock {
            var state = try loadForWrite()
            guard status(of: state).canSave else { throw LicenceError.trialEnded }
            state.savesMade += 1
            try persist(state)
            return state
        }
    }

    /// Checks before writing, so a save that will be refused is never written.
    public func ensureCanSave() throws {
        guard status(of: try loadForWrite()).canSave else { throw LicenceError.trialEnded }
    }

    /// Checks, saves and counts in one step under the lock, so the app and the messaging host
    /// can never both use the last free save. Nothing is counted when `write` throws, and
    /// nothing is written when the free saves are used up. When `existing` finds the save
    /// already written (a retry), it is returned before the trial check, and nothing is
    /// written or counted. When the count cannot be stored, `undo` removes what was written.
    @discardableResult
    public func performSave<T>(existing: () -> T? = { nil }, undo: (T) -> Void = { _ in }, _ write: () throws -> T) throws -> T {
        try withLock {
            if let found = existing() { return found }
            var state = try loadForWrite()
            guard status(of: state).canSave else { throw LicenceError.trialEnded }
            let result = try write()
            state.savesMade += 1
            do {
                try persist(state)
            } catch {
                undo(result)
                throw error
            }
            return result
        }
    }

    /// Stores an activation the verifier accepts. Anything else is refused.
    public func storeActivation(_ record: ActivationRecord) throws {
        guard verifier.isValid(record) else { throw LicenceError.invalidKey }
        try withLock {
            var state = try loadForWrite()
            state.activation = record
            try persist(state)
        }
    }

    // MARK: Private

    /// Reads the record, retrying once after a short pause when the store fails (a Keychain
    /// prompt or a locked keychain). The counter and the activation are read separately, so a
    /// bad counter never drops a valid licence. Data that is not a record at all throws.
    private func loadForWrite() throws -> LicenceState {
        var state: LicenceState
        let data: Data?
        do {
            data = try vault.read()
        } catch {
            Thread.sleep(forTimeInterval: 0.2)
            data = try vault.read()
        }
        if let data {
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw LicenceError.storeUnavailable(errSecDecode)
            }
            // A missing or broken counter counts as a used trial, never a fresh one.
            let saves = (object["savesMade"] as? Int).map { max(0, $0) } ?? Licence.freeSaves
            let activation = (object["activation"]).flatMap { value -> ActivationRecord? in
                guard JSONSerialization.isValidJSONObject(value), let json = try? JSONSerialization.data(withJSONObject: value) else { return nil }
                return try? JSONDecoder().decode(ActivationRecord.self, from: json)
            }
            state = LicenceState(savesMade: saves, activation: activation)
        } else {
            state = LicenceState()
        }
        if let legacy = legacyURL.flatMap(Self.legacyCount) { state.savesMade = max(state.savesMade, legacy) }
        return state
    }

    private func persist(_ state: LicenceState) throws {
        try vault.write(try JSONEncoder().encode(state))
        if let legacyURL { try? FileManager.default.removeItem(at: legacyURL) }
    }

    /// `savesMade` from an old `licence.json`, if there is one.
    private static func legacyCount(_ url: URL) -> Int? {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (object["savesMade"] as? Int).map { max(0, $0) }
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: lockURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { throw LicenceError.lockUnavailable }
        defer { close(fd) }
        flock(fd, LOCK_EX)
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
}

/// Checks a licence key once online and returns the provider's record, then the app works
/// offline (docs/spec.md, section 7). The payment provider is not chosen yet.
public protocol LicenceActivator: Sendable {
    func activate(key: String) async throws -> ActivationRecord
}

public struct UnavailableLicenceActivator: LicenceActivator {
    public init() {}

    public func activate(key: String) async throws -> ActivationRecord {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8 else { throw LicenceError.invalidKey }
        throw LicenceError.activationUnavailable
    }
}
