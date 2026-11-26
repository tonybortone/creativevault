import CoreGraphics

/// The library page's toolbar, as data: which controls sit in which group, what each one
/// says, and in which order the words fold back to icons on a narrow window. The views in
/// `PanelChrome.swift` draw it.
public enum LibraryToolbar {
    public enum Control: Hashable, Sendable {
        case sort, viewMode, newNote, newBook, capture
    }

    /// How the page is shown: Sort, then List, Grid and Stack.
    public static let viewGroup: [Control] = [.sort, .viewMode]
    /// What can be made from here: New note, New book, then Open Chrome, the primary one,
    /// last on the right.
    public static let makeGroup: [Control] = [.newNote, .newBook, .capture]

    /// The gap between two controls of one group, and the wider one between the groups.
    public static let itemGap: CGFloat = 8
    public static let groupGap: CGFloat = 24
    /// Every toolbar control is this tall, so they all line up.
    public static let controlHeight: CGFloat = 36

    /// A labelled button: its words, its icon, and the tooltip with its shortcut.
    public struct Action: Hashable, Sendable {
        public var title: String
        public var icon: AppIcon
        public var help: String
        public var accessibilityLabel: String { title }
    }

    /// The same words as File › New Note (⌥⌘N) and File › New Book… (⌃⌘N).
    public static let newNote = Action(title: "New note", icon: .note, help: "New note \u{2325}\u{2318}N")
    public static let newBook = Action(title: "New book", icon: .bookOpen, help: "New book \u{2303}\u{2318}N")

    /// The Sort button: the current order as a word. Stack groups by website, so Sort stays
    /// where it is, disabled, and says why.
    public struct Sort: Hashable, Sendable {
        public var title: String
        public var icon: AppIcon
        public var isEnabled: Bool
        public var help: String
        public var accessibilityLabel: String
        public var accessibilityValue: String
    }

    public static let stackSortNote = "Stack is grouped by website"

    public static func sort(_ sort: SaveSort, viewMode: ViewMode) -> Sort {
        let enabled = viewMode != .stack
        return Sort(
            title: sort.title,
            icon: .arrowsDownUp,
            isEnabled: enabled,
            help: enabled ? "Sort: \(sort.title)" : stackSortNote,
            accessibilityLabel: "Sort",
            accessibilityValue: enabled ? sort.title : stackSortNote
        )
    }

    /// Every word Sort can say, so the button keeps the width of the longest and the row
    /// never shifts when the order changes.
    public static var sortWords: [String] { SaveSort.menu.map(\.title) }
}

/// How much of the toolbar says its words, from the roomiest to the narrowest. The Sort word
/// goes first, then the words of New note and New book. Folded buttons keep their tooltip
/// and VoiceOver label.
public enum ToolbarFold: CaseIterable, Hashable, Sendable {
    case full, sortIcon, icons

    public var showsSortWord: Bool { self == .full }
    public var showsMakeWords: Bool { self != .icons }
}
