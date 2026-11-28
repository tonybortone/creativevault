import Foundation

/// A result a prompt lost, kept so Undo can put it back where it was.
public struct RemovedFile: Sendable, Hashable {
    /// Its path in the save, `results/<n>.<ext>`.
    public var path: String
    /// Its place in `files.results`.
    public var index: Int
    /// Where the Trash put it. Nil when the file was already gone: Undo puts back the entry.
    public var trashed: URL?
}

/// A picture a board lost, with its whole entry: caption, source, size and place.
public struct RemovedBoardImage: Sendable, Hashable {
    public var entry: Save.BoardInfo.Item
    public var index: Int
    /// Nil when the picture's file was already gone: Undo puts back the entry.
    public var trashed: URL?
}

/// The text, results and board pictures of prompt, code and board saves
/// (`save-kinds.md` 4.1). Every change rewrites `save.json` last, inside the save folder only.
/// Files are staged outside the library on the same volume and moved in whole, so the folder
/// watcher and iCloud never see half a file.
extension LibraryStore {
    // MARK: Reading

    /// The whole text of a prompt or a code save, up to its kind's limit (1 MB or 2 MB), not
    /// `readText`'s 512 KB. Every path that needs the text reads it here; only the card
    /// excerpt reads less.
    /// A text not downloaded yet is requested and nil comes back at once (`readText`).
    public func readSaveText(_ item: SavedItem) -> String? {
        guard let url = item.textURL else { return nil }
        // A save changed between kinds keeps its text whole: read up to the larger limit.
        let limit = max(TextFiles.limit(for: item.kind), item.save.code != nil ? Save.Limits.codeText : 0)
        return readText(url, limit: limit).map(Self.withoutByteOrderMark)
    }

    /// The modification date of a save's text file, read when editing starts.
    public func textModificationDate(_ item: SavedItem) -> Date? {
        item.textURL.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
    }

    // MARK: Writing a new save's files

    /// The text, results and board pictures of a new save, from `write(_:files:subfolder:)`.
    func writeKindFiles(_ save: inout Save, written: inout Save.Files, files: SaveFilesPayload, in folder: URL) throws {
        switch save.kind {
        case .prompt, .code:
            guard let raw = files.text else { return }
            let text = TextFiles.normaliseLineEnds(Self.withoutByteOrderMark(raw))
            if save.kind == .code {
                var code = save.code ?? Save.CodeInfo()
                if code.language == nil { code.language = CodeLanguage.plainText }
                code.lines = TextFiles.lineCount(text)
                save.code = code
            }
            guard let path = TextFiles.path(for: save) else { return }
            try writeText(text, to: folder.appendingPathComponent(path))
            written.text = path
            guard save.kind == .prompt, !files.results.isEmpty else { return }
            var prompt = save.prompt ?? Save.PromptInfo()
            var number = 1
            var paths: [String] = []
            try fm.createDirectory(at: folder.appendingPathComponent(TextFiles.resultsFolder, isDirectory: true), withIntermediateDirectories: true)
            for blob in files.results.prefix(Save.Limits.results) {
                let path = "\(TextFiles.resultsFolder)/\(number).\(safeExtension(blob.fileExtension, fallback: "png"))"
                try blob.write(to: folder.appendingPathComponent(path))
                paths.append(path)
                number += 1
            }
            prompt.nextResult = number
            save.prompt = prompt
            written.results = paths
            // An older app shows the first result on the card, with no copy made.
            if written.preview == nil { written.preview = paths.first(where: TextFiles.isPicture) }
        case .board:
            var board = save.board ?? Save.BoardInfo()
            board.items = []
            var number = 1
            if !files.board.isEmpty {
                try fm.createDirectory(at: folder.appendingPathComponent(TextFiles.boardFolder, isDirectory: true), withIntermediateDirectories: true)
            }
            for image in files.board.prefix(Save.Limits.boardItems) {
                let path = "\(TextFiles.boardFolder)/\(number).\(safeExtension(image.blob.fileExtension, fallback: "png"))"
                let url = folder.appendingPathComponent(path)
                try image.blob.write(to: url)
                board.items.append(Self.boardItem(image, file: path, at: url))
                number += 1
            }
            board.nextNumber = number
            save.board = board
            if let cover = BoardCover.render(images: board.items.prefix(4).map { folder.appendingPathComponent($0.file) }) {
                try cover.write(to: folder.appendingPathComponent(TextFiles.cover))
                written.preview = TextFiles.cover
            }
        case .note:
            // A new note may be empty: its first words come once the person types.
            let text = TextFiles.normaliseLineEnds(Self.withoutByteOrderMark(files.text ?? ""))
            try writeText(text, to: folder.appendingPathComponent(TextFiles.note))
            written.text = TextFiles.note
        case .book:
            // The highlights, never missing: a new book has at least its header.
            let header = HighlightsMarkdown.render(title: save.displayTitle, authors: save.book?.authorList ?? [], highlights: [])
            let text = TextFiles.normaliseLineEnds(Self.withoutByteOrderMark(files.text ?? header))
            if TextFiles.tooLong(text, for: .book) {
                throw LibraryError.textTooLong(name: save.displayTitle, limitMB: TextFiles.limit(for: .book) / 1_000_000)
            }
            try writeText(text, to: folder.appendingPathComponent(TextFiles.highlights))
            written.text = TextFiles.highlights
            if let cover = files.bookCover.flatMap(BookCover.jpeg(from:)) {
                try cover.write(to: folder.appendingPathComponent(TextFiles.bookCover))
                written.preview = TextFiles.bookCover
            }
        default:
            return
        }
    }

