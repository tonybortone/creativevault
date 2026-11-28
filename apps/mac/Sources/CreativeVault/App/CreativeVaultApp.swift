import AppKit
import CreativeVaultCore
import SwiftUI

/// Started from `main.swift`, which answers `--build-info` first.
struct CreativeVaultApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ViewState private var model = AppModel()

    var body: some Scene {
        WindowGroup("CreativeVault", id: "main") {
            RootView()
                .environment(model)
                // creativevault:// links land in the open window instead of a new one.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .onOpenURL { model.handle($0) }
        }
        .handlesExternalEvents(matching: ["*"])
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1280, height: 800)
        .commands { AppCommands(model: model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // `swift run` starts a plain executable: make it a regular app with a Dock icon and menus.
        NSApp.setActivationPolicy(.regular)
        // One window: no tab bar and no + that opens a second window on the same model, where
        // one note could be open in two editors at once.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // `--no-focus`, debug builds only: the window opens without taking the keyboard, so a
        // screenshot run never catches what someone is typing in another app.
        if CommandLine.arguments.contains("--no-focus") { return }
        #endif
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct AppCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { Task { @MainActor in model.route = .settings(.general) } }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Space…") { Task { @MainActor in model.dialog = .newSpace } }
                .keyboardShortcut("n", modifiers: .command)
            Button("New Folder…") { Task { @MainActor in model.requestNewFolder() } }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            // ⌘N and ⇧⌘N are taken by New Space and New Folder: ⌥⌘N keeps the N of every
            // New command, and nothing else in the app or in macOS uses it here.
            Button("New Note") { Task { @MainActor in model.newNote() } }
                .keyboardShortcut("n", modifiers: [.command, .option])
            // ⌃⌘N: the N again, the one New command left free here and in macOS.
            Button("New Book\u{2026}") { Task { @MainActor in model.newBook() } }
                .keyboardShortcut("n", modifiers: [.command, .control])
            Button("Import Files…") { Task { @MainActor in model.importWithPanel() } }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Import Highlights\u{2026}") { Task { @MainActor in model.importHighlightsWithPanel() } }
            Button("Add a Post…") { Task { @MainActor in model.dialog = .addPost } }
            Button("New Save from Clipboard") { Task { @MainActor in model.pasteAsNewSave() } }
        }
        CommandGroup(after: .pasteboard) {
            DesignCopyMenuItems(model: model)
        }
        CommandMenu("Format") {
            NoteFormatMenu(model: model)
        }
        CommandMenu("Library") {
            Button("Search") { Task { @MainActor in model.isSearchOpen = true } }
                .keyboardShortcut("k", modifiers: .command)
            Button("Open \(model.browserName) to Capture") { Task { @MainActor in model.startCapture() } }
                .keyboardShortcut("c", modifiers: [.command, .option])
            Divider()
            Button("All Saves") { Task { @MainActor in model.route = .library(.all) } }
                .keyboardShortcut("0", modifiers: .command)
            Button("Recent") { Task { @MainActor in model.route = .library(.recent) } }
            Button("Starred") { Task { @MainActor in model.route = .library(.starred) } }
            Button("Content") { Task { @MainActor in model.route = .library(.content) } }
            Button("Reading") { Task { @MainActor in model.route = .library(.reading) } }
            Button("Websites") { Task { @MainActor in model.route = .websites } }
            Divider()
            Button("Make Board from Selection") { Task { @MainActor in model.makeBoard(from: model.selectedItems) } }
                .disabled(AppModel.boardPictures(model.selectedItems).count < 2)
                .help("Select two or more saves with pictures")
            Divider()
            Button("Reload Library") { Task { @MainActor in model.reload() } }
                .keyboardShortcut("r", modifiers: .command)
        }
        CommandGroup(after: .toolbar) {
            Button("As List") { Task { @MainActor in withCVAnimation { model.viewMode = .list } } }
                .keyboardShortcut("1", modifiers: .command)
            Button("As Grid") { Task { @MainActor in withCVAnimation { model.viewMode = .grid } } }
                .keyboardShortcut("2", modifiers: .command)
            Button("As Stack") { Task { @MainActor in withCVAnimation { model.viewMode = .stack } } }
                .keyboardShortcut("3", modifiers: .command)
            Divider()
            if let filter = model.currentFilter {
                Menu("Sort By") { SortMenuItems(filter: filter).environment(model) }
                    .disabled(model.viewMode == .stack)
            }
            Button("Larger Cards") { Task { @MainActor in model.stepCardSize(larger: true) } }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(model.cardSize.larger == nil || model.viewMode != .grid)
            Button("Smaller Cards") { Task { @MainActor in model.stepCardSize(larger: false) } }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(model.cardSize.smaller == nil || model.viewMode != .grid)
            Divider()
        }
    }
}

