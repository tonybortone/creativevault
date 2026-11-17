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

/// This Mac's activation of a Polar licence key (docs/spec.md, section 7). One licence key works
/// on up to 3 Macs; each Mac that restores the purchase makes one activation and keeps this record
/// in its own login Keychain. Polar signs nothing, so offline the app trusts the record, and about
/// once a day online `LicenceChecker` asks Polar whether the activation still stands.
public struct ActivationRecord: Codable, Hashable, Sendable {
    public var provider = "polar"
    public var environment: PolarConfig.Environment
    public var organizationID: String
    public var key: String
    /// Nil only when the benefit has no activation limit (`LicenceChecker.activate`, step 6).
    public var activationID: String?
    public var licenceKeyID: String?
    /// The Mac's name sent as the activation label.
    public var label: String
    /// `MachineIdentity.fingerprint` of the Mac that made this activation.
    public var machine: String
    public var activatedAt: Date
    public var lastValidatedAt: Date?
    /// Any online check, successful or not. Drives `LicenceChecker.nextCheck`.
    public var lastAttemptAt: Date?
    public var pendingRejection: Rejection?

    /// Definite answers from Polar that the activation is gone, counted before anything is
    /// turned off: at least 3, spread over 72 hours (7 days for `macsInUse`), with no 200 between.
    public struct Rejection: Codable, Hashable, Sendable {
        public enum Reason: String, Codable, Sendable { case notActive, macsInUse }
        public var reason: Reason
        /// Definite answers seen in a row, with no 200 between them.
        public var count: Int
        public var firstSeenAt: Date
        public var lastSeenAt: Date
        public var detail: String?

        public init(reason: Reason, count: Int, firstSeenAt: Date, lastSeenAt: Date, detail: String? = nil) {
            self.reason = reason
            self.count = count
            self.firstSeenAt = firstSeenAt
            self.lastSeenAt = lastSeenAt
            self.detail = detail
        }
    }

    public init(
        provider: String = "polar",
        environment: PolarConfig.Environment,
        organizationID: String,
        key: String,
        activationID: String?,
        licenceKeyID: String? = nil,
        label: String,
        machine: String,
        activatedAt: Date,
        lastValidatedAt: Date? = nil,
        lastAttemptAt: Date? = nil,
        pendingRejection: Rejection? = nil
    ) {
        self.provider = provider
        self.environment = environment
        self.organizationID = organizationID
        self.key = key
        self.activationID = activationID
        self.licenceKeyID = licenceKeyID
        self.label = label
        self.machine = machine
        self.activatedAt = activatedAt
        self.lastValidatedAt = lastValidatedAt
        self.lastAttemptAt = lastAttemptAt
        self.pendingRejection = pendingRejection
    }
}

/// Set when an online check turned this Mac's licence off. A new activation clears it.
public struct TurnedOff: Codable, Hashable, Sendable {
    public var at: Date
    public var reason: ActivationRecord.Rejection.Reason
    /// The key, kept so Restore purchase opens filled in.
    public var key: String
    /// True once the one time dialog was shown.
    public var shown: Bool

    public init(at: Date, reason: ActivationRecord.Rejection.Reason, key: String, shown: Bool = false) {
        self.at = at
        self.reason = reason
        self.key = key
        self.shown = shown
    }
}

/// The licence record: the save counter, the activation if any, and what a check left behind.
/// Lives in the Keychain (`KeychainLicenceVault`), never in a plain file.
public struct LicenceState: Codable, Hashable, Sendable {
    public var savesMade: Int
    public var activation: ActivationRecord?
    /// Set when an online check turned this Mac's licence off. Cleared by a new activation.
    public var turnedOff: TurnedOff?
    /// A random UUID, made once and kept, used for the Mac's fingerprint only when the hardware
    /// UUID cannot be read (`LicenceStore.machineIdentity`).
    public var installID: String?
    /// True when the record could not be read; never stored.
    public var readFailed = false