    // MARK: Editing the text

    /// Writes new text, and the save that goes with it (settings, format). Throws
    /// `changedElsewhere` when the text file's modification date is not `expected`. A new
    /// name (the format or language changed) is moved in first, then `save.json` points at
    /// it, then the old file goes; a stray old file is removed on the next edit.
    @discardableResult
    public func updateText(_ item: SavedItem, text: String, with save: Save, expected: Date?) throws -> SavedItem {
        guard item.kind == .prompt || item.kind == .code else { throw LibraryError.missingText }
        let normal = TextFiles.normaliseLineEnds(text)
        guard !normal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw LibraryError.missingText }
        if TextFiles.tooLong(normal, for: item.kind) {
            throw LibraryError.textTooLong(name: item.title, limitMB: TextFiles.limit(for: item.kind) / 1_000_000)
        }
        let current = item.textURL
        if let expected, let current {
            let date = (try? current.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, abs(date.timeIntervalSince(expected)) > 0.001 { throw LibraryError.changedElsewhere }
        }
        var save = merged(save, into: item)
        if save.kind == .code { save.code?.lines = TextFiles.lineCount(normal) }
        guard let path = TextFiles.path(for: save) else { throw LibraryError.missingText }
        let destination = item.folderURL.appendingPathComponent(path)
        var files = save.files ?? Save.Files()
        files.text = path
        save.files = files
        save.space = item.spaceFolder
        // A save that would not be written leaves the text file as it was.
        try save.validate()
        try place(text: normal, at: destination)
        let updated = try rewrite(item, save)
        if let current, current.standardizedFileURL.path != destination.standardizedFileURL.path {
            try? FileCoordination.delete(current) { target in try fm.removeItem(at: target) }
        }
        removeStrayTexts(of: updated)
        return updated
    }

    /// Plain text or Markdown: `prompt.txt` and `prompt.md` swap names.
    @discardableResult
    public func setFormat(_ item: SavedItem, to format: TextFormat) throws -> SavedItem {
        guard item.kind == .prompt else { return item }
        var save = item.save
        var prompt = save.prompt ?? Save.PromptInfo()
        prompt.format = format.rawValue
        save.prompt = prompt
        return try renameText(item, save: save)
    }

