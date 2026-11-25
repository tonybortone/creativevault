import Foundation

/// The conflict versions iCloud keeps of a file changed on two Macs at once.
public protocol ConflictVersions: Sendable {
    /// `NSFileVersion.unresolvedConflictVersionsOfItem(at:)`, as (url, modification date).
    func conflicts(of url: URL) -> [(url: URL, modified: Date)]
    /// Puts `chosen` in place when given, marks every version resolved and removes the others.
    func resolve(_ url: URL, keeping chosen: URL?) throws
}

public struct SystemConflictVersions: ConflictVersions {
    public init() {}

    public func conflicts(of url: URL) -> [(url: URL, modified: Date)] {
        (NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).map { ($0.url, $0.modificationDate ?? .distantPast) }
    }

    public func resolve(_ url: URL, keeping chosen: URL?) throws {
        let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []
        if let chosen, let version = versions.first(where: { $0.url == chosen }) {
            try version.replaceItem(at: url, options: [])
        }
        for version in versions { version.isResolved = true }
        try NSFileVersion.removeOtherVersionsOfItem(at: url)
    }
}

/// Settles what two Macs changed at the same moment in a synced library: conflict copies of the
/// files CreativeVault rewrites (`save.json`, `space.json`, `library.json`, a prompt's or code
/// save's text, a board's cover), iCloud's conflict versions of the three JSON files, and a save
/// folder left twice with the same id. The newest change wins and the older one goes to the Trash;
/// nothing is deleted outright and nothing is shown. A book's `highlights.md` is the one file
/// merged instead: its copies' highlights are taken in, then the copies go to the Trash. Runs in the app only, never in the Chrome
/// host, on synced libraries only; the app runs it at most every 10 seconds, after a reload.
public struct SyncRepair: Sendable {
    /// What a run did, for tests.
    public struct Report: Equatable, Sendable {
        /// Conflict copies whose content became the file.
        public var promoted = 0
        /// Conflict copies moved to the Trash.
        public var trashed = 0
        /// Conflict copies not downloaded yet, asked for and left for the next run.
        public var requested = 0
        /// Files whose iCloud conflict versions were resolved.
        public var versionsResolved = 0
        /// Duplicate save folders moved to the Trash.
        public var duplicatesTrashed = 0
        /// Books whose `highlights.md` took in the highlights of another Mac's copy or version.
        public var merged = 0

        public init() {}
    }

    let store: LibraryStore
    let probe: any CloudFileProbe
    let versions: any ConflictVersions

    public init(store: LibraryStore, probe: any CloudFileProbe, versions: any ConflictVersions = SystemConflictVersions()) {
        self.store = store
        self.probe = probe
        self.versions = versions
    }

    public func run(_ snapshot: LibrarySnapshot) -> Report {
        var report = Report()
        guard store.location.isSynced else { return report }
        repair(store.manifestURL, as: .manifest, report: &report)
        for space in snapshot.spaces {
            repair(space.url.appendingPathComponent("space.json"), as: .space, report: &report)
        }
        for item in snapshot.items + snapshot.duplicates {
            repair(item.folderURL.appendingPathComponent("save.json"), as: .save(item.id), report: &report)
            if item.kind == .book {
                if let text = item.textURL { mergeHighlights(text, of: item, report: &report) }
                if item.save.files?.preview == TextFiles.bookCover {
                    repair(item.folderURL.appendingPathComponent(TextFiles.bookCover), as: .jpeg, report: &report)
                }
                continue
            }
            if let text = item.textURL { repair(text, as: .text, report: &report) }
            if item.kind == .board, item.save.files?.preview == TextFiles.cover {
                repair(item.folderURL.appendingPathComponent(TextFiles.cover), as: .jpeg, report: &report)
            }
        }
        trashDuplicates(snapshot, report: &report)
        return report
    }

    // MARK: Conflict copies

