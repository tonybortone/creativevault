import Foundation

/// Every way the app adds a save goes through here, so each one is checked against the trial
/// and counted the same way as a save from Chrome (docs/spec.md, section 7): imports, posts
/// and duplicates. A save is counted only when it was written, and a save whose count could
/// not be stored is moved to the Trash again. Notes are the person's own writing and books
/// what they read, not saves of what they found: they are never counted and never need a
/// free save.
public struct CountedWrites: Sendable {
    public let store: LibraryStore
    public let licence: LicenceStore

    public init(store: LibraryStore, licence: LicenceStore) {
        self.store = store
        self.licence = licence
    }

    /// Whether a new save of this kind uses a free save. A note or a book never does.
    public static func countsAsSave(_ kind: SaveKind) -> Bool { kind != .note && kind != .book }

    /// Writes a new save and counts it.
    @discardableResult
    public func write(_ save: Save, files: SaveFilesPayload = SaveFilesPayload()) throws -> SavedItem {
        try licence.performSave(undo: undo) { try store.write(save, files: files) }
    }

    /// Copies a save. A copy is a new save, so it counts and needs a free save; a copy of a
    /// note or a book counts nothing.
    @discardableResult
    public func duplicate(_ item: SavedItem, now: Date = Date()) throws -> SavedItem {
        if !Self.countsAsSave(item.kind) { return try store.duplicate(item, now: now) }
        return try licence.performSave(undo: undo) { try store.duplicate(item, now: now) }
    }

    /// A new note, in a space or one of its folders. Not counted.
    @discardableResult
    public func createNote(inSpace space: String, subfolder: String? = nil, now: Date = Date()) throws -> SavedItem {
        try store.createNote(inSpace: space, subfolder: subfolder, now: now)
    }

    /// A new book, in a space or one of its folders. Not counted.
    @discardableResult
    public func createBook(_ draft: BookDraft, highlights: [Highlight] = [], inSpace space: String, subfolder: String? = nil, now: Date = Date()) throws -> SavedItem {
        try store.createBook(draft, highlights: highlights, inSpace: space, subfolder: subfolder, now: now)
    }

    /// Turns one file into a save. Returns nil, and counts nothing, when the file is not an
    /// image, icon, font or video, or could not be read.
    public func importFile(_ url: URL, into space: String, now: Date = Date()) throws -> SavedItem? {
        struct NothingWritten: Error {}
        do {
            return try licence.performSave(undo: undo) {
                guard let item = try store.importFiles([url], into: space, now: now).saved.first else { throw NothingWritten() }
                return item
            }
        } catch is NothingWritten {
            return nil
        }
    }

    /// Makes a board from the pictures of saves. A board is a new save, so it counts.
    @discardableResult
    public func createBoard(from items: [SavedItem], inSpace space: String, subfolder: String? = nil, title: String, now: Date = Date(), posters: MotionPosterCache? = nil) throws -> SavedItem {
        try licence.performSave(undo: undo) {
            try store.createBoard(from: items, inSpace: space, subfolder: subfolder, title: title, now: now, posters: posters)
        }
    }

    private var undo: (SavedItem) -> Void {
        { [store] item in _ = try? store.trash(item) }
    }
}
