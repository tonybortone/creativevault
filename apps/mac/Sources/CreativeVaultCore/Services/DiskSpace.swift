import Foundation

/// Free and total space on the disk that holds a folder, read from the disk itself.
/// The library has no size limit of its own: saves stop only when the disk is full.
public struct DiskSpace: Equatable, Sendable {
    /// The disk's name as the Finder shows it, like "Macintosh HD".
    public var volumeName: String
    /// Space macOS can give to files the user asked to keep, in bytes
    /// (`volumeAvailableCapacityForImportantUsage`, which counts purgeable space too).
    public var free: Int64
    public var total: Int64
    /// The disk is inside this Mac, not an external or network drive.
    public var isInternal: Bool

    public init(volumeName: String, free: Int64, total: Int64, isInternal: Bool = true) {
        self.volumeName = volumeName
        self.free = free
        self.total = total
        self.isInternal = isInternal
    }

    /// Below this much free space the app says the disk is almost full.
    public static let lowFreeBytes: Int64 = 5_000_000_000
    /// Or below this share of the disk.
    public static let lowFreeFraction = 0.05
    /// Room the host keeps free on top of a save's own size, so a save never fills the disk.
    public static let saveMargin: Int64 = 100_000_000

    /// Under 5 GB free, or under 5 percent of the disk free.
    public var isNearlyFull: Bool {
        free < Self.lowFreeBytes || (total > 0 && Double(free) < Double(total) * Self.lowFreeFraction)
    }

    /// How full the disk is, from 0 to 1.
    public var usedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(total - free) / Double(total)))
    }

    /// The share of the disk `bytes` take, from 0 to 1.
    public func fraction(of bytes: Int64) -> Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(bytes) / Double(total)))
    }

    /// Reads the disk that holds `url`. A folder that does not exist yet is looked up through
    /// its nearest existing parent. Nil when the disk cannot be read.
    public static func of(_ url: URL) -> DiskSpace? {
        let fm = FileManager.default
        var probe = url.standardizedFileURL
        while !fm.fileExists(atPath: probe.path) {
            let parent = probe.deletingLastPathComponent()
            if parent.path == probe.path { return nil }
            probe = parent
        }
        let keys: Set<URLResourceKey> = [
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
            .volumeTotalCapacityKey, .volumeLocalizedNameKey, .volumeNameKey, .volumeIsInternalKey,
        ]
        guard let values = try? probe.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0 else { return nil }
        let important = values.volumeAvailableCapacityForImportantUsage ?? 0
        let free = important > 0 ? important : Int64(values.volumeAvailableCapacity ?? 0)
        return DiskSpace(
            volumeName: values.volumeLocalizedName ?? values.volumeName ?? "this disk",
            free: free,
            total: Int64(total),
            isInternal: values.volumeIsInternal ?? true
        )
    }

    /// Bytes as the Finder writes them, like "3.2 GB".
    public static func text(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Whether an error is the disk running out of room during a write.
    public static func isOutOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError { return true }
        if error.domain == NSPOSIXErrorDomain && (error.code == Int(ENOSPC) || error.code == Int(EDQUOT)) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? Error { return isOutOfSpace(underlying) }
        return false
    }
}

/// How big a library is, and how much of it is on this Mac. In a synced library many saves may
/// still be in the cloud, so the full size and the room taken here differ.
public struct LibraryUsage: Equatable, Sendable {
    /// Every file's full size, wherever its contents are.
    public var totalBytes: Int64
    /// What takes room on this Mac (allocated size; a file not downloaded takes none).
    public var localBytes: Int64
    public var saves: Int
    /// Saves whose preview or screenshot is on this Mac (a save with neither counts as here).
    public var savesOnThisMac: Int

    public init(totalBytes: Int64 = 0, localBytes: Int64 = 0, saves: Int = 0, savesOnThisMac: Int = 0) {
        self.totalBytes = totalBytes
        self.localBytes = localBytes
        self.saves = saves
        self.savesOnThisMac = savesOnThisMac
    }
}
