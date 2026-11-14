import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("No storage limit")
struct NoStorageLimitTests {
    @Test("an old library.json with storageLimitGB still opens, and the value is never written back")
    func oldLimitIgnored() throws {
        let old = Data("""
        {"version":1,"createdAt":"2026-10-01T09:00:00.000Z","settings":{"capture":{"motionFPS":30},"storageLimitGB":1}}
        """.utf8)
        let manifest = try JSONDecoder().decode(LibraryManifest.self, from: old)
        #expect(manifest.settings.capture.motionFPS == 30)
        let written = try #require(String(data: JSONEncoder().encode(manifest), encoding: .utf8))
        #expect(!written.contains("storageLimit"))
        #expect(!written.contains("1 GB"))
    }

    @Test("a library opened from an old file is saved without the limit")
    func rewrittenWithoutLimit() throws {
        let library = try TempLibrary()
        let url = library.root.appendingPathComponent("library.json")
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var settings = json["settings"] as? [String: Any] ?? [:]
        settings["storageLimitGB"] = 2
        json["settings"] = settings
        try JSONSerialization.data(withJSONObject: json).write(to: url)

        let store = library.store()
        var manifest = store.loadManifest()
        manifest.settings.capture.motionFPS = 30
        try store.saveManifest(manifest)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(!text.contains("storageLimitGB"))
        #expect(store.loadManifest().settings.capture.motionFPS == 30)
    }
}

@Suite("Disk space")
struct DiskSpaceTests {
    let gb: Int64 = 1_000_000_000

    @Test("almost full under 5 GB free or under 5 percent free, never otherwise")
    func nearlyFull() {
        #expect(DiskSpace(volumeName: "Macintosh HD", free: 3 * gb + 200_000_000, total: 1000 * gb).isNearlyFull)
        #expect(DiskSpace(volumeName: "Macintosh HD", free: 20 * gb, total: 500 * gb).isNearlyFull)
        #expect(!DiskSpace(volumeName: "Macintosh HD", free: 50 * gb, total: 500 * gb).isNearlyFull)
        #expect(!DiskSpace(volumeName: "Macintosh HD", free: 412 * gb, total: 994 * gb).isNearlyFull)
        #expect(!DiskSpace(volumeName: "Small", free: 6 * gb, total: 64 * gb).isNearlyFull)
        #expect(DiskSpace(volumeName: "Small", free: 4 * gb, total: 64 * gb).isNearlyFull)
    }

    @Test("how full the disk is, and the library's share of it")
    func fractions() {
        let space = DiskSpace(volumeName: "Macintosh HD", free: 250 * gb, total: 1000 * gb)
        #expect(space.usedFraction == 0.75)
        #expect(space.fraction(of: 100 * gb) == 0.1)
        #expect(space.fraction(of: 2000 * gb) == 1)
        #expect(DiskSpace(volumeName: "Empty", free: 0, total: 0).usedFraction == 0)
    }

    @Test("reads the real disk of a folder, and of a folder that does not exist yet")
    func readsVolume() throws {
        let library = try TempLibrary()
        let space = try #require(DiskSpace.of(library.root))
        #expect(space.total > 0)
        #expect(space.free >= 0 && space.free <= space.total)
        #expect(!space.volumeName.isEmpty)
        let later = try #require(DiskSpace.of(library.root.appendingPathComponent("not/made/yet")))
        #expect(later.volumeName == space.volumeName)
        #expect(later.total == space.total)
    }

    @Test("knows a full disk error from other write errors")
    func outOfSpaceErrors() {
        #expect(DiskSpace.isOutOfSpace(CocoaError(.fileWriteOutOfSpace)))
        #expect(DiskSpace.isOutOfSpace(POSIXError(.ENOSPC)))
        #expect(DiskSpace.isOutOfSpace(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [NSUnderlyingErrorKey: POSIXError(.ENOSPC)])))
        #expect(!DiskSpace.isOutOfSpace(CocoaError(.fileWriteNoPermission)))
        #expect(!DiskSpace.isOutOfSpace(POSIXError(.EACCES)))
    }

