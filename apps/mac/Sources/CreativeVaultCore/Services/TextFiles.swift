import CryptoKit
import Foundation

/// The text file of a prompt or a code save, the twin of `textPath` and `locateText` in
/// `packages/core/src/folders.ts`. `files.text` is the single truth: every reader opens it.
public enum TextFiles {
    public static let promptText = "prompt.txt"
    public static let promptMarkdown = "prompt.md"
    public static let snippet = "code/snippet"
    public static let codeFolder = "code"
    public static let resultsFolder = "results"
    public static let boardFolder = "board"
    public static let cover = "preview.jpg"
    /// A note's Markdown, the single truth of its text.
    public static let note = "note.md"
    /// A book's highlights, the single truth of them (`HighlightsMarkdown`).
    public static let highlights = "highlights.md"
    /// A book's cover, always a JPEG.
    public static let bookCover = "cover.jpg"

    /// The name for a new text, used only when the store writes a text or renames one (a
    /// format or language change), never to read: `prompt.txt` or `prompt.md`, or
    /// `code/snippet.<ext>` with `txt` for a language not in the table, or `note.md`. Nil for
    /// other kinds.
    public static func path(for save: Save) -> String? {
        switch save.kind {
        case .prompt:
            return (save.prompt?.textFormat ?? .text) == .markdown ? promptMarkdown : promptText
        case .code:
            return "\(snippet).\(CodeLanguage.extensionFor(save.code?.language ?? CodeLanguage.plainText))"
        case .note:
            return note
        case .book:
            return highlights
        default:
            return nil
        }
    }

    /// The read rule: `files.text` when that file exists, else `prompt.md`, then `prompt.txt`,
    /// then `note.md`, then `highlights.md`, then the only file in `code/`. A relative path, or nil when there is no text.
    public static func locate(save: Save, exists: (String) -> Bool, codeFiles: () -> [String]) -> String? {
        if let text = save.files?.text, !text.isEmpty, exists(text) { return text }
        for name in [promptMarkdown, promptText, note, highlights] where exists(name) { return name }
        let files = codeFiles()
        return files.count == 1 ? "\(codeFolder)/\(files[0])" : nil
    }

    /// `locate(save:exists:codeFiles:)` on the save folder.
    public static func locate(in folder: URL, save: Save) -> String? {
        let fm = FileManager.default
        return locate(
            save: save,
            exists: { path in
                var isFolder: ObjCBool = false
                return fm.fileExists(atPath: folder.appendingPathComponent(path).path, isDirectory: &isFolder) && !isFolder.boolValue
            },
            codeFiles: {
                let code = folder.appendingPathComponent(codeFolder, isDirectory: true)
                let names = (try? fm.contentsOfDirectory(at: code, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []
                return names
                    .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                    .map(\.lastPathComponent)
            }
        )
    }

    /// CR LF and CR become LF. Nothing else changes: no trimming, no tabs to spaces.
    public static func normaliseLineEnds(_ text: String) -> String {
        guard text.utf8.contains(0x0D) else { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// The longest text a save of this kind holds, in UTF 8 bytes: 2 000 000 for code,
    /// 5 000 000 for the highlights of a book, 1 000 000 for a prompt and anything else.
    public static func limit(for kind: SaveKind) -> Int {
        switch kind {
        case .code: Save.Limits.codeText
        case .book: Save.Limits.highlightsText
        default: Save.Limits.promptText
        }
    }

    /// Whether a text is over its kind's limit.
    public static func tooLong(_ text: String, for kind: SaveKind) -> Bool {
        text.utf8.count > limit(for: kind)
    }

    /// The SHA 256 of the text with LF line ends and white space trimmed at both ends, so the
    /// same prompt copied on Windows and on a Mac is one duplicate.
    public static func contentHash(_ text: String) -> String {
        let normal = normaliseLineEnds(text).trimmingCharacters(in: .whitespacesAndNewlines)
        return SHA256.hash(data: Data(normal.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The most a detail draws: the first 2000 lines or 200 KB, whichever comes first.
    public static let displayLineLimit = 2000
    public static let displayByteLimit = 200 * 1024

    /// The part of a text a view draws, cut on a character, with the number of lines in the
    /// whole text and whether anything was left out.
    public static func displayPrefix(_ text: String) -> (shown: Substring, totalLines: Int, cut: Bool) {
        var bytes = 0
        var lineBreaks = 0
        var end = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character.unicodeScalars.last?.value == 0x0A {
                lineBreaks += 1
                if lineBreaks == displayLineLimit { break }
            }
            let size = character.utf8.count
            if bytes + size > displayByteLimit { break }
            bytes += size
            index = text.index(after: index)
            end = index
        }
        let rest = text[end...]
        let cut = !(rest.isEmpty || rest == "\n" || rest == "\r\n")
        return (text[..<end], lineCount(text), cut)
    }

    /// Lines in a text: line breaks, plus one when the last line has none. 0 when empty.
    public static func lineCount(_ text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        let breaks = text.utf8.reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) }
        return breaks + (text.utf8.last == 0x0A ? 0 : 1)
    }

    /// File extensions of the image types a result or a board picture can have.
    public static let pictureExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "avif", "svg", "ico", "heic", "tif", "tiff"]

    /// Whether a relative path names a picture.
    public static func isPicture(_ path: String) -> Bool {
        pictureExtensions.contains((path as NSString).pathExtension.lowercased())
    }
}
