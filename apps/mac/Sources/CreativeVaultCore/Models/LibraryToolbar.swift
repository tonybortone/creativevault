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

    /// A labelled button: its words, its icon, and the tooltip with its shortcut. Its
    /// VoiceOver name is its words, so Voice Control finds it by what is on screen; anything
    /// more goes in the hint.
    public struct Action: Hashable, Sendable {
        public var title: String
        public var icon: AppIcon
        public var help: String
        public var accessibilityHint: String? = nil
        public var accessibilityLabel: String { title }
    }

    /// The same words as File › New Note (⌥⌘N) and File › New Book… (⌃⌘N).
    public static let newNote = Action(title: "New note", icon: .note, help: "New note \u{2325}\u{2318}N")
    public static let newBook = Action(title: "New book", icon: .bookOpen, help: "New book \u{2303}\u{2318}N")

    /// The save page's button to where a save came from: its website, or Finder for a file
    /// from this Mac. The host is in the tooltip and the hint, so a save still says whose
    /// writing it is.
    public static func openSource(isLocal: Bool, host: String) -> Action {
        isLocal
            ? Action(title: "Show in Finder", icon: .folderSimple, help: "Show in Finder \u{21E7}\u{2318}O")
            : Action(
                title: "Open website", icon: .arrowUpRight, help: "Open \(host) in your browser \u{21E7}\u{2318}O",
                accessibilityHint: "Opens \(host) in your browser"
            )
    }

    /// Hover and keyboard focus look the same on every toolbar control (CLAUDE.md: hover
    /// actions also on focus), and a disabled one never lights up.
    public static func isHighlighted(hovering: Bool, focused: Bool, enabled: Bool) -> Bool {
        enabled && (hovering || focused)
    }

    // MARK: Sharing the row with the page title

    /// The narrowest a cut short page title is still worth showing; with less room it does
    /// not show at all, rather than as a lone "…".
    public static let minimumTitleWidth: CGFloat = 64

    /// The width the buttons may take: the row, less what sits before the title (the Back
    /// button) and the gap. The title, and whether it shows, play no part, so the buttons
    /// keep their words and their place while the page's heading scrolls under the toolbar.
    public static func controlsRoom(row: CGFloat, leading: CGFloat) -> CGFloat {
        max(0, row - leading - groupGap)
    }

    /// What the buttons leave for the page title.
    public static func titleRoom(row: CGFloat, leading: CGFloat, controls: CGFloat) -> CGFloat {
        max(0, row - leading - groupGap - controls)
    }

    /// How the title fits in `room`: whole, cut short, or not at all.
    public static func titleFit(room: CGFloat, ideal: CGFloat) -> TitleFit {
        if ideal <= room { return .full }
        return room >= minimumTitleWidth ? .truncated : .hidden
    }

    public enum TitleFit: Hashable, Sendable {
        case full, truncated, hidden
    }

    /// The Sort button: the current order as a word. Stack groups by website, so Sort stays
    /// where it is, disabled, and says why.
    public struct Sort: Hashable, Sendable {
        public var title: String
        public var icon: AppIcon
        public var isEnabled: Bool
        public var help: String
        public var accessibilityLabel: String
        public var accessibilityHint: String
    }

    public static let stackSortNote = "Stack is grouped by website"

    public static func sort(_ sort: SaveSort, viewMode: ViewMode) -> Sort {
        let enabled = viewMode != .stack
        return Sort(
            title: sort.title,
            icon: .arrowsDownUp,
            isEnabled: enabled,
            help: enabled ? "Sort: \(sort.title)" : stackSortNote,
            // The word on screen first, so Voice Control finds it by "Newest".
            accessibilityLabel: "\(sort.title), sort order",
            accessibilityHint: enabled ? "Choose the order of the saves" : stackSortNote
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
