import AppKit
import CreativeVaultCore
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Setup flow on first launch, then the library window.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @ViewState private var window: NSWindow?
    @ViewState private var paste = PasteShortcut()

    var body: some View {
        Group {
            if model.config.setupComplete {
                MainView()
                    .frame(minWidth: 1040, minHeight: 680)
            } else {
                SetupView()
                    .frame(width: 880, height: 600)
            }
        }
        .background(WindowAccessor { window = $0 })
        .environment(\.cvReduceMotion, systemReduceMotion || Motion.forcedReduce)
        .onAppear {
            model.applyAppearance()
            paste.install(model: model)
        }
        .onDisappear { paste.remove() }
        .onChange(of: model.config.setupComplete, initial: true) { _, done in
            resize(window, forLibrary: done)
        }
        .onChange(of: window) { _, window in
            resize(window, forLibrary: model.config.setupComplete)
            focusClearer.attach(to: window)
        }
    }

    @ViewState private var focusClearer = InitialFocusClearer()

    private func resize(_ window: NSWindow?, forLibrary: Bool) {
        guard let window else { return }
        window.isMovableByWindowBackground = true
        window.titlebarAppearsTransparent = true
        let size = forLibrary ? (model.launchWindowSize ?? NSSize(width: 1280, height: 800)) : NSSize(width: 880, height: 600)
        if forLibrary {
            window.styleMask.insert(.resizable)
        } else {
            window.styleMask.remove(.resizable)
        }
        guard abs(window.frame.width - size.width) > 1 || abs(window.frame.height - size.height) > 1 else { return }
        let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        let fitted = NSSize(width: min(size.width, screen.width), height: min(size.height, screen.height))
        let origin = NSPoint(x: screen.midX - fitted.width / 2, y: screen.midY - fitted.height / 2)
        window.setFrame(NSRect(origin: origin, size: fitted), display: true, animate: window.isVisible)
    }
}

/// Nothing has keyboard focus when the window first opens: AppKit would otherwise put it on
/// the first control (the Search field) and draw a focus ring nobody asked for. Tab still
/// starts from the first control. Runs once, the first time the window becomes key.
@MainActor
final class InitialFocusClearer {
    private var observer: NSObjectProtocol?
    private var done = false

    func attach(to window: NSWindow?) {
        guard let window, !done, observer == nil else { return }
        if window.isKeyWindow {
            clear(window)
            return
        }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clear(window) }
        }
    }

    private func clear(_ window: NSWindow) {
        done = true
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        // After SwiftUI has placed its own first responder for this pass.
        DispatchQueue.main.async { window.makeFirstResponder(nil) }
    }
}

/// Hands the hosting NSWindow to SwiftUI.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = WindowReportingView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class WindowReportingView: NSView {
        var onWindow: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let window = self.window
            DispatchQueue.main.async { [onWindow] in onWindow?(window) }
        }
    }
}

/// The library window: sidebar on the raised surface, pages in a rounded panel.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 248)
            ContentPanel()
                .padding(.top, 8)
                .padding(.trailing, 8)
                .padding(.bottom, 8)
        }
        .background(Theme.surfaceRaised)
        .ignoresSafeArea()
        // Only the overlay animates with the dialog and the palette, never the window
        // behind them.
        .overlay {
            OverlayHost()
                .animation(Motion.animation(reduceMotion), value: model.isSearchOpen)
                .animation(Motion.animation(reduceMotion), value: model.dialog?.id)
        }
    }
}

