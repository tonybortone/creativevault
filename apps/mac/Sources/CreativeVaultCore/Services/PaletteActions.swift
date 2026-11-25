import Foundation

/// The actions ⌘K offers next to the saves. With nothing typed it suggests a few that fit on
/// screen with the recent saves; typing finds an action by the words of its name and by the
/// words people use for it ("import", "kindle", "books", "reading").
public enum PaletteAction: String, CaseIterable, Sendable, Hashable {
    case newNote, newBook, reading, importHighlights, newSpace, capture

    /// What an empty palette offers, in order, under the recent saves.
    public static let suggested: [PaletteAction] = [.newNote, .newBook, .capture, .newSpace]

    /// How many recent saves an empty palette lists, so the suggested actions show without
    /// scrolling.
    public static let recentLimit = 3

    /// The words that find it. Each typed word must start one of them; a plural finds the
    /// singular ("books", "notes", "highlights").
    var words: [String] {
        switch self {
        case .newNote: ["new", "note", "write"]
        case .newBook: ["new", "book", "add"]
        case .reading: ["show", "reading", "read", "book", "highlight", "quote", "review", "shelf"]
        case .importHighlights: ["import", "highlight", "kindle", "readwise", "clipping", "book"]
        case .newSpace: ["new", "space", "folder"]
        case .capture: ["open", "capture", "chrome", "browser"]
        }
    }

    /// The actions that answer `query`, in the order of `allCases`. Nothing for a blank query.
    public static func matching(_ query: String) -> [PaletteAction] {
        let typed = SearchText.words(query).map(singular)
        guard !typed.isEmpty else { return [] }
        return allCases.filter { action in
            typed.allSatisfy { word in action.words.contains { $0.hasPrefix(word) } }
        }
    }

    /// "books" reads as "book", "highlights" as "highlight"; "ss" and short words stay.
    private static func singular(_ word: String) -> String {
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return word }
        return String(word.dropLast())
    }
}