/// Edit › Copy for Figma and Copy for Webflow, on the open save or the one selected save.
/// ⇧⌘C is Copy for AI and ⌥⌘C opens the browser to capture, so Copy for Figma takes ⌃⌘C,
/// which nothing else in the app or in macOS uses.
struct DesignCopyMenuItems: View {
    let model: AppModel

    var body: some View {
        let offer = model.designExportTarget.map { DesignExport.offer(for: $0) } ?? []
        Divider()
        Button("Copy for Figma") {
            Task { @MainActor in if let item = model.designExportTarget { model.copyForFigma(item) } }
        }
        .keyboardShortcut("c", modifiers: [.command, .control])
        .disabled(!offer.contains(.figma))
        Button("Copy for Webflow") {
            Task { @MainActor in if let item = model.designExportTarget { model.copyForWebflow(item) } }
        }
        .disabled(!offer.contains(.webflow))
    }
}

/// The Format menu: the styles of the open note, with Notes' shortcuts where the app has them
/// free. ⌘K is Search here, so a link is ⌥⌘K.
struct NoteFormatMenu: View {
    let model: AppModel

    var body: some View {
        let off = model.openNote == nil
        Group {
            Button("Title") { model.formatNote(.style(.title)) }.keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Heading") { model.formatNote(.style(.heading)) }.keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Subheading") { model.formatNote(.style(.subheading)) }.keyboardShortcut("j", modifiers: [.command, .shift])
            Button("Body") { model.formatNote(.style(.body)) }.keyboardShortcut("b", modifiers: [.command, .shift])
            Button("Monospaced") { model.formatNote(.style(.monospaced)) }.keyboardShortcut("m", modifiers: [.command, .shift])
            Divider()
            Button("Bold") { model.formatNote(.inline(.bold)) }.keyboardShortcut("b", modifiers: .command)
            Button("Italic") { model.formatNote(.inline(.italic)) }.keyboardShortcut("i", modifiers: .command)
            Button("Underline") { model.formatNote(.inline(.underline)) }.keyboardShortcut("u", modifiers: .command)
            Button("Strikethrough") { model.formatNote(.inline(.strikethrough)) }.keyboardShortcut("x", modifiers: [.command, .shift])
            Divider()
            Button("Checklist") { model.formatNote(.list(.checklist(checked: false))) }.keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Mark as Checked") { model.formatNote(.toggleChecked) }.keyboardShortcut("u", modifiers: [.command, .shift])
            Button("Bulleted List") { model.formatNote(.list(.bulleted)) }.keyboardShortcut("7", modifiers: [.command, .shift])
            Button("Dashed List") { model.formatNote(.list(.dashed)) }.keyboardShortcut("8", modifiers: [.command, .shift])
            Button("Numbered List") { model.formatNote(.list(.numbered)) }.keyboardShortcut("9", modifiers: [.command, .shift])
            // Tab and Shift Tab in a list; ⌘[ is Back.
            Button("Indent") { model.formatNote(.indent(1)) }
            Button("Outdent") { model.formatNote(.indent(-1)) }
            Divider()
            Button("Add Link\u{2026}") { model.formatNote(.link) }.keyboardShortcut("k", modifiers: [.command, .option])
        }
        .disabled(off)
    }
}
