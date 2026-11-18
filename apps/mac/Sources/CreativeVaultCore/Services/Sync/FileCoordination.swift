import Foundation

/// Every write to a library goes through `NSFileCoordinator`, so iCloud Drive, Dropbox and any
/// other process presenting the folder see a change as one step and can stage its upload. Local
/// libraries too, so every library behaves the same in the app and the Chrome host.
///
/// An error thrown by `body` (`LibraryError.diskFull`, `.folderExists`) reaches the caller
/// unchanged. Only the coordinator's own error, when `body` never ran, becomes
/// `LibraryError.writeFailed`. Never call one of these inside another's `body`: two coordinators
/// on one thread can wait on each other.
enum FileCoordination {
    static func write(_ url: URL, options: NSFileCoordinator.WritingOptions = .forReplacing, _ body: (URL) throws -> Void) throws {
        var coordinatorError: NSError?
        var bodyError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: options, error: &coordinatorError) { target in
            do { try body(target) } catch { bodyError = error }
        }
        try finish(url, bodyError, coordinatorError)
    }

    /// A move or rename, reported to presenters of both places.
    static func move(from source: URL, to destination: URL, _ body: (URL, URL) throws -> Void) throws {
        var coordinatorError: NSError?
        var bodyError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: source, options: .forMoving, writingItemAt: destination, options: .forReplacing, error: &coordinatorError) { from, to in
            do {
                coordinator.item(at: from, willMoveTo: to)
                try body(from, to)
                coordinator.item(at: from, didMoveTo: to)
            } catch {
                bodyError = error
            }
        }
        try finish(source, bodyError, coordinatorError)
    }

    static func delete(_ url: URL, _ body: (URL) throws -> Void) throws {
        try write(url, options: .forDeleting, body)
    }

    /// Used by `SyncRepair` only. Library reads stay uncoordinated: every JSON write is atomic,
    /// and only files on this Mac are read.
    static func read(_ url: URL, _ body: (URL) throws -> Void) throws {
        var coordinatorError: NSError?
        var bodyError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinatorError) { target in
            do { try body(target) } catch { bodyError = error }
        }
        try finish(url, bodyError, coordinatorError)
    }

    private static func finish(_ url: URL, _ bodyError: Error?, _ coordinatorError: NSError?) throws {
        if let bodyError { throw bodyError }
        if coordinatorError != nil { throw LibraryError.writeFailed(url.lastPathComponent) }
    }
}