/// The white panel that holds every page.
struct ContentPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager
    @Namespace private var hero
    @ViewState private var dropTargeted = false
    @ViewState private var dropCount = 0

    var body: some View {
        ZStack {
            Theme.surfacePage
            page
                .environment(\.heroNamespace, hero)
            if dropTargeted, model.libraryState == .ready {
                DropZoneView(count: dropCount, destination: dropDestinationName)
                    .padding(.top, 60)
                    .padding([.horizontal, .bottom], 16)
                    .transition(Motion.present(.center, reduceMotion, from: 1.02))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        // A ring, not a border or a shadow: the panel is one step off the sidebar, nothing more.
        .ring(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if model.selection.count > 1, model.openItem == nil, model.libraryState == .ready {
                    SelectionBar()
                        .cvTransition(.bottom)
                }
                ToastStack()
            }
        }
        .quickLookPreview(Bindable(model).quickLookURL, in: model.quickLookURLs)
        .onAppear { model.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in model.undoManager = manager }
        .onDrop(of: [.fileURL], delegate: FileDropDelegate(targeted: $dropTargeted, count: $dropCount) { urls in
            // A card dropped back on the window is not a file to import.
            let files = urls.filter { model.savedItem(at: $0) == nil }
            if !files.isEmpty { model.importFiles(files) }
        })
        .cvAnimation(value: dropTargeted)
    }

    private var dropDestinationName: String {
        if case .library(.space(let folder)) = model.route, let space = model.space(folder) { return space.name }
        return "All saves"
    }

    @ViewBuilder
    private var page: some View {
        switch model.libraryState {
        case .missing(let url):
            FolderMissingView(lastSeen: url)
        case .notConfigured:
            FolderMissingView(lastSeen: nil)
        case .ready:
            // The page stays in the view tree while a save is open, hidden, so Back returns
            // to the same scroll position and the card has a place to animate home to.
            let detailOpen = model.openItem != nil
            ZStack {
                routePage
                    // Changing page swaps at once, like the Finder; only the sidebar
                    // highlight slides.
                    .animation(nil, value: model.route)
                    .opacity(detailOpen ? 0 : 1)
                    .allowsHitTesting(!detailOpen)
                    .disabled(detailOpen)
                    .accessibilityHidden(detailOpen)
                if let item = model.openItem {
                    // The picture grows from its card (heroGeometry) fully opaque; the
                    // detail fades its own toolbar and inspector in, and the whole detail
                    // fades out quickly on close while the picture flies home.
                    SaveDetailView(item: item)
                        .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(Motion.fade)))
                }
            }
        }
    }

    @ViewBuilder
    private var routePage: some View {
        switch model.route {
        case .library(.content):
            ContentPage()
        case .library(.reading):
            ReadingPage()
        case .library(let filter):
            LibraryPage(filter: filter)
                .id(filter)
        case .websites:
            WebsitesPage()
        case .results(let query):
            SearchResultsPage(query: query)
                .id(query)
        case .settings(let page):
            SettingsView(page: page)
        }
    }
}

/// Reads dropped file URLs and reports how many are being dragged.
struct FileDropDelegate: DropDelegate {
    @Binding var targeted: Bool
    @Binding var count: Int
    let onDrop: ([URL]) -> Void

    func dropEntered(info: DropInfo) {
        guard validateDrop(info: info) else { return }
        count = info.itemProviders(for: [.fileURL]).count
        targeted = true
    }

    func dropExited(info: DropInfo) { targeted = false }

    /// Files from the Finder only: a save dragged inside the app is never imported again.
    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.fileURL]) && !info.hasItemsConforming(to: [.creativeVaultSave])
    }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        let providers = info.itemProviders(for: [.fileURL])
        Task { @MainActor in
            var urls: [URL] = []
            for provider in providers {
                if let url = await provider.loadFileURL() { urls.append(url) }
            }
            if !urls.isEmpty { onDrop(urls) }
        }
        return true
    }
}

extension NSItemProvider {
    func loadFileURL() async -> URL? {
        await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }
}