    /// The language of a code save, chosen by the user: `code/snippet.<old>` becomes
    /// `code/snippet.<new>`, and `code.fileName` stays.
    @discardableResult
    public func setLanguage(_ item: SavedItem, to language: String) throws -> SavedItem {
        guard item.kind == .code else { return item }
        guard Save.isLanguageID(language) else { throw SaveValidationError.badLanguage(language) }
        var save = item.save
        var code = save.code ?? Save.CodeInfo()
        code.language = language
        code.languageFrom = "user"
        save.code = code
        return try renameText(item, save: save)
    }

    /// Change to Code and Change to Prompt. The other kind's object stays, unused, so
    /// changing back brings the tool, settings, variables and language back. Results stay;
    /// `files.preview` goes on the way to code and comes back on the way to a prompt.
    @discardableResult
    public func convertText(_ item: SavedItem, to kind: SaveKind) throws -> SavedItem {
        let textKinds: [SaveKind] = [.prompt, .code]
        guard textKinds.contains(kind), textKinds.contains(item.kind), kind != item.kind else { return item }
        let text = readSaveText(item) ?? ""
        if TextFiles.tooLong(text, for: kind) {
            throw LibraryError.textTooLong(name: item.title, limitMB: TextFiles.limit(for: kind) / 1_000_000)
        }
        var save = item.save
        save.kind = kind
        var files = save.files ?? Save.Files()
        if kind == .code {
            var code = save.code ?? Save.CodeInfo(language: CodeLanguage.detectLanguage(text), languageFrom: "detected")
            code.lines = TextFiles.lineCount(text)
            save.code = code
            files.preview = nil
        } else {
            if save.prompt == nil {
                let markdown = item.save.code?.language == "markdown"
                var prompt = Save.PromptInfo(format: markdown ? TextFormat.markdown.rawValue : TextFormat.text.rawValue)
                if let skill = PromptText.skill(in: text) {
                    prompt.format = TextFormat.markdown.rawValue
                    prompt.skill = skill
                    prompt.tool = PromptTool.claude.rawValue
                }
                save.prompt = prompt
            }
            files.preview = Self.firstPicture(files.results)
        }
        save.files = files.isEmpty ? nil : files
        return try renameText(item, save: save)
    }

    // MARK: Results

    /// Copies pictures in as results, never moving them: images only, at most 12 in all,
    /// numbered from `prompt.nextResult`. A number whose file is already on disk (another Mac's
    /// result, not yet in this save.json) is skipped, never replaced.
    @discardableResult
    public func addResults(_ item: SavedItem, files urls: [URL]) throws -> SavedItem {
        guard item.kind == .prompt else { return item }
        var save = item.save
        var files = save.files ?? Save.Files()
        var paths = files.results ?? []
        var number = Self.nextNumber(save.prompt?.nextResult, paths)
        let pictures = urls.filter { ImportKind.of($0) == .image }.prefix(max(0, Save.Limits.results - paths.count))
        guard !pictures.isEmpty else { return item }
        let taken = takenNumbers(in: item.folderURL.appendingPathComponent(TextFiles.resultsFolder, isDirectory: true))
        for url in pictures {
            while taken.contains(number) { number += 1 }
            let path = "\(TextFiles.resultsFolder)/\(number).\(safeExtension(url.pathExtension, fallback: "png"))"
            try place(copyOf: url, at: item.folderURL.appendingPathComponent(path))
            paths.append(path)
            number += 1
        }
        files.results = paths
        files.preview = Self.firstPicture(paths)
        save.files = files
        var prompt = save.prompt ?? Save.PromptInfo()
        prompt.nextResult = number
        save.prompt = prompt
        return try rewrite(item, save)
    }

    /// Moves a result to the Trash, for Undo with `restoreResult`. The new save is checked
    /// first, so a refusal leaves the file where it is. A result whose file is already gone
    /// still comes off the list.
    public func removeResult(_ item: SavedItem, path: String) throws -> (item: SavedItem, removed: RemovedFile) {
        var save = item.save
        var files = save.files ?? Save.Files()
        var paths = files.results ?? []
        guard let index = paths.firstIndex(of: path) else { throw LibraryError.notFound(path) }
        paths.remove(at: index)
        files.results = paths.isEmpty ? nil : paths
        files.preview = Self.firstPicture(paths)
        save.files = files.isEmpty ? nil : files
        save.space = item.spaceFolder
        try save.validate()
        let trashed = try trashIfPresent(item.fileURL(path))
        do {
            return (try rewrite(item, save), RemovedFile(path: path, index: index, trashed: trashed))
        } catch {
            if let trashed, let url = Self.destination(path, in: item.folderURL) { try? moveBack(trashed, to: url) }
            throw error
        }
    }

