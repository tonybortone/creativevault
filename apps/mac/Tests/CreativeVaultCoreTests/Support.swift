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

    /// The save lock in the test's own folder, never Application Support.
    var saveLock: SaveLock { SaveLock(url: support.appendingPathComponent("save.lock")) }

    /// The free space defaults to plenty, so no test depends on this Mac's real disk.
    func host(
        location: LibraryLocation = LibraryLocation(kind: .thisMac),
        probe: any CloudFileProbe = AlwaysLocalProbe(),
        maxSaveBytes: Int = NativeHost.maxSaveBytes,
        now: Date = Date(timeIntervalSince1970: 1_794_600_000),
        freeSpace: @escaping @Sendable (URL) -> Int64? = { _ in 500_000_000_000 }
    ) -> NativeHost {
        let root = self.root
        let environment = HostEnvironment(
            libraryURL: { root },
            saveLock: saveLock,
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