/// Dialogs, the command palette and their veil: the window behind them blurs a little and
/// dims, so the page recedes and the dialog is the one thing in focus. Under Reduce
/// transparency macOS draws the blur as a plain fill.
struct OverlayHost: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if model.dialog != nil || model.isSearchOpen {
                Rectangle().fill(.ultraThinMaterial)
                    .overlay(Shadows.dim)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
            if model.isSearchOpen {
                VStack {
                    CommandPalette()
                        .padding(.top, 96)
                    Spacer()
                }
                .padding(.leading, 192)
                .transition(Motion.present(.top, reduceMotion))
            }
            if let dialog = model.dialog {
                DialogView(dialog: dialog)
                    .transition(Motion.present(.center, reduceMotion))
            }
        }
    }

    private func close() {
        withCVAnimation {
            model.isSearchOpen = false
            model.dialog = nil
        }
    }
}

/// Toasts at the bottom of the panel: error with Retry, or a short confirmation.
struct ToastStack: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            ForEach(model.toasts.suffix(3)) { toast in
                ToastView(toast: toast) { model.dismissToast(toast.id) }
                    .onHover { inside in
                        if inside { model.hoveredToast = toast.id } else if model.hoveredToast == toast.id { model.hoveredToast = nil }
                    }
                    .transition(Motion.toast(reduceMotion))
            }
        }
        .padding(.bottom, 24)
    }
}

/// Two or more saves selected: one capsule with what applies to them all.
struct SelectionBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = model.selectedItems
        HStack(spacing: 16) {
            Text("\(items.count) selected")
                .textStyle(.label)
                .foregroundStyle(Theme.textOnToast)
            Menu("Move to") {
                ForEach(model.snapshot.spaces) { space in
                    if space.folders.isEmpty {
                        Button(space.name) { model.move(items, to: space) }
                    } else {
                        Menu(space.name) {
                            Button(space.name) { model.move(items, to: space) }
                            Divider()
                            ForEach(space.folders) { folder in
                                Button(folder.displayName) { model.move(items, to: space, folder: folder.name) }
                            }
                        }
                    }
                }
            }
            .menuStyle(.button)
            .buttonStyle(LinkButtonStyle(color: Theme.toastLink))
            .menuIndicator(.hidden)
            .fixedSize()
            Button(items.allSatisfy(\.save.starred) ? "Unstar" : "Star") {
                if let first = items.first { model.toggleStar(first) }
            }
            .buttonStyle(LinkButtonStyle(color: Theme.toastLink))
            Button("Move to Trash") { model.trash(items) }
                .buttonStyle(LinkButtonStyle(color: Theme.toastLink))
            Button { model.clearSelection() } label: {
                AppIconImage(.x, size: 14).foregroundStyle(Theme.textOnToast.opacity(0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear the selection")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.surfaceToast, in: Capsule())
        .ring(Capsule(), Theme.markWhite.opacity(0.08))
        .liftShadow()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(items.count) saves selected")
    }
}

struct ToastView: View {
    let toast: Toast
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AppIconImage(icon, size: 19)
                .foregroundStyle(tint)
            Text(toast.message)
                .textStyle(.label)
                .foregroundStyle(Theme.textOnToast)
                .lineLimit(2)
            if let title = toast.actionTitle, let action = toast.action {
                Button(title) { action(); onClose() }
                    .buttonStyle(LinkButtonStyle(color: Theme.toastLink))
            }
            Button(action: onClose) {
                AppIconImage(.x, size: 14).foregroundStyle(Theme.textOnToast.opacity(0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.surfaceToast, in: Capsule())
        // The toast stays dark in both modes, so its ring is white in both.
        .ring(Capsule(), Theme.markWhite.opacity(0.08))
        .liftShadow()
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isStaticText)
    }

    private var icon: AppIcon {
        switch toast.style {
        case .success: .checkCircle
        case .error: .xCircle
        case .info: .info
        }
    }

    private var tint: Color {
        switch toast.style {
        case .success: Theme.accentGreenSolid
        case .error: Theme.accentRedSolid
        case .info: Theme.accentBlueSolid
        }
    }
}
