import Foundation

/// Copies of animation videos for Copy for AI, named after the save, so a chat shows
/// "Mara Pod shapes dev.mp4" and never "motion.mp4", and the PDF of a space (`SpaceForAI`). They live in Application Support
/// (`Clipboard/<save id>/<title>.<ext>`, `CREATIVEVAULT_SUPPORT_DIR` in debug builds), never in
/// the library. A copy is an APFS clone when the library is on the same volume, so it costs
/// no space. The same video is reused, and only the newest few copies are kept, so the folder
/// never grows.
public struct PasteCache: Sendable {
    /// How many copies stay. The one on the clipboard is always among them.
    public static let keep = 3

    public let folder: URL

    public init(support: URL = AppPaths.supportDirectory) {
        folder = support.appendingPathComponent("Clipboard", isDirectory: true)
    }

    /// A file name made from a title: letters, numbers, spaces and a little punctuation, at most
    /// 100 characters, `fallback` when nothing is left. The extension is kept as it is (.mp4,
    /// .webm, .svg).
    public static func fileName(_ title: String, extension ext: String, fallback: String = "Animation") -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " _-()&,'"))
        var name = String(String.UnicodeScalarView(title.unicodeScalars.map { allowed.contains($0) ? $0 : " " }))
        name = name.split(separator: " ").joined(separator: " ")
        if name.count > 100 { name = String(name.prefix(100)).trimmingCharacters(in: .whitespaces) }
        if name.isEmpty { name = fallback }
        let suffix = ext.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return suffix.isEmpty ? name : "\(name).\(suffix)"
    }

    /// The copy to paste for one save's video: reused while the video is unchanged, made again
    /// when it changed or the title did. Older copies beyond `keep` are removed.
    public func copy(of source: URL, id: String, title: String) throws -> URL {
        let files = FileManager.default
        let dir = folder.appendingPathComponent(Self.fileName(id, extension: ""), isDirectory: true)
        let target = dir.appendingPathComponent(Self.fileName(title, extension: source.pathExtension))
        try files.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in (try? files.contentsOfDirectory(atPath: dir.path)) ?? [] where name != target.lastPathComponent {
            try? files.removeItem(at: dir.appendingPathComponent(name))
        }
        if !Self.same(source, target) {
            try? files.removeItem(at: target)
            // A clone when the volume allows it, else a plain copy. Either keeps the dates.
            guard copyfile(source.path, target.path, nil, copyfile_flags_t(COPYFILE_CLONE)) == 0 else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: target.path])
            }
        }
        // The folder's date says when it was last used.
        try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: dir.path)
        prune(keeping: dir)
        return target
    }

    /// A file made for the clipboard (a space's PDF), named and kept like the video copies. A new
    /// one for the same `id` replaces the last.
    public func write(_ data: Data, id: String, title: String, extension ext: String) throws -> URL {
        let files = FileManager.default
        let dir = folder.appendingPathComponent(Self.fileName(id, extension: ""), isDirectory: true)
        let target = dir.appendingPathComponent(Self.fileName(title, extension: ext, fallback: "Space"))
        try files.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in (try? files.contentsOfDirectory(atPath: dir.path)) ?? [] where name != target.lastPathComponent {
            try? files.removeItem(at: dir.appendingPathComponent(name))
        }
        try data.write(to: target, options: .atomic)
        try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: dir.path)
        prune(keeping: dir)
        return target
    }

    /// The same size and the same modification date, read fresh from the disk.
    static func same(_ source: URL, _ copy: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let a = try? URL(fileURLWithPath: source.path).resourceValues(forKeys: keys),
              let b = try? URL(fileURLWithPath: copy.path).resourceValues(forKeys: keys),
              let first = a.contentModificationDate, let second = b.contentModificationDate else { return false }
        return a.fileSize == b.fileSize && abs(first.timeIntervalSince(second)) < 0.001
    }

    /// Removes all but the `keep` most recently used copies.
    func prune(keeping current: URL) {
        let files = FileManager.default
        guard let entries = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let dated = entries.map { url in
            (url, (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        let old = dated.sorted { $0.1 > $1.1 }.dropFirst(Self.keep)
        for (url, _) in old where url.standardizedFileURL != current.standardizedFileURL {
            try? files.removeItem(at: url)
        }
    }
}
