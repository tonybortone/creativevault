import Foundation

/// The jobs that make design exports, one at a time. Warms (a hover, a selection, an open
/// detail, a new capture) wait in a short line, newest first: at most three wait, older ones
/// are dropped, and the same save is never in line twice. An explicit copy goes ahead of every
/// warm and stops a running warm of another save, so the person never waits behind work they
/// did not ask for.
///
/// What a job does is `perform`: in the app, the offscreen render for layers and the writes to
/// `DesignExportCache`. The checks before a warm (the cache, files not downloaded, Low Power
/// Mode) are the caller's.
@MainActor
public final class DesignExportQueue {
    public typealias Perform = @MainActor (SavedItem) async throws -> DesignExportCache.Entry

    /// How many jobs may wait.
    public static let maxPending = 3

    private final class Job {
        let item: SavedItem
        /// An explicit copy waits for it.
        var explicit = false
        var waiters: [CheckedContinuation<DesignExportCache.Entry, Error>] = []
        var task: Task<Void, Never>?

        init(item: SavedItem) { self.item = item }
    }

    private let perform: Perform
    /// Waiting jobs: explicit ones first, then warms, newest first.
    private var pending: [Job] = []
    private var current: Job?

    public init(perform: @escaping Perform) {
        self.perform = perform
    }

    /// The saves waiting, in the order they will run.
    public var pendingIDs: [String] { pending.map(\.item.id) }
    /// The save whose job runs now.
    public var runningID: String? { current?.item.id }

    /// Queues a warm, unless the same save is waiting or running already.
    public func warm(_ item: SavedItem) {
        guard current?.item.id != item.id, !pending.contains(where: { $0.item.id == item.id }) else { return }
        let index = pending.firstIndex { !$0.explicit } ?? pending.count
        pending.insert(Job(item: item), at: index)
        // Older warms give way; a job someone waits for never does.
        while pending.count > Self.maxPending, let oldest = pending.lastIndex(where: { !$0.explicit }) {
            pending.remove(at: oldest)
        }
        pump()
    }

    /// Makes the export of a save now, for a copy. It runs next, ahead of every warm, and a
    /// warm of another save that is running stops. A job already running for the same save
    /// is waited for instead of started again.
    public func make(_ item: SavedItem) async throws -> DesignExportCache.Entry {
        try await withCheckedThrowingContinuation { continuation in
            if let current, current.item.id == item.id {
                current.explicit = true
                current.waiters.append(continuation)
                return
            }
            let job: Job
            if let index = pending.firstIndex(where: { $0.item.id == item.id }) {
                job = pending.remove(at: index)
            } else {
                job = Job(item: item)
            }
            job.explicit = true
            job.waiters.append(continuation)
            pending.insert(job, at: 0)
            if let running = current, !running.explicit {
                running.task?.cancel()
                current = nil
            }
            pump()
        }
    }

    /// Drops the waiting jobs of saves that went to the Trash. A copy waiting for one of them
    /// ends with `CancellationError`. A job that already runs checks for itself.
    public func remove(ids: Set<String>) {
        let gone = pending.filter { ids.contains($0.item.id) }
        guard !gone.isEmpty else { return }
        pending.removeAll { ids.contains($0.item.id) }
        for job in gone {
            let waiters = job.waiters
            job.waiters = []
            for waiter in waiters { waiter.resume(throwing: CancellationError()) }
        }
    }

    private func pump() {
        guard current == nil, !pending.isEmpty else { return }
        let job = pending.removeFirst()
        current = job
        let perform = self.perform
        job.task = Task { @MainActor [weak self] in
            let result: Result<DesignExportCache.Entry, Error>
            do {
                result = .success(try await perform(job.item))
            } catch {
                result = .failure(error)
            }
            self?.finish(job, result)
        }
    }

    private func finish(_ job: Job, _ result: Result<DesignExportCache.Entry, Error>) {
        let waiters = job.waiters
        job.waiters = []
        for waiter in waiters { waiter.resume(with: result) }
        if current === job { current = nil }
        pump()
    }
}