    /// Puts a result back at its place (or the end, when the list is shorter now). If another
    /// file sits at its name, it comes back under a free one, and the list holds that name.
    /// Nothing leaves the Trash unless the save it goes back into can be written, and the
    /// counter never goes down.
    @discardableResult
    public func restoreResult(_ item: SavedItem, removed: RemovedFile) throws -> SavedItem {
        var save = item.save
        var files = save.files ?? Save.Files()
        var paths = files.results ?? []
        guard paths.count < Save.Limits.results else { throw SaveValidationError.tooManyResults }
        let target = try freePath(for: removed.path, in: item, keeping: removed.trashed == nil)
        paths.insert(target.path, at: min(removed.index, paths.count))
        files.results = paths
        files.preview = Self.firstPicture(paths)
        save.files = files
        var prompt = save.prompt ?? Save.PromptInfo()
        prompt.nextResult = max(prompt.nextResult ?? 1, Self.nextNumber(nil, paths))
        save.prompt = prompt
        save.space = item.spaceFolder
        try save.validate()
        try moveBack(removed.trashed, to: target.url)
        do {
            return try rewrite(item, save)
        } catch {
            if let trashed = removed.trashed { try? fm.moveItem(at: target.url, to: trashed) }
            throw error
        }
    }

    // MARK: Boards

    /// Adds pictures to a board, at most 60 in all, numbered from `board.nextNumber`, skipping
    /// a number whose file is already on disk. The cover is drawn again when its first four
    /// change.
    @discardableResult
    public func addBoardImages(_ item: SavedItem, images: [BoardImage]) throws -> SavedItem {
        guard item.kind == .board else { return item }
        var save = item.save
        var board = save.board ?? Save.BoardInfo()
        let before = board.items.count
        var number = Self.nextNumber(board.nextNumber, board.items.map(\.file))
        let room = max(0, Save.Limits.boardItems - board.items.count)
        guard room > 0, !images.isEmpty else { return item }
        let taken = takenNumbers(in: item.folderURL.appendingPathComponent(TextFiles.boardFolder, isDirectory: true))
        for image in images.prefix(room) {
            while taken.contains(number) { number += 1 }
            let path = "\(TextFiles.boardFolder)/\(number).\(safeExtension(image.blob.fileExtension, fallback: "png"))"
            let url = item.folderURL.appendingPathComponent(path)
            try place(blob: image.blob, at: url)
            board.items.append(Self.boardItem(image, file: path, at: url))
            number += 1
        }
        board.nextNumber = number
        save.board = board
        if before < 4 { try drawCover(&save, in: item.folderURL) }
        return try rewrite(item, save)
    }

    /// Moves a board picture to the Trash, keeping its whole entry for `restoreBoardImage`.
    /// The new save is checked first; a picture whose file is already gone still comes off.
    public func removeBoardImage(_ item: SavedItem, path: String) throws -> (item: SavedItem, removed: RemovedBoardImage) {
        var save = item.save
        var board = save.board ?? Save.BoardInfo()
        guard let index = board.items.firstIndex(where: { $0.file == path }) else { throw LibraryError.notFound(path) }
        let entry = board.items[index]
        board.items.remove(at: index)
        save.board = board
        save.space = item.spaceFolder
        try save.validate()
        let trashed = try trashIfPresent(item.fileURL(path))
        do {
            if index < 4 { try drawCover(&save, in: item.folderURL) }
            return (try rewrite(item, save), RemovedBoardImage(entry: entry, index: index, trashed: trashed))
        } catch {
            if let trashed, let url = Self.destination(path, in: item.folderURL) { try? moveBack(trashed, to: url) }
            throw error
        }
    }

