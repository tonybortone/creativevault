import Darwin
import Foundation

/// Whether a file in a synced library is on this Mac yet. Asking never reads the file's contents,
/// so a file iCloud or Dropbox has not downloaded is never fetched by looking at it.
public enum CloudFileState: Equatable, Sendable { case local, notDownloaded, downloading, missing }

public protocol CloudFileProbe: Sendable {
    func state(of url: URL) -> CloudFileState
    /// Starts a download without blocking. Calling it twice for the same file does nothing more.
    func requestDownload(_ url: URL)
}

/// The real probe: iCloud's download status when the file has one, else the `SF_DATALESS` flag
/// File Provider sets on a file whose contents are not here (Dropbox and others).
public final class SystemCloudFileProbe: CloudFileProbe, @unchecked Sendable {
    public static let shared = SystemCloudFileProbe()

    /// `SF_DATALESS` from `<sys/stat.h>`: the file's contents are not on this Mac.
    static let datalessFlag: UInt32 = 0x4000_0000

    private let lock = NSLock()
    private var reading: Set<String> = []
    private let queue = DispatchQueue(label: "com.designcheer.creativevault.cloud-fetch", qos: .utility, attributes: .concurrent)
    /// At most two coordinated reads at once.
    private let slots = DispatchSemaphore(value: 2)

    public init() {}

    public func state(of url: URL) -> CloudFileState {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            // Older iCloud shows a file it has not downloaded as `.<name>.icloud`.
            let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
            return FileManager.default.fileExists(atPath: placeholder.path) ? .notDownloaded : .missing
        }
        if let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey]),
           let status = values.ubiquitousItemDownloadingStatus {
            if status == .notDownloaded { return values.ubiquitousItemIsDownloading == true ? .downloading : .notDownloaded }
            return .local
        }
        if info.st_flags & Self.datalessFlag != 0 { return .notDownloaded }
        return .local
    }

    /// `startDownloadingUbiquitousItem`; a provider that does not take it gets a coordinated read
    /// of one byte on a utility queue instead, which makes File Provider fetch the file. Never on
    /// the main thread, at most two at once, each file once while in flight.
    public func requestDownload(_ url: URL) {
        do {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
        } catch {
            fetchByReading(url)
        }
    }

    private func fetchByReading(_ url: URL) {
        let key = url.standardizedFileURL.path
        lock.lock()
        let fresh = reading.insert(key).inserted
        lock.unlock()
        guard fresh else { return }
        queue.async { [self] in
            slots.wait()
            defer {
                slots.signal()
                lock.lock()
                reading.remove(key)
                lock.unlock()
            }
            var error: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &error) { readable in
                if let handle = try? FileHandle(forReadingFrom: readable) {
                    _ = try? handle.read(upToCount: 1)
                    try? handle.close()
                }
            }
        }
    }
}

/// Every file is on this Mac and nothing is requested. Tests and libraries known to be local.
public struct AlwaysLocalProbe: CloudFileProbe {
    public init() {}
    public func state(of url: URL) -> CloudFileState {
        FileManager.default.fileExists(atPath: url.path) ? .local : .missing
    }
    public func requestDownload(_ url: URL) {}
}