    @Test("the full disk reason names what is free and what the save needs")
    func diskFullMessage() {
        let message = LibraryError.diskFull(needed: 2_000_000, free: 40_000_000).localizedDescription
        #expect(message.contains("almost full"))
        #expect(message.contains("40 MB is free"))
        #expect(message.contains("needs 2 MB plus 100 MB to spare"))
        #expect(message.contains("Free up some space, then save again."))
    }
}

@Suite("Host on a full disk")
struct HostDiskSpaceTests {
    func send(_ host: NativeHost, _ object: [String: Any]) throws -> [String: Any] {
        try Sample.jsonObject(host.handle(Sample.request(object)))
    }

    func error(_ response: [String: Any]) -> (code: String?, message: String?) {
        let error = response["error"] as? [String: Any]
        return (error?["code"] as? String, error?["message"] as? String)
    }

    @Test("a save that would not fit is write_failed with the reason, and nothing is written or counted")
    func refusesWhenFull() throws {
        let library = try TempLibrary()
        let host = library.host(freeSpace: { _ in 40_000_000 })
        let response = try send(host, ["type": "save", "save": Sample.saveObject(Sample.save(title: "No room"))])
        #expect(response["ok"] as? Bool == false)
        let (code, message) = error(response)
        #expect(code == "write_failed")
        #expect(message?.contains("almost full") == true)
        #expect(message?.contains("40 MB is free") == true)
        #expect(library.licence.load().savesMade == 0)
        #expect(library.store().load().items.count == 13)
    }

    @Test("the margin counts: a save fits only with 100 MB to spare after it")
    func margin() throws {
        let library = try TempLibrary()
        let screenshot = "data:image/png;base64," + (Sample.png + Data(count: 1_000_000)).base64EncodedString()
        let bytes = Int64(Sample.png.count + 1_000_000)
        let request: [String: Any] = ["type": "save", "save": try Sample.saveObject(Sample.save(title: "Edge")), "files": ["screenshot": screenshot]]
        let tight = library.host(freeSpace: { _ in bytes + DiskSpace.saveMargin - 1 })
        #expect(error(try send(tight, request)).code == "write_failed")
        let enough = library.host(freeSpace: { _ in bytes + DiskSpace.saveMargin })
        #expect(try send(enough, request)["ok"] as? Bool == true)
        #expect(library.licence.load().savesMade == 1)
    }

    @Test("saves go ahead with room to spare, or when the free space cannot be read")
    func savesWithRoom() throws {
        let library = try TempLibrary()
        let roomy = library.host(freeSpace: { _ in 412_000_000_000 })
        #expect(try send(roomy, ["type": "save", "save": Sample.saveObject(Sample.save(title: "Roomy"))])["ok"] as? Bool == true)
        var other = Sample.save(title: "Unknown disk")
        other.id = "01JD8Y3ZQK7V4W2N6P8R0S1T2W"
        let unknown = library.host(freeSpace: { _ in nil })
        #expect(try send(unknown, ["type": "save", "save": Sample.saveObject(other)])["ok"] as? Bool == true)
        #expect(library.licence.load().savesMade == 2)
    }

    @Test("a retry of a save already written still gets ok on a full disk")
    func retryOnFullDisk() throws {
        let library = try TempLibrary()
        let request: [String: Any] = ["type": "save", "save": try Sample.saveObject(Sample.save(title: "Once"))]
        let first = try send(library.host(), request)
        #expect(first["ok"] as? Bool == true)
        let retry = try send(library.host(freeSpace: { _ in 0 }), request)
        #expect(retry["ok"] as? Bool == true)
        #expect(retry["path"] as? String == first["path"] as? String)
        #expect(library.licence.load().savesMade == 1)
    }
}
