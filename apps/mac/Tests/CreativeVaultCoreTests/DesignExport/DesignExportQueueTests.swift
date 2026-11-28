import Foundation
import Testing
@testable import CreativeVaultCore

/// Jobs that wait until the test lets them finish, and record what happened to them.
@MainActor
private final class HeldJobs {
    var started: [String] = []
    var cancelled: [String] = []
    private var gates: [String: CheckedContinuation<Void, Never>] = [:]

    func perform(_ item: SavedItem) async throws -> DesignExportCache.Entry {
        started.append(item.id)
        await withTaskCancellationHandler {
            await withCheckedContinuation { gates[item.id] = $0 }
        } onCancel: {
            Task { @MainActor in
                self.cancelled.append(item.id)
                self.release(item.id)
            }
        }
        try Task.checkCancellation()
        return Self.entry(for: item)
    }

    func release(_ id: String) {
        gates.removeValue(forKey: id)?.resume()
    }

    var held: [String] { Array(gates.keys) }

    static func entry(for item: SavedItem) -> DesignExportCache.Entry {
        let manifest = DesignExportCache.Manifest(generator: 1, fingerprint: item.id, source: .layers, file: "\(item.id).svg", webflow: false,
                                                  truncated: false, webflowTruncated: false, placeholders: 0, cropsUntrusted: false, dropped: [], made: Date())
        return DesignExportCache.Entry(manifest: manifest, dragFile: URL(fileURLWithPath: "/tmp/\(item.id).svg"), webflowFile: nil)
    }
}

@Suite("The queue of design export jobs")
@MainActor
struct DesignExportQueueTests {
    private func item(_ id: String) -> SavedItem {
        let save = Save(id: id, kind: .section, title: id, source: .init(url: "https://example.com", domain: "example.com"),
                        space: "inspiration", createdAt: Date(), files: Save.Files(html: "code/index.html"))
        return SavedItem(save: save, folderURL: URL(fileURLWithPath: "/tmp/\(id)", isDirectory: true), spaceFolder: "inspiration")
    }

    /// Lets the queue's tasks run until `condition` holds, for at most 2 seconds.
    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<400 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test("one job at a time; at most three wait, newest first, and a save is never in line twice")
    func warms() async {
        let jobs = HeldJobs()
        let queue = DesignExportQueue { try await jobs.perform($0) }
        queue.warm(item("a"))
        await settle { jobs.started == ["a"] }
        #expect(queue.runningID == "a")
        for id in ["b", "c", "d", "e"] { queue.warm(item(id)) }
        queue.warm(item("d"))
        queue.warm(item("a"))
        #expect(queue.pendingIDs == ["e", "d", "c"])
        jobs.release("a")
        await settle { jobs.started.count == 2 }
        #expect(jobs.started == ["a", "e"])
        jobs.release("e")
        await settle { jobs.started.count == 3 }
        jobs.release("d")
        await settle { jobs.started.count == 4 }
        jobs.release("c")
        await settle { queue.runningID == nil }
        #expect(jobs.started == ["a", "e", "d", "c"])
        #expect(jobs.cancelled.isEmpty)
    }

    @Test("a copy jumps the line and stops a running warm of another save")
    func copyPreempts() async throws {
        let jobs = HeldJobs()
        let queue = DesignExportQueue { try await jobs.perform($0) }
        queue.warm(item("warm"))
        queue.warm(item("later"))
        await settle { jobs.started == ["warm"] }
        let copy = Task { try await queue.make(item("copy")) }
        await settle { jobs.started.contains("copy") }
        #expect(jobs.cancelled == ["warm"])
        #expect(queue.runningID == "copy")
        #expect(queue.pendingIDs == ["later"])
        jobs.release("copy")
        let entry = try await copy.value
        #expect(entry.manifest.fingerprint == "copy")
        await settle { jobs.started.last == "later" }
        jobs.release("later")
        await settle { queue.runningID == nil }
        #expect(jobs.started == ["warm", "copy", "later"])
    }

    @Test("a copy of the save a warm is making waits for that warm")
    func copyJoinsWarm() async throws {
        let jobs = HeldJobs()
        let queue = DesignExportQueue { try await jobs.perform($0) }
        queue.warm(item("same"))
        await settle { jobs.held == ["same"] }
        let copy = Task { try await queue.make(item("same")) }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(jobs.cancelled.isEmpty)
        jobs.release("same")
        #expect(try await copy.value.manifest.fingerprint == "same")
        #expect(jobs.started == ["same"])
    }

    @Test("a copy never stops another copy, and a waiting warm of the same save becomes the copy")
    func copies() async throws {
        let jobs = HeldJobs()
        let queue = DesignExportQueue { try await jobs.perform($0) }
        let first = Task { try await queue.make(item("one")) }
        await settle { jobs.started == ["one"] }
        queue.warm(item("two"))
        queue.warm(item("three"))
        let second = Task { try await queue.make(item("two")) }
        await settle { queue.pendingIDs == ["two", "three"] }
        // Warms never push a copy out of the line.
        for id in ["w1", "w2", "w3", "w4"] { queue.warm(item(id)) }
        #expect(queue.pendingIDs.first == "two")
        #expect(queue.pendingIDs.count == DesignExportQueue.maxPending)
        jobs.release("one")
        _ = try await first.value
        await settle { jobs.started.count == 2 }
        #expect(jobs.started == ["one", "two"])
        #expect(jobs.cancelled.isEmpty)
        jobs.release("two")
        _ = try await second.value
        // The warms left in line run one by one.
        while let id = queue.runningID {
            await settle { jobs.held.contains(id) }
            jobs.release(id)
            await settle { queue.runningID != id }
        }
        #expect(jobs.started == ["one", "two", "w4", "w3"])
    }

    @Test("saves that went to the Trash leave the line, and a copy waiting for one ends")
    func trashed() async throws {
        let jobs = HeldJobs()
        let queue = DesignExportQueue { try await jobs.perform($0) }
        // A copy runs, so the second copy waits instead of stopping it.
        let running = Task { try await queue.make(item("running")) }
        await settle { jobs.held == ["running"] }
        queue.warm(item("gone"))
        queue.warm(item("kept"))
        let copy = Task { try await queue.make(item("copied")) }
        await settle { queue.pendingIDs == ["copied", "kept", "gone"] }
        queue.remove(ids: ["gone", "copied"])
        #expect(queue.pendingIDs == ["kept"])
        await #expect(throws: CancellationError.self) { _ = try await copy.value }
        jobs.release("running")
        _ = try await running.value
        await settle { jobs.held == ["kept"] }
        jobs.release("kept")
        await settle { queue.runningID == nil }
        #expect(jobs.started == ["running", "kept"])
    }
}