    /// Puts a board picture back with its caption, source and place. Nothing leaves the Trash
    /// unless the board can be written, and the counter never goes down.
    @discardableResult
    public func restoreBoardImage(_ item: SavedItem, removed: RemovedBoardImage) throws -> SavedItem {
        var save = item.save
        var board = save.board ?? Save.BoardInfo()
        guard board.items.count < Save.Limits.boardItems else { throw SaveValidationError.tooManyBoardItems }
        let target = try freePath(for: removed.entry.file, in: item, keeping: removed.trashed == nil)
        var entry = removed.entry
        entry.file = target.path
        let index = min(removed.index, board.items.count)
        board.items.insert(entry, at: index)
        board.nextNumber = max(board.nextNumber ?? 1, Self.nextNumber(nil, board.items.map(\.file)))
        save.board = board
        save.space = item.spaceFolder
        try save.validate()
        try moveBack(removed.trashed, to: target.url)
        do {
            if index < 4 { try drawCover(&save, in: item.folderURL) }
            return try rewrite(item, save)
        } catch {
            if let trashed = removed.trashed { try? fm.moveItem(at: target.url, to: trashed) }
            throw error
        }
    }

    /// A board picture's caption: trimmed, at most 500 code points, none when empty.
    @discardableResult
    public func setCaption(_ item: SavedItem, path: String, caption: String?) throws -> SavedItem {
        var save = item.save
        guard var board = save.board, let index = board.items.firstIndex(where: { $0.file == path }) else { throw LibraryError.notFound(path) }
        let trimmed = caption?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        board.items[index].caption = trimmed.isEmpty ? nil : PromptText.cut(trimmed, to: Save.Limits.caption)
        save.board = board
        return try rewrite(item, save)
    }

    /// A new board from the pictures of saves: each one's original image, else its preview,
    /// copied into `board/` with `from` its id. Boards and saves without a picture are left
    /// out, and the saves it came from stay as they are. A board whose pictures all come from
    /// one host takes that host and the first picture's page as its source; from one main
    /// site under several hosts (two Substack writers), it takes the main site, so it sits on
    /// that website's page. Otherwise it is from this Mac.
    @discardableResult
    public func createBoard(from items: [SavedItem], inSpace space: String, subfolder: String? = nil, title: String, now: Date = Date(), posters: MotionPosterCache? = nil) throws -> SavedItem {
        var images: [BoardImage] = []
        var sources: [Save.Source] = []
        for item in items where item.kind != .board {
            // An animation goes on the board as a frame of its own recording (`posters`), made
            // now when it is not yet; its preview only while the recording is not on this Mac.
            let frame = item.kind == .motion ? posters?.fileNow(for: item) : nil
            guard let url = item.imageURL ?? frame ?? item.previewURL, fm.fileExists(atPath: url.path) else { continue }
            let size = ImageFeatures.pixelSize(of: url)
            images.append(BoardImage(
                blob: FileBlob(copying: url, fileExtension: url.pathExtension.lowercased()),
                sourceURL: Self.webAddress(item.save.source.url),
                from: item.id,
                width: size.map { Double($0.width) },
                height: size.map { Double($0.height) }
            ))
            sources.append(item.save.source)
        }
        let domains = Set(sources.map { $0.domain.lowercased() })
        let sites = Set(sources.map { MainSite.of($0.domain) })
        let oneSite = sources.first.flatMap { first -> Save.Source? in
            guard sources.allSatisfy({ Self.webAddress($0.url) != nil }) else { return nil }
            if domains.count == 1 { return Save.Source(url: first.url, domain: first.domain) }
            guard sites.count == 1, let site = sites.first else { return nil }
            return Save.Source(url: "https://\(site)/", domain: site)
        }
        let save = Save(
            id: ULID.make(date: now),
            kind: .board,
            title: title,
            source: oneSite ?? Save.Source(url: "file:board", domain: Self.localDomain),
            space: space,
            createdAt: now,
            board: Save.BoardInfo()
        )
        return try write(save, files: SaveFilesPayload(board: images), subfolder: subfolder)
    }

    // MARK: Importing text and code