    /// What a file must be for one of its copies to take its place.
    enum Check: Equatable {
        case manifest, space, save(String), text, jpeg

        var hasVersions: Bool {
            switch self {
            case .manifest, .space, .save: true
            case .text, .jpeg: false
            }
        }
    }

    private func repair(_ url: URL, as check: Check, report: inout Report) {
        guard probe.state(of: url) == .local else { return }
        var copies: [(url: URL, date: Date)] = []
        for copy in Self.conflictCopies(of: url) {
            switch probe.state(of: copy) {
            case .local:
                // A copy that does not decode, fails validation or names another save stays.
                if isValid(copy, as: check) { copies.append((copy, LibraryStore.modificationDate(copy))) }
            case .notDownloaded, .downloading:
                probe.requestDownload(copy)
                report.requested += 1
            case .missing:
                continue
            }
        }
        if !copies.isEmpty {
            let current = LibraryStore.modificationDate(url)
            var losers = copies.map(\.url)
            // The newest wins; a tie keeps the file as it is, unwritten.
            if let newest = copies.max(by: { $0.date < $1.date }), newest.date > current,
               let older = promote(newest.url, over: url) {
                report.promoted += 1
                losers = losers.filter { $0 != newest.url } + [older]
            }
            for loser in losers where (try? store.trashCoordinated(loser)) != nil {
                report.trashed += 1
            }
        }
        if check.hasVersions, store.location.kind == .iCloudDrive {
            resolveVersions(of: url, as: check, report: &report)
        }
    }

