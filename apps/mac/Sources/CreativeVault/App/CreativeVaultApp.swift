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
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        // No .icns yet: draw the icon for the Dock.
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") == nil {
            NSApp.applicationIconImage = AppIconRenderer.image()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
enum AppIconRenderer {
    static func image() -> NSImage? {
        let renderer = ImageRenderer(content: AppIconView(size: 512).padding(56).environment(\.colorScheme, .light))
        renderer.scale = 1
        return renderer.nsImage
    }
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
            Button("Import Files…") { Task { @MainActor in model.importWithPanel() } }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Add a Post…") { Task { @MainActor in model.dialog = .addPost } }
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
            Button("Websites") { Task { @MainActor in model.route = .websites } }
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