    public init(savesMade: Int = 0, activation: ActivationRecord? = nil, turnedOff: TurnedOff? = nil, installID: String? = nil, readFailed: Bool = false) {
        self.savesMade = savesMade
        self.activation = activation
        self.turnedOff = turnedOff
        self.installID = installID
        self.readFailed = readFailed
    }

    enum CodingKeys: String, CodingKey { case savesMade, activation, turnedOff, installID }

    /// Each field on its own, like `tolerant(_:)`: a broken value is nil and never fails the record.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        savesMade = (try? c.decode(Int.self, forKey: .savesMade)).map { max(0, $0) } ?? Licence.freeSaves
        activation = try? c.decodeIfPresent(ActivationRecord.self, forKey: .activation)
        turnedOff = try? c.decodeIfPresent(TurnedOff.self, forKey: .turnedOff)
        installID = (try? c.decodeIfPresent(String.self, forKey: .installID)).flatMap(Self.validInstallID)
    }

    /// The record from its stored JSON object. A missing or broken counter counts as a used trial,
    /// never a fresh one. `activation`, `turnedOff` and `installID` are each read on their own: a
    /// broken value gives nil and never drops the others, so every write keeps what it did not change.
    public static func tolerant(_ object: [String: Any]) -> LicenceState {
        LicenceState(
            savesMade: (object["savesMade"] as? Int).map { max(0, $0) } ?? Licence.freeSaves,
            activation: decode(object["activation"]),
            turnedOff: decode(object["turnedOff"]),
            installID: (object["installID"] as? String).flatMap(validInstallID)
        )
    }

    private static func validInstallID(_ text: String) -> String? {
        UUID(uuidString: text) != nil ? text : nil
    }

    private static func decode<T: Decodable>(_ value: Any?) -> T? {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let json = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode(T.self, from: json)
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
        case .invalidKey: "That doesn\u{2019}t look like a licence key. Copy it again from your purchase page, then click Activate."
        case .activationUnavailable: "Unlocking opens with version 1. Until then, everything you saved stays yours to open and copy."
        case .lockUnavailable: "Couldn\u{2019}t check your licence just now. Quit and reopen CreativeVault, then try again."
        case .storeUnavailable: "Couldn\u{2019}t check your licence just now. Click Try again."
        }
    }
}

// MARK: Verifying

/// Decides whether an activation record may unlock this build. The only way to `.licensed`,
/// besides the owner build.
public protocol LicenceVerifier: Sendable {
    func isValid(_ record: ActivationRecord) -> Bool
}

/// Refuses every record, so a store made with it never unlocks (tests, and stores that only count).
public struct NoPaymentProviderVerifier: LicenceVerifier {
    public init() {}
    public func isValid(_ record: ActivationRecord) -> Bool { false }
}

/// Accepts a Polar record made for this build's environment. With no `PolarConfig` (a build
/// without Polar settings) it refuses everything, so nothing unlocks.
///
/// The organization id is deliberately not compared: a build packaged with another one (a
/// mistake) must neither lock buyers out offline nor check them against the wrong organization
/// (`LicenceChecker` skips such records), and forging a record is equally easy either way. The
/// Mac fingerprint is not compared either: a record copied from another Mac (Migration Assistant
/// copies the login Keychain) stays licensed offline and is moved to this Mac at the next check.
public struct PolarRecordVerifier: LicenceVerifier {
    public let config: PolarConfig?

    public init(config: PolarConfig?) {
        self.config = config
    }

    public func isValid(_ r: ActivationRecord) -> Bool {
        guard let config else { return false }
        return r.provider == "polar"
            && r.environment == config.environment // a sandbox record never unlocks a production build
            && !r.key.isEmpty
            && (r.activationID.map { UUID(uuidString: $0) != nil } ?? true)
    }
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

/// The owner build's vault: holds nothing and never touches the Keychain. Each owner reinstall is
/// a new ad hoc signature that the Keychain item's access list no longer trusts, so any Keychain
/// read would ask for the login password, from the app and from the Chrome host on every message.
/// The owner build is always licensed, so there is nothing to count or keep.
public struct OwnerBuildVault: LicenceVault {
    public init() {}
    public func read() throws -> Data? { nil }
    public func write(_ data: Data) throws {}
}

// MARK: Store

/// Reads and updates the licence record. The app and the messaging host both use it,
/// so every change happens under a file lock in Application Support. In the owner build nothing
/// reads or writes the record at all (`ownerBuild`).
public struct LicenceStore: Sendable {
    public let vault: any LicenceVault
    public let verifier: any LicenceVerifier
    public let lockURL: URL
    /// The `licence.json` of earlier builds. Its count is carried over once, never its key.
    public let legacyURL: URL?
    /// True for the owner build on the owner's Mac: always licensed. Passed in, so tests never
    /// depend on how they were compiled.
    public let ownerBuild: Bool

