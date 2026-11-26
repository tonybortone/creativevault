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
        #expect(grid.accessibilityLabel == "Sort")
        #expect(grid.accessibilityValue == "Newest")
        #expect(LibraryToolbar.sort(.website, viewMode: .list).title == "Website")

        let stack = LibraryToolbar.sort(.name, viewMode: .stack)
        #expect(!stack.isEnabled)
        #expect(stack.title == "Name")
        #expect(stack.help == "Stack is grouped by website")
        #expect(stack.accessibilityValue == "Stack is grouped by website")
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
}
