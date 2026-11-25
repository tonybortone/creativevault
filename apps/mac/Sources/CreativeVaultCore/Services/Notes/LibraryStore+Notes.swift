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
    /// The note is written where it is now: when it was moved, or its space or folder renamed,
    /// since the editor read it, it is found again by its id. A note no longer in the library
    /// (moved to the Trash) throws `notFound`, and no folder is made for it again.
    ///
    /// `expected` is the modification date of `note.md` when the editor last read or wrote it.
    /// When the file changed since (another Mac, through iCloud or Dropbox, or another app), the
    /// conflict rule of the library holds: the newest edit wins, which is this one, and the
    /// other version goes to the Trash under its own title, `<title> (older).md`, so nothing is
    /// lost. `keptOlder` hears the name it has there.
    @discardableResult
    public func updateNote(_ item: SavedItem, markdown: String, expected: Date?, now: Date = Date(), keptOlder: ((String) -> Void)? = nil) throws -> SavedItem {
        guard item.kind == .note else { throw LibraryError.missingText }
        let text = TextFiles.normaliseLineEnds(Self.withoutByteOrderMark(markdown))
        if TextFiles.tooLong(text, for: .note) {
            throw LibraryError.textTooLong(name: item.title, limitMB: TextFiles.limit(for: .note) / 1_000_000)
        }
        guard let item = locate(item) else { throw LibraryError.notFound(item.title) }
        let destination = item.folderURL.appendingPathComponent(TextFiles.note)
        let current = item.textURL ?? destination
        if let expected, fm.fileExists(atPath: current.path),
           abs(Self.modificationDate(current).timeIntervalSince(expected)) > 0.001 {
            let name = try keepOlderVersion(of: current)
            keptOlder?(name)
        }
        var save = item.save
        save.title = NoteMarkdown.title(of: text)
        // The date as save.json holds it, so the editor reads back the very date it wrote.
        save.editedAt = ISODate.parse(ISODate.format(now)) ?? now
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

    /// The save where it is now: its own folder while that still holds it, else the folder
    /// with its id in any space (moved, or its space or folder renamed). Nil when it is in
    /// none: in the Trash, or removed.
    public func locate(_ item: SavedItem) -> SavedItem? {
        let json = item.folderURL.appendingPathComponent("save.json")
        if fm.fileExists(atPath: json.path), let save = try? JSONFiles.read(Save.self, from: json), save.id == item.id {
            var here = item
            here.save = save
            return here
        }
        for space in directories(in: spacesURL).map(\.lastPathComponent) {
            if let found = existingSave(id: item.id, inSpace: space) { return found }
        }
        return nil
    }

    /// Whether `note.md` changed since the editor read or wrote it at `since`: written on
    /// another Mac or in another app. The editor shows that version before typing over it.
    public func noteChangedOnDisk(_ item: SavedItem, since: Date?) -> Bool {
        guard let since, let url = locate(item)?.textURL, fm.fileExists(atPath: url.path) else { return false }
        return abs(Self.modificationDate(url).timeIntervalSince(since)) > 0.001
    }

    /// Whether `note.md` is larger than a note holds (1 MB), as a file written in another
    /// app can be. Such a note is never opened for editing, so it is never cut short.
    public func noteIsTooLong(_ item: SavedItem) -> Bool {
        guard let url = item.textURL,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return false }
        return size > TextFiles.limit(for: .note)
    }

    /// Text the editor could not save, kept in the Trash as `<title> (not saved).md` so it is
    /// never lost. Returns the name it has there.
    @discardableResult
    public func keepUnsavedNote(markdown: String) throws -> String {
        try keepInTrash(Data(markdown.utf8), name: Self.noteFileName(NoteMarkdown.title(of: markdown), note: "not saved"))
    }

    /// The folder of a note named after its title, as every save's folder is named after its
    /// title: a note starts as "New note" and gets its name when it closes. Nothing changes
    /// while the name already fits, or while the note has no words.
    @discardableResult
    public func settleNoteFolder(_ item: SavedItem) throws -> SavedItem {
        guard item.kind == .note, let item = locate(item) else { return item }
        let title = item.save.title
        guard title != NoteMarkdown.untitled else { return item }
        let name = FolderNames.saveFolder(title: title, id: item.id, date: item.createdAt)
        let currentName = item.folderURL.lastPathComponent
        if currentName == name || currentName.hasPrefix(name + "-") { return item }
        let destination = uniqueURL(in: item.folderURL.deletingLastPathComponent(), name: name)
        try FileCoordination.move(from: item.folderURL, to: destination) { from, to in try fm.moveItem(at: from, to: to) }
        var moved = item
        moved.folderURL = destination
        return moved
    }

    /// A copy of the file in the Trash under its note's title, `<title> (older).md`, before it
    /// is written over.
    private func keepOlderVersion(of url: URL) throws -> String {
        var data = Data()
        try FileCoordination.read(url) { source in data = try Data(contentsOf: source) }
        let older = String(decoding: data, as: UTF8.self)
        return try keepInTrash(data, name: Self.noteFileName(NoteMarkdown.title(of: older), note: "older"))
    }

    private func keepInTrash(_ data: Data, name: String) throws -> String {
        let staging = makeStaging()
        defer { staging.cleanUp() }
        try fm.createDirectory(at: staging.folder, withIntermediateDirectories: true)
        let copy = staging.folder.appendingPathComponent(name)
        try data.write(to: copy)
        let trashed = try trasher(copy)
        return trashed?.lastPathComponent ?? name
    }

    /// "Plan for Lisbon (older).md": the title with no characters a file name cannot hold.
    static func noteFileName(_ title: String, note: String) -> String {
        let cleaned = title.unicodeScalars.map { scalar -> String in
            CharacterSet(charactersIn: "/:\\\0").contains(scalar) || CharacterSet.controlCharacters.contains(scalar) ? " " : String(scalar)
        }.joined()
        let words = cleaned.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        let base = words.isEmpty ? NoteMarkdown.untitled : String(words.prefix(80))
        return "\(base) (\(note)).md"
    }
}

/// The shape of a card in the grid. A note is a square made only for notes, a book a portrait
/// cover at 2 by 3; every other save shows its picture at 16 by 10, with its name under it.
public enum CardShape: Equatable, Sendable {
    case picture, square, portrait

    public static func of(_ kind: SaveKind) -> CardShape {
        switch kind {
        case .note: .square
        case .book: .portrait
        default: .picture
        }
    }

    /// Width over height: of the whole card for a square, of the picture for the others.
    public var aspectRatio: Double {
        switch self {
        case .picture: 16.0 / 10.0
        case .square: 1
        case .portrait: 2.0 / 3.0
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