    public init(
        vault: any LicenceVault,
        verifier: any LicenceVerifier = NoPaymentProviderVerifier(),
        lockURL: URL,
        legacyURL: URL? = nil,
        ownerBuild: Bool = BuildInfo.isOwnerBuild
    ) {
        self.vault = vault
        self.verifier = verifier
        self.lockURL = lockURL
        self.legacyURL = legacyURL
        self.ownerBuild = ownerBuild
    }

    /// The real store: the Keychain, with the Polar verifier of this build's settings (none: nothing
    /// unlocks). The owner build never touches the Keychain (`OwnerBuildVault`). Only debug builds
    /// started with `CREATIVEVAULT_SUPPORT_DIR` use a file in that folder instead; release builds
    /// ignore the variable (`DevEnvironment`).
    public static func live() -> LicenceStore {
        live(
            ownerBuild: BuildInfo.isOwnerBuild,
            support: AppPaths.supportDirectory,
            testFile: DevEnvironment.value("CREATIVEVAULT_SUPPORT_DIR") != nil,
            config: PolarConfig.current
        )
    }

    /// `live()` with its inputs passed in, so tests can check which vault each build gets.
    static func live(ownerBuild: Bool, support: URL, testFile: Bool, config: PolarConfig?) -> LicenceStore {
        let lock = support.appendingPathComponent("licence.lock")
        let verifier = PolarRecordVerifier(config: config)
        if ownerBuild {
            return LicenceStore(vault: OwnerBuildVault(), verifier: verifier, lockURL: lock, ownerBuild: true)
        }
        if testFile {
            return LicenceStore(vault: FileLicenceVault(url: support.appendingPathComponent("licence-test.json")), verifier: verifier, lockURL: lock, ownerBuild: false)
        }
        return LicenceStore(vault: KeychainLicenceVault(account: "licence"), verifier: verifier, lockURL: lock, legacyURL: AppPaths.licence(in: support), ownerBuild: false)
    }

    /// The record for display. One that cannot be read, even after a retry, is marked
    /// `readFailed` and shows as `.unreadable`: never as a fresh trial, and never as "trial
    /// ended" to someone who may have paid. The owner build reads nothing.
    public func load() -> LicenceState {
        if ownerBuild { return LicenceState() }
        return (try? loadForWrite()) ?? LicenceState(readFailed: true)
    }

    public var status: LicenceStatus { status(of: load()) }

    public func status(of state: LicenceState) -> LicenceStatus {
        if ownerBuild { return .licensed }
        if state.readFailed { return .unreadable }
        if let activation = state.activation, verifier.isValid(activation) { return .licensed }
        if state.savesMade >= Licence.freeSaves { return .trialEnded }
        return .trial(used: state.savesMade, left: Licence.freeSaves - state.savesMade)
    }

    /// Counts one save. Throws `trialEnded` when the free saves are used up. The owner build counts
    /// nothing.
    @discardableResult
    public func recordSave() throws -> LicenceState {
        if ownerBuild { return LicenceState() }
        return try withLock {
            var state = try loadForWrite()
            guard status(of: state).canSave else { throw LicenceError.trialEnded }
            state.savesMade += 1
            try persist(state)
            return state
        }
    }

    /// Checks before writing, so a save that will be refused is never written.
    public func ensureCanSave() throws {
        if ownerBuild { return }
        guard status(of: try loadForWrite()).canSave else { throw LicenceError.trialEnded }
    }

