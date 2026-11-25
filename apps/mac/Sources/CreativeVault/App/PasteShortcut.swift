import AppKit
import CreativeVaultCore

/// ⌘V in the library makes copied text a save. A local key monitor, not the Edit menu's
/// paste, so ⌘A on cards keeps working and ⌘V in any text field still pastes into it. It acts
/// only when the main window is key with no dialog or sheet open, no text field has focus, and
/// the page is a library page, a results page, the Websites page or a save's detail.
@MainActor
final class PasteShortcut {
    private var monitor: Any?

    func install(model: AppModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak model] event in
            MainActor.assumeIsolated {
                guard let model, Self.isPaste(event), Self.handles(model) else { return event }
                model.pasteAsNewSave()
                return nil
            }
        }
    }

    func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    static func isPaste(_ event: NSEvent) -> Bool {
        // Caps Lock, Fn and the numeric pad flag never stop ⌘V.
        event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command
            && event.charactersIgnoringModifiers?.lowercased() == "v"
    }

    static func handles(_ model: AppModel) -> Bool {
        guard model.config.setupComplete, model.dialog == nil, !model.isSearchOpen,
              let window = NSApp.keyWindow, window === NSApp.mainWindow, window.attachedSheet == nil,
              !(window.firstResponder is NSText) else { return false }
        // In an open note ⌘V pastes into the note, never makes a save.
        guard model.openNote == nil else { return false }
        switch model.route {
        case .library, .results, .websites: return true
        case .settings: return false
        }
    }
}
