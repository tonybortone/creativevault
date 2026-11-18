import CoreServices
import Foundation

/// Watches the library folder with FSEvents, so changes made in Finder,
/// by the messaging host or on another Mac (iCloud) appear live.
/// Events are coalesced: the handler runs once per burst, after `latency`.
public final class FolderWatcher: @unchecked Sendable {
    public let url: URL
    public let latency: TimeInterval
    private let queue = DispatchQueue(label: "com.designcheer.creativevault.watcher")
    private var stream: FSEventStreamRef?
    private var handler: (@Sendable ([String]) -> Void)?
    private var pending: [String] = []
    private var flushScheduled = false

    public init(url: URL, latency: TimeInterval = 0.3) {
        self.url = url
        self.latency = latency
        queue.setSpecific(key: Self.queueKey, value: true)
    }

    deinit { stop() }

    /// Starts watching. The handler is called on a background queue with the changed paths.
    /// Changes inside `.creativevault/`, Dropbox's own folders and `Icon\r` are ignored (`isIgnored`).
    public func start(_ handler: @escaping @Sendable ([String]) -> Void) {
        stop()
        self.handler = handler
        var context = FSEventStreamContext(
            version: 0,
            // The stream keeps the watcher alive until stop() releases the stream.
            info: Unmanaged.passRetained(self).toOpaque(),
            retain: nil,
            release: { info in
                guard let info else { return }
                Unmanaged<FolderWatcher>.fromOpaque(info).release()
            },
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let array = unsafeBitCast(paths, to: NSArray.self)
            let changed = (0..<count).compactMap { array[$0] as? String }
            watcher.receive(changed)
        }
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot)
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.05,
            flags
        ) else {
            Unmanaged.passUnretained(self).release()
            return
        }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    /// Stops on the watcher's queue, so no FSEvents callback that uses the
    /// unretained `self` can still be running when this returns.
    public func stop() {
        let teardown = {
            guard let stream = self.stream else { return }
            self.stream = nil
            self.handler = nil
            self.pending = []
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        if DispatchQueue.getSpecific(key: Self.queueKey) != nil {
            teardown()
        } else {
            queue.sync(execute: teardown)
        }
    }

    private static let queueKey = DispatchSpecificKey<Bool>()

    /// Changes no one needs to see: the old in library cache (`.creativevault`), Dropbox's own
    /// folders (`.dropbox`, `.dropbox.cache`), Finder's custom icon file (`Icon\r`) and `.DS_Store`.
    static func isIgnored(_ path: String) -> Bool {
        for folder in ["/.creativevault", "/.dropbox", "/.dropbox.cache"] {
            if path.contains(folder + "/") || path.hasSuffix(folder) { return true }
        }
        return path.hasSuffix(".DS_Store") || path.hasSuffix("/Icon\r")
    }

    /// Runs on `queue`.
    private func receive(_ paths: [String]) {
        let relevant = paths.filter { !Self.isIgnored($0) }
        guard !relevant.isEmpty else { return }
        pending.append(contentsOf: relevant)
        guard !flushScheduled else { return }
        flushScheduled = true
        queue.asyncAfter(deadline: .now() + latency) { [weak self] in
            guard let self else { return }
            let batch = self.pending
            self.pending = []
            self.flushScheduled = false
            self.handler?(batch)
        }
    }
}
