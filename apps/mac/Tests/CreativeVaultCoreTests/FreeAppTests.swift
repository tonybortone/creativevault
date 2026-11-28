import Foundation
import Testing
@testable import CreativeVaultCore

/// CreativeVault is free and open source: no trial, no licence key and no limit on saves.
@Suite("Free and open source")
struct FreeAppTests {
    func send(_ host: NativeHost, _ object: [String: Any]) throws -> [String: Any] {
        try Sample.jsonObject(host.handle(Sample.request(object)))
    }

    /// A save with its own id, so each one is new.
    func save(_ n: Int) -> Save {
        var save = Sample.save(title: "Save \(n)")
        save.id = ULID.make(date: Sample.date.addingTimeInterval(Double(n)))
        return save
    }

    @Test("the host writes the 21st save and many more")
    func noLimit() throws {
        let library = try TempLibrary()
        let host = library.host()
        for n in 1...30 {
            let reply = try send(host, ["type": "save", "save": Sample.saveObject(save(n))])
            #expect(reply["ok"] as? Bool == true, "save \(n): \(reply)")
        }
        #expect(library.store().load().items.count == 13 + 30)
    }

    @Test("ping answers the version and the kinds, and no free saves count")
    func pingHasNoCount() throws {
        let library = try TempLibrary()
        let reply = try send(library.host(), ["type": "ping"])
        #expect(reply["ok"] as? Bool == true)
        #expect(Set(reply.keys) == ["ok", "version", "kinds"])
    }