    /// Checks, saves and counts in one step under the lock, so the app and the messaging host
    /// can never both use the last free save. Nothing is counted when `write` throws, and
    /// nothing is written when the free saves are used up. When `existing` finds the save
    /// already written (a retry), it is returned before the trial check, and nothing is
    /// written or counted. When the count cannot be stored, `undo` removes what was written. The
    /// owner build only writes, still under the lock, and never reads or counts.
    @discardableResult
    public func performSave<T>(existing: () -> T? = { nil }, undo: (T) -> Void = { _ in }, _ write: () throws -> T) throws -> T {
        try withLock {
            if let found = existing() { return found }
            if ownerBuild { return try write() }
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

    /// Stores an activation the verifier accepts, and clears `turnedOff`. Anything else is refused.
    /// The owner build keeps nothing.
    public func storeActivation(_ record: ActivationRecord) throws {
        if ownerBuild { return }
        guard verifier.isValid(record) else { throw LicenceError.invalidKey }
        try mutate { state in
            state.activation = record
            state.turnedOff = nil
        }
    }

    /// Changes the record under the lock: read, change, write. Nothing is written when `body`
    /// changes nothing or throws. The owner build applies `body` to an empty record and keeps
    /// nothing.
    @discardableResult
    public func mutate(_ body: (inout LicenceState) throws -> Void) throws -> LicenceState {
        if ownerBuild {
            var state = LicenceState()
            try body(&state)
            return state
        }
        return try withLock {
            let before = try loadForWrite()
            var state = before
            try body(&state)
            if state != before { try persist(state) }
            return state
        }
    }

    /// Removes the activation and its key. `turnedOff` is what an online check left (the key kept,
    /// so Restore purchase opens filled in), or nil when the person deactivated this Mac.
    public func removeActivation(turnedOff: TurnedOff?) throws {
        try mutate { state in
            state.activation = nil
            state.turnedOff = turnedOff
        }
    }

    /// This Mac's identity for Polar. `CREATIVEVAULT_MACHINE_FINGERPRINT` (64 hex, debug builds
    /// started with `CREATIVEVAULT_SUPPORT_DIR` only) comes first, then the hardware UUID, then the
    /// record's `installID`. When the hardware UUID cannot be read and there is no `installID` yet,
    /// one is made and stored under the lock, so every later call gives the same fingerprint. The
    /// name is `CREATIVEVAULT_MACHINE_NAME` (same condition), else the Mac's name, else "Mac".
    public func machineIdentity(
        platformUUID: () -> String? = OwnerBinding.platformUUID,
        environment: (String) -> String? = DevEnvironment.value,
        computerName: () -> String? = MachineIdentity.computerName
    ) throws -> MachineIdentity {
        let development = environment("CREATIVEVAULT_SUPPORT_DIR") != nil
        let name = MachineIdentity.displayName((development ? environment("CREATIVEVAULT_MACHINE_NAME") : nil) ?? computerName())
        if development, let override = environment("CREATIVEVAULT_MACHINE_FINGERPRINT"), MachineIdentity.isFingerprint(override) {
            return MachineIdentity(fingerprint: override.lowercased(), name: name, source: .override)
        }
        if let uuid = platformUUID()?.trimmingCharacters(in: .whitespacesAndNewlines), !uuid.isEmpty {
            return MachineIdentity(fingerprint: MachineIdentity.fingerprint(uuid: uuid), name: name, source: .hardware)
        }
        let installID = try mutate { state in
            if state.installID == nil { state.installID = UUID().uuidString }
        }.installID ?? UUID().uuidString
        return MachineIdentity(fingerprint: MachineIdentity.fingerprint(installID: installID), name: name, source: .installID)
    }

    // MARK: Private

    /// Reads the record, retrying once after a short pause when the store fails (a Keychain
    /// prompt or a locked keychain). Each field is read on its own (`LicenceState.tolerant`), so
    /// a bad counter never drops a valid licence and every write keeps what it did not change.
    /// Data that is not a record at all throws.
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
            state = LicenceState.tolerant(object)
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