    /// A prompt or a code save from a text file. Nil when the file is not text: a NUL byte or
    /// bytes that are not UTF 8 in its first 64 KB (so a `.ts` video stays out at any size), or
    /// anywhere once read whole.
    func importText(_ url: URL, kind: ImportKind, into space: String, created: Date) throws -> SavedItem? {
        guard try Self.startsAsText(url) else { return nil }
        let saveKind: SaveKind = kind == .code ? .code : .prompt
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let limit = TextFiles.limit(for: saveKind)
        guard size <= limit else { throw LibraryError.textTooLong(name: url.lastPathComponent, limitMB: limit / 1_000_000) }
        guard let data = try? Data(contentsOf: url), !data.contains(0), let decoded = String(data: data, encoding: .utf8) else { return nil }
        let text = TextFiles.normaliseLineEnds(Self.withoutByteOrderMark(decoded))
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let name = url.lastPathComponent
        var save = Save(
            id: ULID.make(date: created),
            kind: saveKind,
            title: name,
            source: Save.Source(url: Self.localSourceURL(fileName: name), domain: Self.localDomain),
            space: space,
            createdAt: created
        )
        if saveKind == .code {
            save.code = Save.CodeInfo(
                language: CodeLanguage.languageFromFileName(name) ?? CodeLanguage.plainText,
                languageFrom: "file",
                fileName: String(name.prefix(100))
            )
        } else {
            let ext = url.pathExtension.lowercased()
            let format: TextFormat = ext == "md" || ext == "markdown" ? .markdown : .text
            let skill = PromptText.skill(in: text)
            var prompt = Save.PromptInfo(format: format.rawValue, skill: skill)
            if skill != nil || name.lowercased() == "skill.md" { prompt.tool = PromptTool.claude.rawValue }
            save.prompt = prompt
            save.title = PromptText.promptTitle(text, format: format, skill: skill)
        }
        return try write(save, files: SaveFilesPayload(text: text))
    }

    /// The `SKILL.md` inside a dropped folder, when there is one.
    public static func skillFile(in url: URL) -> URL? {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { return nil }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return names.first { $0.lowercased() == "skill.md" }.map { url.appendingPathComponent($0) }
    }

