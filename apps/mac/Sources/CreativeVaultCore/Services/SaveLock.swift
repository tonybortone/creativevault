import Foundation

/// A lock file in Application Support around "is this save already there? if not, write it".
/// Chrome starts one host process per message, so a retried save can reach two hosts at once;
/// under this lock only one of them writes, and the other finds the save and answers with its
/// path. The app's own saves get fresh ids and need no lock. Nothing is counted: saving has no
/// limit.
public struct SaveLock: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// `save.lock` in Application Support, or in `CREATIVEVAULT_SUPPORT_DIR` for debug builds.
    public static func live() -> SaveLock {
        SaveLock(url: AppPaths.supportDirectory.appendingPathComponent("save.lock"))
    }

    public enum LockError: Error, Equatable, LocalizedError {
        case unavailable

        public var errorDescription: String? {
            "Couldn\u{2019}t save just now. Quit and reopen CreativeVault, then try again."
        }
    }

    /// Returns what `existing` finds, or else runs `write`, both under the lock. Nothing is
    /// written when the lock cannot be taken.
    @discardableResult
    public func perform<T>(existing: () -> T? = { nil }, _ write: () throws -> T) throws -> T {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            throw LockError.unavailable
        }
        let fd = open(url.path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { throw LockError.unavailable }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw LockError.unavailable }
        defer { flock(fd, LOCK_UN) }
        if let found = existing() { return found }
        return try write()
    }
}
