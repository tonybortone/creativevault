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
    }

    deinit { stop() }

    /// Starts watching. The handler is called on a background queue with the changed paths.
    /// Changes inside `.creativevault/` (the app cache) are ignored.
    public func start(_ handler: @escaping @Sendable ([String]) -> Void) {
        stop()
        self.handler = handler
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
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
        ) else { return }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    public func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// Runs on `queue`.
    private func receive(_ paths: [String]) {
        let relevant = paths.filter { !$0.contains("/.creativevault/") && !$0.hasSuffix("/.creativevault") && !$0.hasSuffix(".DS_Store") }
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