    /// The first 64 KB has no NUL byte and is UTF 8; a character cut at the very end of those
    /// 64 KB is allowed.
    static func startsAsText(_ url: URL) throws -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let chunkSize = 64 * 1024
        let chunk = (try handle.read(upToCount: chunkSize)) ?? Data()
        if chunk.contains(0) { return false }
        if String(data: chunk, encoding: .utf8) != nil { return true }
        guard chunk.count == chunkSize else { return false }
        return (1...3).contains { String(data: chunk.dropLast($0), encoding: .utf8) != nil }
    }

    // MARK: Helpers

    /// The caller's save with the store's own fields from the item: paths, counters and space.
    private func merged(_ save: Save, into item: SavedItem) -> Save {
        var save = save
        save.id = item.save.id
        save.kind = item.kind
        save.space = item.spaceFolder
        save.files = item.save.files
        save.source.favicon = item.save.source.favicon
        if save.prompt != nil || item.save.prompt != nil {
            var prompt = save.prompt ?? Save.PromptInfo()
            prompt.nextResult = item.save.prompt?.nextResult
            save.prompt = prompt
        }
        save.board = item.save.board
        return save
    }

    /// Moves the text to the name the save now calls for (`TextFiles.path(for:)`), then
    /// writes `save.json`. A save with no text file only gets its `save.json`.
    private func renameText(_ item: SavedItem, save: Save) throws -> SavedItem {
        var save = save
        guard let current = item.textURL, let path = TextFiles.path(for: save) else { return try rewrite(item, save) }
        let destination = item.folderURL.appendingPathComponent(path)
        if current.standardizedFileURL.path != destination.standardizedFileURL.path {
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileCoordination.move(from: current, to: destination) { from, to in
                if fm.fileExists(atPath: to.path) {
                    _ = try fm.replaceItemAt(to, withItemAt: from)
                } else {
                    try fm.moveItem(at: from, to: to)
                }
            }
        }
        var files = save.files ?? Save.Files()
        files.text = path
        save.files = files
        let updated = try rewrite(item, save)
        removeEmptyCodeFolder(of: updated)
        removeStrayTexts(of: updated)
        return updated
    }

    /// Validates and writes `save.json`.
    func rewrite(_ item: SavedItem, _ save: Save) throws -> SavedItem {
        var save = save
        save.space = item.spaceFolder
        try save.validate()
        try writeSaveJSON(save, in: item.folderURL)
        var updated = item
        updated.save = save
        return updated
    }

    /// The other prompt file, or other snippets in `code/`, left by a rename that stopped
    /// halfway. Never `code/index.html` or `code/styles.css`.
    private func removeStrayTexts(of item: SavedItem) {
        guard let current = item.save.files?.text else { return }
        var strays: [String] = []
        if item.kind == .prompt {
            strays = [TextFiles.promptText, TextFiles.promptMarkdown].filter { $0 != current }
        } else if item.kind == .code {
            let code = item.folderURL.appendingPathComponent(TextFiles.codeFolder, isDirectory: true)
            strays = ((try? fm.contentsOfDirectory(atPath: code.path)) ?? [])
                .filter { $0.hasPrefix("snippet.") }
                .map { "\(TextFiles.codeFolder)/\($0)" }
                .filter { $0 != current }
        }
        for stray in strays {
            if let url = item.fileURL(stray), fm.fileExists(atPath: url.path) {
                try? FileCoordination.delete(url) { target in try fm.removeItem(at: target) }
            }
        }
    }

    private func removeEmptyCodeFolder(of item: SavedItem) {
        let code = item.folderURL.appendingPathComponent(TextFiles.codeFolder, isDirectory: true)
        if let contents = try? fm.contentsOfDirectory(atPath: code.path), contents.isEmpty {
            try? FileCoordination.delete(code) { target in try fm.removeItem(at: target) }
        }
    }

    /// Writes text as UTF 8 with no byte order mark, making its folder when needed.
    func writeText(_ text: String, to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// Writes text outside the library first, then moves it into place in one step.
    func place(text: String, at destination: URL) throws {
        try place(at: destination) { staged in try Data(text.utf8).write(to: staged) }
    }

    private func place(copyOf url: URL, at destination: URL) throws {
        try place(at: destination) { staged in try FileManager.default.copyItem(at: url, to: staged) }
    }

    private func place(blob: FileBlob, at destination: URL) throws {
        try place(at: destination) { staged in try blob.write(to: staged) }
    }

    func place(at destination: URL, _ make: (URL) throws -> Void) throws {
        let staging = makeStaging()
        defer { staging.cleanUp() }
        do {
            try fm.createDirectory(at: staging.folder, withIntermediateDirectories: true)
            let staged = staging.folder.appendingPathComponent(destination.lastPathComponent)
            try make(staged)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileCoordination.write(destination) { target in
                if fm.fileExists(atPath: target.path) {
                    _ = try fm.replaceItemAt(target, withItemAt: staged)
                } else {
                    try fm.moveItem(at: staged, to: target)
                }
            }
        } catch let error where DiskSpace.isOutOfSpace(error) {
            throw LibraryError.diskFull(needed: 0, free: DiskSpace.of(root)?.free ?? 0)
        }
    }

    /// Moves a file to the Trash and returns where it went; nil when it was not there.
    private func trashIfPresent(_ url: URL?) throws -> URL? {
        guard let url, fm.fileExists(atPath: url.path) else { return nil }
        // Without a place in the Trash there is nothing for Undo; the original path then
        // fails to restore with notFound, as a file emptied from the Trash would.
        return try trashCoordinated(url) ?? url
    }

    /// Where a file comes back inside the save folder: its path or, when another file sits
    /// there, `<n>-2.<ext>` and so on. With `keeping`, the entry goes back with no file, at its
    /// own path. Nothing is moved here.
    private func freePath(for path: String, in item: SavedItem, keeping: Bool) throws -> (path: String, url: URL) {
        guard let original = Self.destination(path, in: item.folderURL) else { throw LibraryError.notFound(path) }
        if keeping { return (path, original) }
        let folder = (path as NSString).deletingLastPathComponent
        let ext = (path as NSString).pathExtension
        let stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        var candidate = path
        var url = original
        var n = 2
        while fm.fileExists(atPath: url.path) {
            candidate = (folder.isEmpty ? "" : folder + "/") + "\(stem)-\(n)" + (ext.isEmpty ? "" : ".\(ext)")
            guard let next = Self.destination(candidate, in: item.folderURL) else { throw LibraryError.notFound(path) }
            url = next
            n += 1
        }
        return (candidate, url)
    }

    /// Puts a file back from the Trash. Nil `trashed`: there was no file to put back.
    private func moveBack(_ trashed: URL?, to url: URL) throws {
        guard let trashed else { return }
        guard fm.fileExists(atPath: trashed.path) else { throw LibraryError.notFound(url.lastPathComponent) }
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileCoordination.move(from: trashed, to: url) { from, to in try fm.moveItem(at: from, to: to) }
    }

    /// The numbers already used by files in a results or board folder (`3.png`, `3-2.jpg`).
    private func takenNumbers(in folder: URL) -> Set<Int> {
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        return Set(names.compactMap { name in Int((name as NSString).deletingPathExtension.split(separator: "-").first ?? "") })
    }

    /// Draws `preview.jpg` again from the board's first four pictures, or removes it when the
    /// board has none.
    private func drawCover(_ save: inout Save, in folder: URL) throws {
        let cover = folder.appendingPathComponent(TextFiles.cover)
        let pictures = (save.board?.items ?? []).prefix(4).map { folder.appendingPathComponent($0.file) }
        var files = save.files ?? Save.Files()
        if let data = BoardCover.render(images: pictures) {
            try place(at: cover) { staged in try data.write(to: staged) }
            files.preview = TextFiles.cover
        } else {
            if files.preview == TextFiles.cover { try? FileCoordination.delete(cover) { target in try fm.removeItem(at: target) } }
            files.preview = nil
        }
        save.files = files.isEmpty ? nil : files
    }

    static func boardItem(_ image: BoardImage, file: String, at url: URL) -> Save.BoardInfo.Item {
        let caption = image.caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        var width = image.width
        var height = image.height
        if width == nil || height == nil, let size = ImageFeatures.pixelSize(of: url) {
            width = Double(size.width)
            height = Double(size.height)
        }
        return Save.BoardInfo.Item(
            file: file,
            caption: caption?.isEmpty == false ? PromptText.cut(caption!, to: Save.Limits.caption) : nil,
            sourceURL: webAddress(image.sourceURL),
            from: image.from,
            width: width,
            height: height
        )
    }

    /// Where a file that is not there yet goes inside a save folder: a relative path with no
    /// `..`. `SavedItem.fileURL` checks a file that exists, through its links; a missing one
    /// cannot be resolved that way, so it is checked by its parts.
    static func destination(_ path: String, in folder: URL) -> URL? {
        let parts = path.split(separator: "/")
        guard !path.isEmpty, !path.hasPrefix("/"), !parts.contains(".."), !parts.contains("."), !parts.isEmpty else { return nil }
        return folder.appendingPathComponent(path)
    }

    /// The address when it is http or https, else nil.
    static func webAddress(_ value: String?) -> String? {
        guard let value, let scheme = URLComponents(string: value)?.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return value
    }

    /// The first picture among a prompt's results.
    static func firstPicture(_ paths: [String]?) -> String? {
        paths?.first(where: TextFiles.isPicture)
    }

    /// The counter when there is one, else the highest number in the paths plus one.
    static func nextNumber(_ counter: Int?, _ paths: [String]) -> Int {
        let highest = paths.compactMap { path -> Int? in
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            return Int(name.split(separator: "-").first ?? "")
        }.max() ?? 0
        return max(counter ?? 1, highest + 1)
    }

    static func withoutByteOrderMark(_ text: String) -> String {
        text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }
}
