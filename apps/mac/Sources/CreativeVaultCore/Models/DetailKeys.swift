import Foundation

/// The keys a save's detail handles itself: ← and → for the previous and next save, Esc to
/// close, Delete to move the save to the Trash. What each does depends on what has focus, so
/// ← on a board tile moves between tiles instead of leaving the board, and Delete on a tile
/// removes that picture instead of trashing the whole board. No SwiftUI here, so the table is
/// tested on its own.
public enum DetailKey: Sendable {
    case left, right, escape, delete
}

/// What has keyboard focus inside the detail.
public enum DetailFocus: Hashable, Sendable {
    /// Nothing inside the detail: the keys work on the save.
    case none
    /// A text field or text view: the note, the title, a caption or the prompt editor.
    case text
    /// A board picture, by its path (`board/<n>.<ext>`).
    case boardTile(String)
    /// A prompt's result thumbnail, by its path (`results/<n>.<ext>`).
    case result(String)
    /// A prompt's settings row, by its place in the list.
    case setting(Int)
}

public enum DetailKeyAction: Equatable, Sendable {
    case previousSave, nextSave
    /// The key goes to the text view, which moves its caret.
    case moveCaretLeft, moveCaretRight
    /// Focus the tile or thumbnail before or after the focused one.
    case focusPrevious, focusNext
    case closeDetail
    /// Leave the prompt editor without saving.
    case cancelEdit
    case trashSave
    case removeBoardImage(String)
    case removeResult(String)
    /// The key event goes to the text view as it is, so an input method composing there gets it.
    case passToText
    /// The detail does nothing; a focused field still gets the key.
    case nothing
}

public enum DetailKeys {
    /// The action for a key, given what has focus, whether a prompt is being edited and
    /// whether an input method is composing in the focused text (Japanese, Chinese, Korean):
    /// then every key belongs to that text, Esc included.
    public static func action(for key: DetailKey, focus: DetailFocus, editing: Bool, composing: Bool = false) -> DetailKeyAction {
        if composing, focus == .text, key != .delete { return .passToText }
        if editing {
            // Nothing may leave an unsaved edit: Esc cancels it first, and a second Esc (no
            // longer editing) closes the detail.
            switch key {
            case .escape: return .cancelEdit
            case .left: return focus == .text ? .moveCaretLeft : .nothing
            case .right: return focus == .text ? .moveCaretRight : .nothing
            case .delete: return .nothing
            }
        }
        switch (focus, key) {
        case (_, .escape): return .closeDetail
        case (.none, .left), (.setting, .left): return .previousSave
        case (.none, .right), (.setting, .right): return .nextSave
        case (.none, .delete): return .trashSave
        case (.text, .left): return .moveCaretLeft
        case (.text, .right): return .moveCaretRight
        case (.text, .delete), (.setting, .delete): return .nothing
        case (.boardTile, .left), (.result, .left): return .focusPrevious
        case (.boardTile, .right), (.result, .right): return .focusNext
        case (.boardTile(let path), .delete): return .removeBoardImage(path)
        case (.result(let path), .delete): return .removeResult(path)
        }
    }
}
