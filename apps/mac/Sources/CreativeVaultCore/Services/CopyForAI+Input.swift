import Foundation

/// What Copy for AI is built from for one save: its texts, its pictures and what goes with
/// them. The app (`AppModel.copyForAIInput`) and the MCP helper (`MCPTools`) both build it
/// here, so an AI app reads exactly what Copy for AI pastes.
extension CopyForAI {
    /// The input for a save, read through the library store: a prompt, code, note or book
    /// with its whole text (`LibraryStore.readSaveText`), a section's HTML and CSS
    /// (`LibraryStore.readText`). No store reads nothing.
    public static func input(for item: SavedItem, store: LibraryStore?, settings: CopyForAISettings) -> Input {
        input(
            for: item,
            settings: settings,
            saveText: { store?.readSaveText($0) },
            text: { store?.readText($0) }
        )
    }

    /// The same input, with the reads given by the caller: `saveText` reads the text of a
    /// prompt, code, note or book save, `text` reads a section's HTML or CSS file. Each is
    /// called only when its text is used, so the MCP helper can cut long files and say so.
    public static func input(
        for item: SavedItem,
        settings: CopyForAISettings,
        saveText: (SavedItem) -> String?,
        text: (URL?) -> String?
    ) -> Input {
        switch item.kind {
        case .prompt, .code, .board, .note, .book:
            // The whole text, up to 1 or 2 MB, never readText's 512 KB.
            let results = item.resultURLs.count
            let pictures = item.kind == .board ? item.boardImageURLs.count : results
            let attachment: Input.Attachment = item.kind == .code || item.kind == .note || item.kind == .book || pictures == 0 || !settings.screenshot
                ? .none : (pictures == 1 && item.kind == .prompt ? .image : .contactSheet)
            return Input(
                save: item.save,
                text: item.kind == .board ? nil : saveText(item),
                results: results,
                captions: (item.save.board?.items ?? []).map { $0.caption ?? "" },
                attachment: attachment
            )
        case _ where isContent(item.kind):
            // Animations, links, posts, videos and images: their content, never their code.
            return Input(save: item.save, attachment: attachment(for: item, settings: settings))
        default:
            let html = settings.code ? text(item.htmlURL) : nil
            let css = settings.code ? text(item.cssURL) : nil
            return Input(save: item.save, html: html, css: css, hasScreenshot: item.previewURL != nil, hasImage: item.imageURL != nil)
        }
    }
}
