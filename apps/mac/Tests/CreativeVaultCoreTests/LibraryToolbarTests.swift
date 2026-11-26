import Testing
@testable import CreativeVaultCore

/// The library toolbar: two groups, every button says what it does, and the words fold
/// back to icons in a fixed order when the window is narrow.
@Suite("Library toolbar")
struct LibraryToolbarTests {
    @Test("the view group, then the make group with Open Chrome last")
    func groups() {
        #expect(LibraryToolbar.viewGroup == [.sort, .viewMode])
        #expect(LibraryToolbar.makeGroup == [.newNote, .newBook, .capture])
        #expect(LibraryToolbar.groupGap > LibraryToolbar.itemGap)
    }

    @Test("New note and New book say their words, with the File menu's shortcuts in the tooltip")
    func makeButtons() {
        let note = LibraryToolbar.newNote
        #expect(note.title == "New note")
        #expect(note.icon == .note)
        #expect(note.help == "New note \u{2325}\u{2318}N")
        #expect(note.accessibilityLabel == "New note")
        let book = LibraryToolbar.newBook
        #expect(book.title == "New book")
        #expect(book.icon == .bookOpen)
        #expect(book.help == "New book \u{2303}\u{2318}N")
        #expect(book.accessibilityLabel == "New book")
    }

    @Test("Sort says the current order as a word, and stays in place, disabled, in Stack")
    func sort() {
        let grid = LibraryToolbar.sort(.newest, viewMode: .grid)
        #expect(grid.title == "Newest")
        #expect(grid.icon == .arrowsDownUp)
        #expect(grid.isEnabled)
        #expect(grid.help == "Sort: Newest")
        // The words on screen come first in its name, so Voice Control finds it by them.
        #expect(grid.accessibilityLabel == "Newest, sort order")
        #expect(grid.accessibilityHint == "Choose the order of the saves")
        #expect(LibraryToolbar.sort(.website, viewMode: .list).title == "Website")

        let stack = LibraryToolbar.sort(.name, viewMode: .stack)
        #expect(!stack.isEnabled)
        #expect(stack.title == "Name")
        #expect(stack.help == "Stack is grouped by website")
        #expect(stack.accessibilityLabel == "Name, sort order")
        #expect(stack.accessibilityHint == "Stack is grouped by website")
        // Every word the Sort button can say, so its width can hold the longest.
        #expect(LibraryToolbar.sortWords == ["Newest", "Oldest", "Name", "Website", "Kind"])
    }

    @Test("short of room the Sort word folds first, then New note and New book")
    func folding() {
        #expect(ToolbarFold.allCases == [.full, .sortIcon, .icons])
        #expect(ToolbarFold.full.showsSortWord && ToolbarFold.full.showsMakeWords)
        #expect(!ToolbarFold.sortIcon.showsSortWord && ToolbarFold.sortIcon.showsMakeWords)
        #expect(!ToolbarFold.icons.showsSortWord && !ToolbarFold.icons.showsMakeWords)
        // Folded or not, a button keeps its tooltip and its VoiceOver label.
        #expect(LibraryToolbar.newNote.accessibilityLabel == LibraryToolbar.newNote.title)
    }

    @Test("the buttons get the same room whether the page title shows or not, and the title gives way first")
    func titleGivesWay() {
        // Only the row and the Back button decide the buttons' room, never the title, so
        // scrolling the heading under the toolbar never folds or moves them.
        #expect(LibraryToolbar.controlsRoom(row: 720, leading: 0) == 696)
        #expect(LibraryToolbar.controlsRoom(row: 720, leading: 40) == 656)
        #expect(LibraryToolbar.controlsRoom(row: 10, leading: 40) == 0)
        // The title takes what the buttons leave: whole, cut short, or not at all.
        #expect(LibraryToolbar.titleRoom(row: 1000, leading: 0, controls: 700) == 276)
        #expect(LibraryToolbar.titleRoom(row: 700, leading: 40, controls: 700) == 0)
        #expect(LibraryToolbar.titleFit(room: 276, ideal: 80) == .full)
        #expect(LibraryToolbar.titleFit(room: 40, ideal: 30) == .full)
        #expect(LibraryToolbar.titleFit(room: 120, ideal: 300) == .truncated)
        #expect(LibraryToolbar.titleFit(room: LibraryToolbar.minimumTitleWidth, ideal: 300) == .truncated)
        #expect(LibraryToolbar.titleFit(room: 40, ideal: 300) == .hidden)
    }

    @Test("Open website and Show in Finder say their words, and their names start with them")
    func openSource() {
        let web = LibraryToolbar.openSource(isLocal: false, host: "designnotes.substack.com")
        #expect(web.title == "Open website")
        #expect(web.icon == .arrowUpRight)
        #expect(web.accessibilityLabel == "Open website")
        #expect(web.accessibilityHint == "Opens designnotes.substack.com in your browser")
        #expect(web.help == "Open designnotes.substack.com in your browser \u{21E7}\u{2318}O")
        let local = LibraryToolbar.openSource(isLocal: true, host: "This Mac")
        #expect(local.title == "Show in Finder")
        #expect(local.icon == .folderSimple)
        #expect(local.accessibilityLabel == "Show in Finder")
        #expect(local.accessibilityHint == nil)
        #expect(local.help == "Show in Finder \u{21E7}\u{2318}O")
        #expect(LibraryToolbar.newNote.accessibilityHint == nil)
    }

    @Test("a toolbar control looks the same on hover and on keyboard focus")
    func highlight() {
        #expect(LibraryToolbar.isHighlighted(hovering: true, focused: false, enabled: true))
        #expect(LibraryToolbar.isHighlighted(hovering: false, focused: true, enabled: true))
        #expect(!LibraryToolbar.isHighlighted(hovering: false, focused: false, enabled: true))
        #expect(!LibraryToolbar.isHighlighted(hovering: true, focused: true, enabled: false))
    }
}
