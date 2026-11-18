import Foundation
@testable import CreativeVaultCore

/// A fresh copy of the sample library in a temporary folder.
/// Folders are removed when the test process exits, not in `deinit`: Swift may release
/// a temporary right after its last use, before the store made from it is done.
final class TempLibrary {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var created: [URL] = []
    private static let cleanup: Void = {
        atexit {
            TempLibrary.lock.lock()
            for url in TempLibrary.created { try? FileManager.default.removeItem(at: url) }
            TempLibrary.lock.unlock()
        }
    }()

    static let fixture = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/SampleLibrary", isDirectory: true)
    /// Prompts, a skill, code and boards, apart from `SampleLibrary` so its counts stay.
    static let kindsFixture = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/KindsLibrary", isDirectory: true)

    let base: URL
    let root: URL
    let trash: URL
    let support: URL

    init(copyFixture: Bool = true, fixture: URL = TempLibrary.fixture) throws {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent("cv-tests-\(UUID().uuidString)", isDirectory: true)
        root = base.appendingPathComponent("Library", isDirectory: true)
        trash = base.appendingPathComponent("Trash", isDirectory: true)
        support = base.appendingPathComponent("Support", isDirectory: true)
        _ = Self.cleanup
        Self.lock.lock()
        Self.created.append(base)
        Self.lock.unlock()
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        if copyFixture {
            try FileManager.default.copyItem(at: fixture, to: root)
        } else {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }
    }

    /// Moves items into a test Trash instead of the user's.
    var trasher: LibraryStore.Trasher {
        let trash = self.trash
        return { url in
            let destination = trash.appendingPathComponent(url.lastPathComponent + "-" + UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    /// A store that never reads this Mac's real home or iCloud state: on this Mac, every file
    /// local, unless a test says otherwise.
    func store(location: LibraryLocation = LibraryLocation(kind: .thisMac), probe: any CloudFileProbe = AlwaysLocalProbe()) -> LibraryStore {
        LibraryStore(root: root, trasher: trasher, probe: probe, location: location)
    }

    /// A file vault in the test's own folder, never the Keychain. Never the owner build, however
    /// the tests were compiled.
    func licence(verifier: any LicenceVerifier = NoPaymentProviderVerifier(), ownerBuild: Bool = false) -> LicenceStore {
        LicenceStore(
            vault: FileLicenceVault(url: support.appendingPathComponent("licence-test.json")),
            verifier: verifier,
            lockURL: support.appendingPathComponent("licence.lock"),
            legacyURL: support.appendingPathComponent("licence.json"),
            ownerBuild: ownerBuild
        )
    }

    var licence: LicenceStore { licence() }

    /// The free space defaults to plenty, so no test depends on this Mac's real disk. `licence`
    /// replaces the store with no verifier, so a host test can read a Polar licensed store.
    func host(
        licence: LicenceStore? = nil,
        location: LibraryLocation = LibraryLocation(kind: .thisMac),
        probe: any CloudFileProbe = AlwaysLocalProbe(),
        maxSaveBytes: Int = NativeHost.maxSaveBytes,
        now: Date = Date(timeIntervalSince1970: 1_794_600_000),
        freeSpace: @escaping @Sendable (URL) -> Int64? = { _ in 500_000_000_000 }
    ) -> NativeHost {
        let root = self.root
        let environment = HostEnvironment(
            libraryURL: { root },
            licence: licence ?? self.licence,
            extensionStatusURL: support.appendingPathComponent("extension.json"),
            origin: "chrome-extension://abcdefghijklmnopabcdefghijklmnop/",
            now: { now },
            trasher: trasher,
            freeSpace: freeSpace,
            probe: probe,
            location: { _ in location }
        )
        return NativeHost(environment: environment, maxSaveBytes: maxSaveBytes)
    }
}

// MARK: Licence

extension PolarConfig {
    /// A made up organization, never a real one.
    static let test = PolarConfig(
        environment: .production,
        organizationID: "00000000-0000-4000-8000-000000000001",
        portalURL: URL(string: "https://polar.sh/test/portal")!,
        checkoutURL: nil
    )
}

extension MachineIdentity {
    /// Never this Mac's.
    static let test = MachineIdentity(fingerprint: String(repeating: "a", count: 64), name: "Test Mac", source: .hardware)
    static let otherMac = MachineIdentity(fingerprint: String(repeating: "b", count: 64), name: "Other Mac", source: .hardware)
}

extension ActivationRecord {
    static let testActivationID = "00000000-0000-4000-8000-0000000000a1"

    static func test(
        key: String = "CV-TEST-KEY-0001",
        activationID: String? = ActivationRecord.testActivationID,
        machine: String = MachineIdentity.test.fingerprint,
        environment: PolarConfig.Environment = .production,
        organizationID: String = PolarConfig.test.organizationID,
        activatedAt: Date = Sample.date,
        lastAttemptAt: Date? = nil
    ) -> ActivationRecord {
        ActivationRecord(
            environment: environment,
            organizationID: organizationID,
            key: key,
            activationID: activationID,
            label: "Test Mac",
            machine: machine,
            activatedAt: activatedAt,
            lastValidatedAt: lastAttemptAt,
            lastAttemptAt: lastAttemptAt
        )
    }
}

/// A licence vault that keeps the record in memory and refuses writes, `failures` times (all of
/// them by default). Reads always work.
final class FailingVault: LicenceVault, @unchecked Sendable {
    struct Refused: Error {}
    private let lock = NSLock()
    private var stored: Data?
    private var failures: Int
    private var writeAttempts = 0

    init(stored: Data? = nil, failures: Int = .max) {
        self.stored = stored
        self.failures = failures
    }

    var attempts: Int {
        lock.lock(); defer { lock.unlock() }
        return writeAttempts
    }

    func read() throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return stored
    }

    func write(_ data: Data) throws {
        lock.lock(); defer { lock.unlock() }
        writeAttempts += 1
        if failures > 0 { failures -= 1; throw Refused() }
        stored = data
    }
}

/// Records every sleep the checker asks for and returns at once.
final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Duration] = []

    var durations: [Duration] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    func record(_ duration: Duration) {
        lock.lock(); defer { lock.unlock() }
        recorded.append(duration)
    }

    var sleep: @Sendable (Duration) async -> Void {
        { [self] duration in record(duration) }
    }
}

enum Sample {
    static let date = ISODate.parse("2026-11-13T10:00:00.000Z")!

    static func save(
        kind: SaveKind = .section,
        title: String = "Linear hero",
        space: String = "inspiration",
        colours: [Save.Colour]? = nil,
        fonts: [Save.FontInfo]? = nil,
        motion: Save.Motion? = nil
    ) -> Save {
        Save(
            id: "01JD8Y3ZQK7V4W2N6P8R0S1T2V",
            kind: kind,
            title: title,
            source: .init(url: "https://linear.app", domain: "linear.app", pageTitle: "Linear"),
            space: space,
            createdAt: date,
            colours: colours,
            fonts: fonts,
            motion: motion
        )
    }

    /// A one pixel PNG.
    static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!

    /// The smallest bytes that pass as WebP: a RIFF header with the WEBP tag.
    static let webp = Data("RIFF".utf8) + Data([0x1A, 0, 0, 0]) + Data("WEBPVP8L".utf8) + Data(count: 18)
    static var webpDataURL: String { "data:image/webp;base64," + webp.base64EncodedString() }

    static func jsonObject(_ data: Data) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    static func request(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    static func saveObject(_ save: Save) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(save)) as? [String: Any] ?? [:]
    }
}
