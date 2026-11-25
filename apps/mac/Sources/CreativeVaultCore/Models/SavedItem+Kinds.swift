import Foundation

/// Prompt, code and board files of a save, and how its kind reads on a card.
extension SavedItem {
    /// The text of a prompt or a code save: `files.text` when that file is there, else
    /// `prompt.md`, `prompt.txt` or the only file in `code/` (`TextFiles.locate`), so a save
    /// stopped halfway through a rename still opens. Nil for other kinds.
    public var textURL: URL? {
        guard kind == .prompt || kind == .code || kind == .note || kind == .book || save.files?.text != nil else { return nil }
        if let url = fileURL(save.files?.text), FileManager.default.fileExists(atPath: url.path) { return url }
        return fileURL(TextFiles.locate(in: folderURL, save: save))
    }

    /// What a prompt made, in order. Pictures only in this release: a result of another type
    /// stays on disk and in the list, and is skipped here.
    public var resultURLs: [URL] {
        (save.files?.results ?? []).filter(TextFiles.isPicture).compactMap { fileURL($0) }
    }

    /// A board's pictures, in the order they were added.
    public var boardImageURLs: [URL] {
        (save.board?.items ?? []).compactMap { fileURL($0.file) }
    }

    /// When the save last changed: a note's last edit or a book's, else when it was saved.
    public var lastChanged: Date {
        guard let edited = save.editedAt else { return createdAt }
        return max(edited, createdAt)
    }

    /// A prompt whose Markdown starts with skill front matter.
    public var isSkill: Bool { kind == .prompt && save.prompt?.skill != nil }

    /// The kind as a card names it: Skill for a skill, else the kind's name.
    public var kindName: String { isSkill ? "Skill" : kind.displayName }

    /// The word after the kind on a card: the tool of a prompt, the language of a code save,
    /// the number of pictures on a board.
    public var kindDetail: String? {
        switch kind {
        case .prompt: isSkill ? nil : PromptTool.name(of: save.prompt)
        case .code: save.code?.language.map(CodeLanguage.languageName)
        case .board: "\(save.board?.items.count ?? 0)"
        default: nil
        }
    }
}
