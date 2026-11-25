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

    /// The start of its name, as the palette shows it, lowercased: typing "new b" or "show r"
    /// finds it.
    var name: String {
        switch self {
        case .newNote: "new note"
        case .newBook: "new book"
        case .reading: "show reading"
        case .importHighlights: "import highlights"
        case .newSpace: "new space"
        case .capture: "open"
        }
    }

    /// The things it is about. One of these named anywhere in the query finds the action
    /// ("meeting notes" offers New note), where a vague word like "new" or "open" does not.
    var subjects: [String] {
        switch self {
        case .newNote: ["note"]
        case .newBook: ["book"]
        case .reading: ["reading", "book", "shelf"]
        case .importHighlights: ["import", "highlight", "kindle", "readwise"]
        case .newSpace: ["space"]
        case .capture: ["capture"]
        }
    }

    /// The shortest typed word that may start a keyword or a name, so one or two letters do
    /// not pull actions into every search.
    static let shortestWord = 3

    /// The actions that answer `query`, in the order of `allCases`. Nothing for a blank query.
    /// An action answers when the query (three letters or more) starts its name, when every
    /// typed word is three letters or more and starts one of its words, or when a typed word
    /// names one of its subjects.
    public static func matching(_ query: String) -> [PaletteAction] {
        let typed = SearchText.words(query).map(singular)
        guard !typed.isEmpty else { return [] }
        let phrase = SearchText.words(query).joined(separator: " ")
        return allCases.filter { action in
            if phrase.count >= shortestWord, action.name.hasPrefix(phrase) { return true }
            if typed.allSatisfy({ word in word.count >= shortestWord && action.words.contains { $0.hasPrefix(word) } }) { return true }
            return typed.contains { action.subjects.contains($0) }
        }
    }

    /// "books" reads as "book", "highlights" as "highlight"; "ss" and short words stay.
    private static func singular(_ word: String) -> String {
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return word }
        return String(word.dropLast())
    }
}
