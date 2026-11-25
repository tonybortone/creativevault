import Foundation

/// Notes in the library folder: a save folder with `save.json` and `note.md`, the Markdown and
/// the single truth of the text. Written through the same staged, coordinated paths as every
/// save, `note.md` first and `save.json` last.
extension LibraryStore {
    /// The address a note names as its source. Notes come from no website.
    public static let noteSourceURL = "file:note"

    /// A new, empty note in a space, or in one of its folders.
    @discardableResult
    public func createNote(inSpace space: String, subfolder: String? = nil, now: Date = Date()) throws -> SavedItem {
        let save = Save(
            id: ULID.make(date: now),
            kind: .note,
            title: NoteMarkdown.untitled,
            source: Save.Source(url: Self.noteSourceURL, domain: Self.localDomain),
            space: space,
            createdAt: now,
            editedAt: now
        )
        return try write(save, files: SaveFilesPayload(text: ""), subfolder: subfolder)
    }

    /// Writes a note's Markdown as the person types, then its `save.json`: the first line is
    /// the title, and `editedAt` is now.
    ///
    /// `expected` is the modification date of `note.md` when the editor last read or wrote it.
    /// When the file changed since (another Mac, through iCloud or Dropbox, or another app), the
    /// conflict rule of the library holds: the newest edit wins, which is this one, and the
    /// other version goes to the Trash as `note (older).md`, so nothing is lost.
    @discardableResult
    public func updateNote(_ item: SavedItem, markdown: String, expected: Date?, now: Date = Date()) throws -> SavedItem {
        guard item.kind == .note else { throw LibraryError.missingText }
        let text = TextFiles.normaliseLineEnds(Self.withoutByteOrderMark(markdown))
        if TextFiles.tooLong(text, for: .note) {
            throw LibraryError.textTooLong(name: item.title, limitMB: TextFiles.limit(for: .note) / 1_000_000)
        }
        let destination = item.folderURL.appendingPathComponent(TextFiles.note)
        let current = item.textURL ?? destination
        if let expected, fm.fileExists(atPath: current.path),
           abs(Self.modificationDate(current).timeIntervalSince(expected)) > 0.001 {
            try keepOlderVersion(of: current)
        }
        var save = item.save
        save.title = NoteMarkdown.title(of: text)
        save.editedAt = now
        var files = save.files ?? Save.Files()
        files.text = TextFiles.note
        save.files = files
        save.space = item.spaceFolder
        // A save that would not be written leaves the text file as it was.
        try save.validate()
        try place(text: text, at: destination)
        let updated = try rewrite(item, save)
        if current.standardizedFileURL.path != destination.standardizedFileURL.path, fm.fileExists(atPath: current.path) {
            try? FileCoordination.delete(current) { target in try fm.removeItem(at: target) }
        }
        return updated
    }

    /// A copy of the file in the Trash, named `note (older).md`, before it is written over.
    private func keepOlderVersion(of url: URL) throws {
        let staging = makeStaging()
        defer { staging.cleanUp() }
        try fm.createDirectory(at: staging.folder, withIntermediateDirectories: true)
        let name = (url.lastPathComponent as NSString).deletingPathExtension + " (older)." + url.pathExtension
        let copy = staging.folder.appendingPathComponent(name)
        try FileCoordination.read(url) { source in try fm.copyItem(at: source, to: copy) }
        _ = try trasher(copy)
    }
}

/// The shape of a card in the grid. A note is a square made only for notes; every other save
/// shows its picture at 16 by 10, with its name under it.
public enum CardShape: Equatable, Sendable {
    case picture, square

    public static func of(_ kind: SaveKind) -> CardShape {
        kind == .note ? .square : .picture
    }

    /// Width over height: of the whole card for a square, of the picture for the others.
    public var aspectRatio: Double {
        switch self {
        case .picture: 16.0 / 10.0
        case .square: 1
        }
    }

    /// How many lines of a note a square card shows under its title, by card size.
    public static func noteExcerptLines(for size: CardSize) -> Int {
        switch size {
        case .small: 3
        case .medium: 5
        case .large: 8
        }
    }
}
