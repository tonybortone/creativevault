import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Bundled Chrome extension")
struct BundledExtensionTests {
    func makeExtension(in base: URL, version: String = "0.1.0", key: String? = "MIIBIjAN", extra: [String: String] = [:]) throws -> URL {
        let folder = base.appendingPathComponent("dist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("icons"), withIntermediateDirectories: true)
        var manifest: [String: Any] = ["manifest_version": 3, "name": "CreativeVault", "version": version]
        if let key { manifest["key"] = key }
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        try Data("console.log(1)".utf8).write(to: folder.appendingPathComponent("background.js"))
        try Data([0x89, 0x50]).write(to: folder.appendingPathComponent("icons/icon-16.png"))
        for (name, text) in extra { try Data(text.utf8).write(to: folder.appendingPathComponent(name)) }
        return folder
    }

    @Test("setup copies the extension, and a second run finds it up to date")
    func installOnce() throws {
        let library = try TempLibrary()
        let source = try makeExtension(in: library.base)
        let destination = BundledExtension.installedFolder(support: library.support)
        #expect(destination.lastPathComponent == "Chrome Extension")
        #expect(try BundledExtension.install(from: source, to: destination) == .installed)
        #expect(BundledExtension.isExtension(destination))
        #expect(FileManager.default.fileExists(atPath: destination.appendingPathComponent("icons/icon-16.png").path))
        #expect(try BundledExtension.install(from: source, to: destination) == .upToDate)
    }

    @Test("an app update replaces the copy in place and drops files the new version no longer has")
    func refresh() throws {
        let library = try TempLibrary()
        let destination = BundledExtension.installedFolder(support: library.support)
        let old = try makeExtension(in: library.base, extra: ["old.js": "gone soon"])
        try BundledExtension.install(from: old, to: destination)
        let new = try makeExtension(in: library.base, version: "0.2.0")
        #expect(try BundledExtension.refreshIfInstalled(from: new, to: destination) == .installed)
        let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: destination.appendingPathComponent("manifest.json"))) as? [String: Any]
        #expect(manifest?["version"] as? String == "0.2.0")
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("old.js").path))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: library.support.path).filter { $0.hasPrefix(".Chrome Extension") }
        #expect(leftovers.isEmpty)
    }

    @Test("nothing is created before setup, and a folder without a manifest key is refused")
    func guards() throws {
        let library = try TempLibrary()
        let destination = BundledExtension.installedFolder(support: library.support)
        let source = try makeExtension(in: library.base)
        #expect(try BundledExtension.refreshIfInstalled(from: source, to: destination) == nil)
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(try BundledExtension.refreshIfInstalled(from: nil, to: destination) == nil)
        let keyless = try makeExtension(in: library.base, key: nil)
        #expect(throws: BundledExtension.InstallError.notAnExtension) { try BundledExtension.install(from: keyless, to: destination) }
        #expect(BundledExtension.bundled(in: Bundle(for: Marker.self)) == nil)
    }

    @Test("only a ping after setup started counts; an old extension.json does not")
    func freshPing() {
        let started = Date(timeIntervalSince1970: 1_794_600_000)
        #expect(ExtensionStatus(lastSeen: started.addingTimeInterval(2)).isFresh(since: started))
        #expect(!ExtensionStatus(lastSeen: started.addingTimeInterval(-60)).isFresh(since: started))
        #expect(!ExtensionStatus(lastSeen: started).isFresh(since: started))
    }
}

private final class Marker {}
