import Testing
@testable import CreativeVaultCore

@Suite("Keys in the detail")
struct DetailKeysTests {
    func action(_ key: DetailKey, _ focus: DetailFocus, editing: Bool = false) -> DetailKeyAction {
        DetailKeys.action(for: key, focus: focus, editing: editing)
    }

    @Test("with nothing focused the keys work on the save, as today")
    func nothingFocused() {
        #expect(action(.left, .none) == .previousSave)
        #expect(action(.right, .none) == .nextSave)
        #expect(action(.escape, .none) == .closeDetail)
        #expect(action(.delete, .none) == .trashSave)
    }

    @Test("in a text field the arrows move the caret and Delete goes to the field")
    func textField() {
        #expect(action(.left, .text) == .moveCaretLeft)
        #expect(action(.right, .text) == .moveCaretRight)
        #expect(action(.escape, .text) == .closeDetail)
        #expect(action(.delete, .text) == .nothing)
    }

    @Test("on a board tile the arrows move between tiles and Delete removes it from the board")
    func boardTile() {
        let tile = DetailFocus.boardTile("board/3.jpg")
        #expect(action(.left, tile) == .focusPrevious)
        #expect(action(.right, tile) == .focusNext)
        #expect(action(.escape, tile) == .closeDetail)
        #expect(action(.delete, tile) == .removeBoardImage("board/3.jpg"), "never the whole board")
    }

    @Test("on a result thumbnail the arrows move between results and Delete removes that result")
    func resultThumbnail() {
        let result = DetailFocus.result("results/2.png")
        #expect(action(.left, result) == .focusPrevious, "never the previous save")
        #expect(action(.right, result) == .focusNext)
        #expect(action(.escape, result) == .closeDetail)
        #expect(action(.delete, result) == .removeResult("results/2.png"))
    }

    @Test("on a settings row the arrows change save and Delete does nothing")
    func settingsRow() {
        #expect(action(.left, .setting(1)) == .previousSave)
        #expect(action(.right, .setting(1)) == .nextSave)
        #expect(action(.escape, .setting(1)) == .closeDetail)
        #expect(action(.delete, .setting(1)) == .nothing)
    }

    @Test("while a prompt is edited, Esc cancels and nothing leaves the edit")
    func editing() {
        let focuses: [DetailFocus] = [.none, .text, .boardTile("board/1.png"), .result("results/1.png"), .setting(0)]
        for focus in focuses {
            #expect(action(.escape, focus, editing: true) == .cancelEdit, "never close: \(focus)")
            #expect(action(.delete, focus, editing: true) == .nothing)
        }
        #expect(action(.left, .text, editing: true) == .moveCaretLeft)
        #expect(action(.right, .text, editing: true) == .moveCaretRight)
        for focus in focuses where focus != .text {
            #expect(action(.left, focus, editing: true) == .nothing)
            #expect(action(.right, focus, editing: true) == .nothing)
        }
        // After the first Esc ends editing, a second one closes the detail.
        #expect(action(.escape, .text, editing: false) == .closeDetail)
    }
}
