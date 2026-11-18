import Foundation

/// What one click on a save does, on a card or a list row, in Grid, List, a pile of Stack and
/// the search results. A plain click opens the save, so nothing needs a second click. ⌘ and ⇧
/// keep their Finder meaning, which is how several saves get selected. No SwiftUI here, so
/// the rule is tested on its own.
public enum SaveClickAction: Equatable, Sendable {
    /// Open the save's detail.
    case open
    /// Add the save to the selection, or take it out.
    case toggle
    /// Select every save from the anchor to this one.
    case extend
}

public enum SaveClick {
    /// The action for a click with these modifier keys held. ⇧ wins over ⌘, as it did when a
    /// click only selected.
    public static func action(command: Bool, shift: Bool) -> SaveClickAction {
        if shift { return .extend }
        if command { return .toggle }
        return .open
    }
}