    @Test("an older install's licence files change nothing, and stay where they are")
    func leftoversIgnored() throws {
        let library = try TempLibrary()
        let used = Data(#"{"savesMade":20,"licenceKey":"CV-TEST-KEY-0001"}"#.utf8)
        for name in ["licence.json", "licence-test.json"] {
            try used.write(to: library.support.appendingPathComponent(name))
        }
        try Data().write(to: library.support.appendingPathComponent("licence.lock"))
        let reply = try send(library.host(), ["type": "save", "save": Sample.saveObject(save(1))])
        #expect(reply["ok"] as? Bool == true, "\(reply)")
        // Never read, changed or deleted.
        for name in ["licence.json", "licence-test.json"] {
            #expect(try Data(contentsOf: library.support.appendingPathComponent(name)) == used)
        }
    }

    @Test("settings and the extension status written by an older app, with licence keys, still load")
    func oldSettingsDecode() throws {
        let library = try TempLibrary()
        let config = library.support.appendingPathComponent("config.json")
        try Data(#"{"libraryPath":"/Users/someone/Vault","setupComplete":true,"dismissedNotices":["privacy"],"licence":{"savesMade":20},"freeSavesLeft":0}"#.utf8).write(to: config)
        let loaded = AppConfigStore(url: config).load()
        #expect(loaded.libraryPath == "/Users/someone/Vault")
        #expect(loaded.setupComplete)
        #expect(loaded.dismissedNotices == ["privacy"])
        let status = library.support.appendingPathComponent("extension.json")
        try Data(#"{"lastSeen":"2026-11-13T10:00:00.000Z","shortcut":"⌃⇧C","freeSavesLeft":3,"trialEnded":true}"#.utf8).write(to: status)
        #expect(ExtensionStatus.load(from: status)?.shortcut == "⌃⇧C")
    }

    @Test("creativevault://licence is not a link the app answers, so the host refuses it")
    func noLicenceLink() throws {
        #expect(AppLink(url: try #require(URL(string: "creativevault://licence"))) == nil)
        let library = try TempLibrary()
        let opened = Recorder()
        let host = NativeHost(environment: HostEnvironment(
            libraryURL: { library.root },
            saveLock: library.saveLock,
            extensionStatusURL: library.support.appendingPathComponent("extension.json"),
            openURL: { opened.add($0.absoluteString); return true }
        ))
        let reply = try send(host, ["type": "open", "url": "creativevault://licence"])
        #expect((reply["error"] as? [String: Any])?["code"] as? String == "bad_request")
        #expect(opened.values.isEmpty)
    }

    @Test("the version comes from the app's Info.plist, and a bare build says development")
    func version() {
        #expect(AppVersion.string(from: ["CFBundleShortVersionString": "0.1.0"]) == "0.1.0")
        #expect(AppVersion.string(from: ["CFBundleShortVersionString": ""]) == "development")
        #expect(AppVersion.string(from: nil) == "development")
    }

    @Test("Settings › About names the licence, the copyright holder and where the code lives")
    func notices() {
        #expect(OpenSource.spdx == "GPL-3.0-or-later")
        #expect(OpenSource.notice == "Free and open source under the GNU GPL, version 3 or later. No warranty.")
        #expect(OpenSource.copyright == "Copyright \u{00A9} 2026 DesignCheer")
        #expect(OpenSource.sourceURL.absoluteString == "https://github.com/tonybortone/creativevault")
        #expect(OpenSource.authorURL.absoluteString == "https://github.com/tonybortone")
        #expect(OpenSource.authorHandle == "@tonybortone")
    }

    @Test("the host's error codes have no trial")
    func noTrialCode() {
        #expect(HostErrorCode(rawValue: "trial_ended") == nil)
    }
}

@Suite("Save lock")
struct SaveLockTests {
    @Test("saves of the same id at the same moment write one folder")
    func sameIDOnce() throws {
        let library = try TempLibrary()
        let store = library.store()
        let lock = library.saveLock
        let save = Sample.save(title: "Raced")
        let writes = Recorder()
        DispatchQueue.concurrentPerform(iterations: 8) { n in
            _ = try? lock.perform(existing: { store.existingSave(id: save.id, inSpace: save.space) }) {
                writes.add("\(n)")
                Thread.sleep(forTimeInterval: 0.005)
                return try store.write(save)
            }
        }
        #expect(writes.values.count == 1)
        #expect(store.load().items.filter { $0.id == save.id }.count == 1)
    }

    @Test("two hosts sending the same save at once both answer ok with the same path")
    func hostsRace() throws {
        let library = try TempLibrary()
        let request = try Sample.request(["type": "save", "save": Sample.saveObject(Sample.save(title: "Raced"))])
        let paths = Recorder()
        DispatchQueue.concurrentPerform(iterations: 6) { _ in
            let reply = (try? Sample.jsonObject(library.host().handle(request))) ?? [:]
            paths.add((reply["ok"] as? Bool == true ? reply["path"] as? String : nil) ?? "failed: \(reply)")
        }
        #expect(Set(paths.values).count == 1, "\(paths.values)")
        #expect(paths.values.allSatisfy { $0.hasPrefix("spaces/inspiration/") })
        #expect(library.store().load().items.filter { $0.id == Sample.save().id }.count == 1)
    }

    @Test("a lock that cannot be taken writes nothing and says what to do")
    func unavailable() throws {
        let library = try TempLibrary()
        // A folder where the lock file should be: it cannot be opened.
        let lock = SaveLock(url: library.support)
        var wrote = false
        #expect(throws: SaveLock.LockError.unavailable) { try lock.perform { wrote = true } }
        #expect(!wrote)
        #expect(SaveLock.LockError.unavailable.localizedDescription == "Couldn\u{2019}t save just now. Quit and reopen CreativeVault, then try again.")
    }

    @Test("a save sent to the host while the lock cannot be taken answers write_failed and writes no folder")
    func hostUnavailable() throws {
        let library = try TempLibrary()
        let root = library.root
        let before = try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted()
        // A folder where the lock file should be: it cannot be opened.
        let host = NativeHost(environment: HostEnvironment(
            libraryURL: { root },
            saveLock: SaveLock(url: library.support),
            extensionStatusURL: library.support.appendingPathComponent("extension.json"),
            trasher: library.trasher,
            freeSpace: { _ in 500_000_000_000 },
            probe: AlwaysLocalProbe(),
            location: { _ in LibraryLocation(kind: .thisMac) }
        ))
        var save = Sample.save(title: "Locked out")
        save.id = ULID.make(date: Sample.date.addingTimeInterval(99))
        let reply = try Sample.jsonObject(host.handle(Sample.request(["type": "save", "save": Sample.saveObject(save)])))
        #expect(reply["ok"] as? Bool == false, "\(reply)")
        let error = try #require(reply["error"] as? [String: Any])
        #expect(error["code"] as? String == "write_failed")
        #expect(error["message"] as? String == SaveLock.LockError.unavailable.localizedDescription)
        let items = library.store().load().items
        #expect(items.count == 13)
        #expect(!items.contains { $0.id == save.id })
        #expect(try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted() == before)
    }
}