    /// Puts the winning copy in the file's place in one step, keeping the file it replaces next to
    /// it as `<name> (older).<ext>`, which then goes to the Trash. Returns that older file.
    private func promote(_ copy: URL, over url: URL) -> URL? {
        let name = url.lastPathComponent
        let ext = (name as NSString).pathExtension
        let backup = (name as NSString).deletingPathExtension + " (older)" + (ext.isEmpty ? "" : ".\(ext)")
        var older: URL?
        try? FileCoordination.write(url) { target in
            _ = try FileManager.default.replaceItemAt(target, withItemAt: copy, backupItemName: backup, options: [.withoutDeletingBackupItem])
            older = target.deletingLastPathComponent().appendingPathComponent(backup)
        }
        return older.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    /// iCloud's own conflict versions follow the same rule, then are marked resolved.
    private func resolveVersions(of url: URL, as check: Check, report: inout Report) {
        let found = versions.conflicts(of: url)
        guard !found.isEmpty else { return }
        let current = LibraryStore.modificationDate(url)
        let newest = found.filter { isValid($0.url, as: check) }.max { $0.modified < $1.modified }
        let chosen = newest.flatMap { $0.modified > current ? $0.url : nil }
        if (try? versions.resolve(url, keeping: chosen)) != nil { report.versionsResolved += 1 }
    }

    /// Conflict copies next to `url`: iCloud Drive's `save 2.json`, Dropbox's
    /// `save (… conflicted copy …).json` in any case, and others' `save (1).json`. A save folder
    /// never holds another file like these, so they cannot catch a real file.
    static func conflictCopies(of url: URL) -> [URL] {
        let name = url.lastPathComponent
        let ext = (name as NSString).pathExtension
        let stem = NSRegularExpression.escapedPattern(for: (name as NSString).deletingPathExtension)
        let suffix = ext.isEmpty ? "" : "\\." + NSRegularExpression.escapedPattern(for: ext)
        let pattern = "^\(stem)( [0-9]+| \\([0-9]+\\)| \\(.*conflicted copy.*\\))\(suffix)$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let folder = url.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names
            .filter { $0 != name && regex.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
            .sorted()
            .map { folder.appendingPathComponent($0) }
    }

    private func isValid(_ url: URL, as check: Check) -> Bool {
        guard let data = try? read(url) else { return false }
        switch check {
        case .manifest:
            return (try? JSONDecoder().decode(LibraryManifest.self, from: data)) != nil
        case .space:
            return (try? JSONDecoder().decode(SpaceInfo.self, from: data)) != nil
        case .save(let id):
            guard let save = try? JSONDecoder().decode(Save.self, from: data), save.id == id else { return false }
            return (try? save.validate()) != nil
        case .text:
            return String(data: data, encoding: .utf8) != nil
        case .jpeg:
            return data.starts(with: [0xFF, 0xD8, 0xFF])
        }
    }

    private func read(_ url: URL) throws -> Data {
        var data = Data()
        try FileCoordination.read(url) { target in data = try Data(contentsOf: target) }
        return data
    }

    // MARK: A book's highlights

    /// Highlights only grow, so two Macs' copies of `highlights.md` are merged, never one
    /// thrown away: the file keeps its own, then takes in each copy's and each iCloud version's
    /// that it does not have (`HighlightMerge`), and the copies go to the Trash. A highlight
    /// deleted on one Mac while the other still had it comes back; nothing is ever lost.
    private func mergeHighlights(_ url: URL, of item: SavedItem, report: inout Report) {
        guard probe.state(of: url) == .local else { return }
        var others: [URL] = []
        for copy in Self.conflictCopies(of: url) {
            switch probe.state(of: copy) {
            case .local:
                if isValid(copy, as: .text) { others.append(copy) }
            case .notDownloaded, .downloading:
                probe.requestDownload(copy)
                report.requested += 1
            case .missing:
                continue
            }
        }
        let found = store.location.kind == .iCloudDrive ? versions.conflicts(of: url).map(\.url).filter { isValid($0, as: .text) } : []
        guard !others.isEmpty || !found.isEmpty, let data = try? read(url), data.count <= TextFiles.limit(for: .book) else { return }
        var highlights = HighlightsMarkdown.parse(String(decoding: data, as: UTF8.self))
        var changed = false
        for other in others + found {
            guard let copy = try? read(other), copy.count <= TextFiles.limit(for: .book) else { return }
            let merge = HighlightMerge.merge(HighlightsMarkdown.parse(String(decoding: copy, as: UTF8.self)), into: highlights)
            if merge.changed { highlights = merge.highlights; changed = true }
        }
        if changed {
            let markdown = HighlightsMarkdown.render(title: item.save.displayTitle, authors: item.save.book?.authorList ?? [], highlights: highlights)
            guard (try? store.place(text: markdown, at: url)) != nil else { return }
            report.merged += 1
        }
        for copy in others where (try? store.trashCoordinated(copy)) != nil {
            report.trashed += 1
        }
        if !found.isEmpty, (try? versions.resolve(url, keeping: nil)) != nil {
            report.versionsResolved += 1
        }
    }

    // MARK: The same save id in two folders

    /// A duplicate goes to the Trash only when both folders are fully on this Mac and hold the
    /// same files. Otherwise it stays hidden and is looked at again next run.
    private func trashDuplicates(_ snapshot: LibrarySnapshot, report: inout Report) {
        for duplicate in snapshot.duplicates {
            guard let kept = snapshot.items.first(where: { $0.id == duplicate.id }),
                  let mine = localFiles(in: kept.folderURL), let other = localFiles(in: duplicate.folderURL),
                  mine == other else { continue }
            if (try? store.trashCoordinated(duplicate.folderURL)) != nil { report.duplicatesTrashed += 1 }
        }
    }

    /// The paths of every file in a save folder, or nil when one is not on this Mac.
    private func localFiles(in folder: URL) -> Set<String>? {
        var paths: Set<String> = []
        let base = folder.standardizedFileURL.path + "/"
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [])
        while let url = enumerator?.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true, url.lastPathComponent != ".DS_Store" else { continue }
            guard probe.state(of: url) == .local else { return nil }
            paths.insert(String(url.standardizedFileURL.path.dropFirst(base.count)))
        }
        return paths
    }
}
