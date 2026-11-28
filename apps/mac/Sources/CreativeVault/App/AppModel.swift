import AppKit
import CreativeVaultCore
import Network
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Pages in the content panel.
enum Route: Hashable {
    case library(LibraryFilter)
    case websites
    case settings(SettingsPage)
    /// Saves found by a search, a colour or by look, as a grid with reason chips.
    case results(ResultsQuery)
}

/// What a results page shows.
enum ResultsQuery: Hashable {
    /// Anything ⌘K understands: words, `#5E6AD2`, `indigo`, `Inter 600`.
    case text(String)
    /// Saves that look like this one, closest first.
    case similar(id: String)
}

enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case general, storage, capture, licence

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .storage: "Library"
        case .capture: "Capture and Copy for AI"
        case .licence: "Licence"
        }
    }

    var icon: AppIcon {
        switch self {
        case .general: .gearSix
        case .storage: .folderSimple
        case .capture: .crosshairSimple
        case .licence: .checkCircle
        }
    }
}

enum LibraryState: Equatable {
    case notConfigured
    case ready
    /// The folder was moved, renamed or its drive is not connected.
    case missing(URL)
}

enum Dialog: Identifiable {
    case deleteAll
    case trialEnded
    /// Restore purchase. `afterUnlock` adds the line about finding the key after paying.
    case restorePurchase(afterUnlock: Bool)
    case deactivateMac
    case licenceTurnedOff
    case newSpace
    case renameSpace(Space)
    case addPost
    case trashSpace(Space)
    case renameSave(SavedItem)
    case newFolder(Space)
    case trashFolder(Space, SpaceFolder)
    /// Copy prompt on a prompt with variables: one field per variable.
    case fillVariables(SavedItem)
    /// Tool › Other… in the inspector: the name of the tool.
    case otherTool(SavedItem)
    /// Done on a prompt whose file changed while it was edited.
    case editConflict(SavedItem, text: String, save: Save)
    /// New Note on a page that is no space: which space it goes in.
    case newNoteWhere
    /// File › New Book: search Open Library, or type the book in.
    case newBook
    /// Import Highlights: what the file holds, then how it went (`AppModel.highlightImport`).
    case importHighlights

    var id: String {
        switch self {
        case .deleteAll: "delete-all"
        case .trialEnded: "trial-ended"
        case .restorePurchase: "licence-key"
        case .deactivateMac: "deactivate-mac"
        case .licenceTurnedOff: "licence-turned-off"
        case .newSpace: "new-space"
        case .renameSpace(let space): "rename-\(space.folder)"
        case .addPost: "add-post"
        case .trashSpace(let space): "trash-space-\(space.folder)"
        case .renameSave(let item): "rename-save-\(item.id)"
        case .newFolder(let space): "new-folder-\(space.folder)"
        case .trashFolder(let space, let folder): "trash-folder-\(space.folder)-\(folder.name)"
        case .fillVariables(let item): "fill-variables-\(item.id)"
        case .otherTool(let item): "other-tool-\(item.id)"
        case .editConflict(let item, _, _): "edit-conflict-\(item.id)"
        case .newNoteWhere: "new-note-where"
        case .newBook: "new-book"
        case .importHighlights: "import-highlights"
        }
    }
}

/// What is being renamed in place in the sidebar.
enum SidebarRename: Equatable {
    case space(String)
    case folder(space: String, name: String)
}

struct Toast: Identifiable, Equatable {
    enum Style { case success, error, info }
    let id = UUID()
    var style: Style
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    static func == (lhs: Toast, rhs: Toast) -> Bool { lhs.id == rhs.id }
}


/// The app's state: per Mac config, the library folder, navigation and overlays.
@MainActor
@Observable
final class AppModel {
    // Per Mac
    private(set) var config: AppConfig
    private let configStore: AppConfigStore
    let licenceStore: LicenceStore
    private(set) var licence: LicenceState

    // Library
    private(set) var store: LibraryStore?
    private(set) var manifest = LibraryManifest()
    private(set) var snapshot = LibrarySnapshot.empty {
        didSet { snapshotGeneration += 1 }
    }
    /// The library folder has been read at least once since it was opened. Until then the
    /// pages show no empty state and the sidebar no zero counts.
    private(set) var hasLoadedOnce = false
    private(set) var searchIndex = SearchIndex(snapshot: .empty) {
        didSet { searchRevision += 1 }
    }
    /// Changes whenever the search index does, for views that cache results.
    private(set) var searchRevision = 0
    /// Saves the Mac is still looking at (colours, fonts, text in pictures, look), while it works.
    private(set) var indexProgress: DerivedIndexer.Progress?
    /// New saves that look like one already in their space, newest first.
    private(set) var duplicateNotices: [DuplicateGuard.Match] = []
    @ObservationIgnored private var indexer: DerivedIndexer?
    @ObservationIgnored private var indexRun: DerivedIndexer.Run?
    /// Vision and Core Image work runs here, off Swift's shared threads, at utility priority.
    @ObservationIgnored private let indexQueue = DispatchQueue(label: "com.designcheer.creativevault.looking", qos: .utility)
    /// New saves to check against the others once the Mac has looked at them.
    @ObservationIgnored private var newSaveIDs: Set<String> = []
    /// Copies made with Duplicate, which are meant to look the same.
    @ObservationIgnored private var duplicatedHere: Set<String> = []
    /// Where Back goes from a results page: the page and the save that was open.
    @ObservationIgnored private var resultsReturn: (route: Route, saveID: String?)?
    private(set) var libraryState: LibraryState = .notConfigured
    /// Where the open library lives: this Mac, a drive, iCloud Drive, Dropbox or another
    /// provider. Worked out once when it opens.
    private(set) var libraryLocation = LibraryLocation(kind: .thisMac)
    /// The library's full size, what of it is on this Mac, and how many saves are here.
    private(set) var libraryUsage = LibraryUsage()
    /// iCloud says the newest saves can't upload: the iCloud plan is out of room.
    private(set) var iCloudFull = false
    /// Files of a synced library not on this Mac yet, as cards and the detail meet them.
    @ObservationIgnored let cloud = CloudDownloads.shared
    @ObservationIgnored private var lastReloadStart = Date.distantPast
    @ObservationIgnored private var reloadQueued = false
    @ObservationIgnored private var lastRepair = Date.distantPast
    private(set) var diskUsage: Int64 = 0
    /// Free and total space on the disk that holds the library, read with `diskUsage`.
    private(set) var librarySpace: DiskSpace?
    private(set) var extensionStatus: ExtensionStatus?
    private var watcher: FolderWatcher?
    private var reloadGeneration = 0
    @ObservationIgnored private var codeCache = CodeTextCache()
    /// The text of prompts, code and boards, for search.
    @ObservationIgnored private var bodyTextCache = BodyTextCache()
    /// What has keyboard focus inside the detail, set by the prompt, code and board views.
    var detailFocus: DetailFocus = .none
    /// The prompt being edited in the detail, if any.
    var editingPromptID: String?
    /// A note just made: its editor takes the keyboard as soon as it opens.
    var focusNoteID: String?
    /// The editor of the note on screen, for the format bar and the Format menu.
    @ObservationIgnored weak var noteEditor: NoteEditorController?
    /// Where books are looked up: Open Library, only when the person searches.
    @ObservationIgnored let bookLookup: any BookLookup = AppModel.makeBookLookup()
    /// The import of highlights shown in its dialog, from reading the file to its summary.
    var highlightImport: HighlightImportReview?
    /// Reading the files of an import, or looking its books up: Cancel stops it.
    @ObservationIgnored var importTask: Task<Void, Never>?
    /// Changes whenever a book's highlights are written here, so the pages that show them
    /// read them again.
    var highlightsVersion = 0
    /// ← and → on a board tile or a result: the detail asks its tiles to move focus.
    var detailFocusMove = DetailFocusMove()
    /// The values typed in the variables dialog, per save, for this session.
    @ObservationIgnored var variableValues: [String: [String: String]] = [:]

    // Navigation
    var route: Route = .library(.all) {
        didSet {
            if oldValue != route {
                openSaveID = nil
                clearSelection()
                // A pile's website and a kinds chip belong to the page they were chosen on.
                siteFilter = nil
                kindFilter = .all
            }
        }
    }
    var openSaveID: String? {
        didSet {
            // A prompt edit, the focus inside the detail and a Quick Look of its pictures belong
            // to the save that was open. Quick Look closes with it, so its panel never stays on
            // top of the next page (or hidden behind the app, holding the keyboard).
            guard oldValue != openSaveID else { return }
            editingPromptID = nil
            detailFocus = .none
            quickLookURL = nil
        }
    }
    /// A board just made: its title field takes focus with the text selected, once.
    var renameOnOpenID: String?
    /// The save the open and close animation flies between: set on open, and once the slide
    /// has settled after moving to the previous or next save.
    private(set) var heroID: String?
    /// The direction of the last move between saves in the detail, for its slide.
    private(set) var detailForward = true
    /// Counts moves between saves, so the hidden grid can follow the open save.
    private(set) var detailSteps = 0
    /// A save a `creativevault://save/<id>` link asked for before it was in the library.
    @ObservationIgnored private var pendingLinkID: String?

    /// Every site saved from, worked out with the snapshot instead of on every render.
    private(set) var websites: [Website] = []

    /// Saves that just arrived, ringed for a moment in the grid.
    private(set) var justArrived: Set<String> = []
    /// Counts arrivals, and how many came in the last one, for the "3 new saves" pill.
    private(set) var arrivalTick = 0
    private(set) var lastArrivalCount = 0
    /// Saves that arrived while CreativeVault was behind another app, ringed when it is back.
    @ObservationIgnored private var arrivedWhileAway: Set<String> = []
    @ObservationIgnored private var activeObserver: NSObjectProtocol?

    // Licence checks with Polar (docs/spec.md, section 7)
    /// This Mac as Polar sees it: its fingerprint and the name shown on the purchase page.
    @ObservationIgnored private(set) var machine: MachineIdentity?
    /// The Mac's name on Settings › Licence, the same string Polar shows.
    private(set) var machineName: String = MachineIdentity.displayName(MachineIdentity.computerName())
    /// Nil for the owner build, which never calls Polar.
    @ObservationIgnored private var licenceChecker: LicenceChecker?
    @ObservationIgnored private var licenceGate = LicenceCheckGate()
    @ObservationIgnored private var licenceCheckRunning = false
    @ObservationIgnored private var networkUp = false
    /// The launch delay is over but the Mac was offline: the launch check runs when the network is back.
    @ObservationIgnored private var launchCheckWaiting = false
    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var launchCheckTask: Task<Void, Never>?
    @ObservationIgnored private var wakeCheckTask: Task<Void, Never>?

    /// The space or folder being renamed in place in the sidebar.
    var sidebarRename: SidebarRename?

    // Selection: one click opens a save (`SaveClick`), ⌘ click toggles, ⇧ click extends from
    // the anchor, ⌘A selects all, Escape clears. Actions on a selected save apply to them all.
    var selection: Set<String> = []
    @ObservationIgnored var selectionAnchor: String?
    /// Quick Look's current file and the files it can step through.
    var quickLookURL: URL?
    var quickLookURLs: [URL] = []
    /// The window's undo manager, set by the root view.
    @ObservationIgnored weak var undoManager: UndoManager?
    /// List, Grid or Stack, remembered between launches.
    var viewMode: ViewMode = .grid {
        didSet {
            guard oldValue != viewMode else { return }
            // Stack is where a pile's website was picked: back there, show every pile.
            if viewMode == .stack { siteFilter = nil }
            updateConfig { $0.viewMode = viewMode }
        }
    }
    /// The grid's card size, remembered between launches.
    var cardSize: CardSize = .medium {
        didSet { if oldValue != cardSize { updateConfig { $0.cardSize = cardSize } } }
    }
    var kindFilter: KindFilter = .all
    /// The Stack pile opened on this page (`SitePile.id`): its website, or This Mac. Cleared
    /// when the page changes.
    var siteFilter: String?
    /// The page's saves after the kind and site filters, in the page's sort. Worked out once
    /// per snapshot, filter and sort, never in a view's body.
    @ObservationIgnored private var shownCache: (key: ShownKey, items: [SavedItem])?
    @ObservationIgnored private var snapshotGeneration = 0
    var expandedSpaces: Set<String> = []

    // Overlays
    var dialog: Dialog?
    /// Restore purchase or Deactivate is waiting for Polar: its Cancel and Esc wait too, and the
    /// answer closes only that dialog, never one opened meanwhile.
    var dialogBusy = false
    var isSearchOpen = false
    var toasts: [Toast] = []
    var dropTarget: String?

    /// Folder chosen on the command line with `--library <path>`, offered in setup.
    let suggestedLibrary: URL?
    /// Library window size from `--window-size <width>x<height>`, for checking small and large windows.
    let launchWindowSize: CGSize?
    /// The Live tab state asked for with `--live` and `--compare`, for checking.
    let launchLiveWidth: Int?
    let launchCompare: Bool
    /// Debug builds: `--search <query>` opens ⌘K with this query once the library is read.
    var launchSearch: String?
    /// Debug builds: `--scroll-to <id>` scrolls the page to that save once, so the toolbar
    /// shows the page title, for checking it.
    var launchScrollTo: String?
    /// Debug builds: `--results <query>` opens the results grid for this query.
    @ObservationIgnored private var launchResults: String?
    /// Debug builds: `--setup-ask` shows setup's first Mac question or its waiting state.
    let launchSetupAsk: String?
    /// Debug builds: `--new-note <text>` makes a note in the page's space and types the text
    /// into it, key by key (`\n` for Return), to check the editor and its saving by hand.
    @ObservationIgnored private var launchNewNote: String?
    /// Debug builds: `--new-book <query>` opens New Book with the query typed, and
    /// `--import-highlights <file>` opens the import of that file (`--import-confirm` imports
    /// it at once, for its summary).
    @ObservationIgnored private var launchNewBook: String?
    @ObservationIgnored private var launchImport: String?
    @ObservationIgnored var launchImportConfirm = false
    /// The query New Book opens with, once.
    @ObservationIgnored var newBookQuery: String?

    init(configStore: AppConfigStore = AppConfigStore(), licenceStore: LicenceStore = .live(), launch: LaunchOptions = .current) {
        self.configStore = configStore
        self.licenceStore = licenceStore
        var config = configStore.load()
        if launch.resetSetup { config.setupComplete = false }
        self.config = config
        self.licence = licenceStore.load()
        self.suggestedLibrary = launch.library
        self.launchWindowSize = launch.windowSize
        self.launchLiveWidth = launch.liveWidth
        self.launchCompare = launch.compare
        self.launchSearch = launch.search
        self.launchScrollTo = launch.scrollTo
        self.launchResults = launch.results
        self.launchSetupAsk = launch.setupAsk
        self.launchNewNote = launch.newNote
        self.launchNewBook = launch.newBook
        self.launchImport = launch.importHighlights
        self.launchImportConfirm = launch.importConfirm
        Motion.forcedReduce = launch.reduceMotion
        viewMode = config.viewMode
        cardSize = config.cardSize
        applyAppearance()
        if config.setupComplete, let url = config.libraryURL {
            openLibrary(at: url)
            if let page = launch.page { route = .library(page) }
            if launch.websites { route = .websites }
            if let settings = launch.settings { route = .settings(settings) }
            siteFilter = launch.site.map(SitePile.mainID)
            selection = Set(launch.selection)
            if let id = launch.open { pendingLinkID = id; heroID = id }
            expandedSpaces = Set(launch.expand)
        }
        refreshExtensionStatus()
        installChromeHelper()
        loadTextReaderNote()
        refreshBundledExtension()
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appBecameActive() }
        }
        startLicenceChecks()
        // Cache folders of libraries not opened for 90 days go; the open one always stays.
        let support = AppPaths.supportDirectory
        let current = config.libraryURL
        Task.detached(priority: .background) {
            AppPaths.removeOldLibraryCaches(in: support, keeping: current, now: Date())
        }
    }

    // MARK: Chrome extension in the app

    /// The folder the person drags into the browser's extensions page.
    var extensionFolder: URL { BundledExtension.installedFolder() }

    /// This build carries the extension (`Contents/Resources/Chrome Extension`).
    var hasBundledExtension: Bool { BundledExtension.bundled() != nil }

    /// After an app update, the folder the browser loads the extension from is refreshed in
    /// place. Nothing happens before setup made it.
    func refreshBundledExtension() {
        let destination = extensionFolder
        Task.detached(priority: .utility) {
            _ = try? BundledExtension.refreshIfInstalled(from: BundledExtension.bundled(), to: destination)
        }
    }

    /// Setup's Set up Chrome: copies the extension to Application Support, puts the
    /// extensions page address on the clipboard, opens the browser and shows the folder in
    /// the Finder, ready to drag in. Returns false, after saying why, when it cannot.
    func setUpChrome() -> Bool {
        guard let source = BundledExtension.bundled() else {
            showError("This copy of CreativeVault is incomplete. Download the app again, then click Set up Chrome.")
            return false
        }
        do {
            try BundledExtension.install(from: source, to: extensionFolder)
        } catch {
            showError("Couldn\u{2019}t get the Chrome extension ready. Check that your Mac has free space, then click Set up Chrome again.")
            return false
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(BundledExtension.extensionsPage, forType: .string)
        guard openChrome() else { return false }
        NSWorkspace.shared.activateFileViewerSelecting([extensionFolder])
        return true
    }

    /// Why Chrome cannot reach the app, when writing the host manifest failed.
    private(set) var chromeHelperError: String?

    /// Settings › General › Open at login. Read from macOS, off unless the user turns it on.
    private(set) var opensAtLogin = LoginItem.isEnabled

    func setOpensAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
        } catch {
            showError("Couldn\u{2019}t change Open at login. You can set it in System Settings \u{203A} General \u{203A} Login Items.")
        }
        opensAtLogin = LoginItem.isEnabled
    }

    /// Points Chrome's host manifest at the `creativevault-host` in this app. Runs on every launch
    /// and in the setup Chrome step; rewrites the file when the app has moved.
    func installChromeHelper() {
        guard let executable = Bundle.main.executableURL else { return }
        do {
            try HostInstaller.ensureInstalled(appExecutable: executable)
            chromeHelperError = nil
        } catch {
            let message = error.localizedDescription
            if chromeHelperError != message { showError(message) }
            chromeHelperError = message
        }
    }

    // MARK: Config

    func updateConfig(_ change: (inout AppConfig) -> Void) {
        var copy = config
        change(&copy)
        guard copy != config else { return }
        config = copy
        do { try configStore.save(copy) } catch { showError("Couldn\u{2019}t save that setting. Try again, or quit and reopen CreativeVault.") }
        applyAppearance()
    }

    /// Also called when the window appears: at init time `NSApp` may not exist yet.
    func applyAppearance() {
        NSApp?.appearance = config.theme.appearance
    }

    func isDismissed(_ notice: String) -> Bool { config.dismissedNotices.contains(notice) }

    func dismiss(_ notice: String) {
        updateConfig { if !$0.dismissedNotices.contains(notice) { $0.dismissedNotices.append(notice) } }
    }

    // MARK: Library

    var libraryURL: URL? { store?.root ?? config.libraryURL }
    var libraryDisplayName: String { libraryURL.map(AppPaths.displayName(for:)) ?? "No library" }
    var settings: LibrarySettings { manifest.settings }

    func openLibrary(at url: URL) {
        watcher?.stop()
        indexRun?.cancel()
        indexRun = nil
        indexProgress = nil
        duplicateNotices = []
        newSaveIDs = []
        hasLoadedOnce = false
        iCloudFull = false
        let location = LibraryLocation.of(url)
        libraryLocation = location
        libraryUsage = LibraryUsage()
        let store = LibraryStore(root: url, probe: CloudProbes.current, location: location)
        cloud.configure(probe: store.probe, location: location)
        guard store.exists else {
            self.store = nil
            indexer = nil
            snapshot = .empty
            searchIndex = SearchIndex(snapshot: .empty)
            libraryState = .missing(url)
            return
        }
        do {
            try store.prepare()
        } catch {
            showError("Couldn\u{2019}t open your library folder. Check that its drive is connected, or choose another in Settings.")
        }
        self.store = store
        let indexer = DerivedIndexer(store: store, support: AppPaths.supportDirectory)
        self.indexer = indexer
        MotionPosters.shared.use(library: url, support: AppPaths.supportDirectory, probe: store.probe)
        // This Mac's search records live in Application Support, never in the library: mark this
        // library's cache folder as used, and move records an earlier build kept inside it.
        let support = AppPaths.supportDirectory
        Task.detached(priority: .utility) {
            AppPaths.markLibraryCacheUsed(for: url, in: support, now: Date())
            indexer.migrateLegacy(from: store)
        }
        manifest = store.loadManifest()
        libraryState = .ready
        reload()
        // A synced folder changes in bursts while it downloads: a longer wait gathers them.
        let watcher = FolderWatcher(url: url, latency: location.isSynced ? 1.0 : 0.3)
        watcher.start { [weak self] paths in
            Task { @MainActor in
                self?.cloud.folderChanged(paths)
                self?.reload()
            }
        }
        self.watcher = watcher
    }

    /// Re-reads the folder in the background and rebuilds the search index. While saves are
    /// still arriving from iCloud or Dropbox, at most once every 1.5 seconds, so a new Mac
    /// downloading thousands of saves does not rebuild the index for every file.
    func reload() {
        guard store != nil else { return }
        if !snapshot.pending.isEmpty {
            let wait = 1.5 - Date().timeIntervalSince(lastReloadStart)
            if wait > 0 {
                guard !reloadQueued else { return }
                reloadQueued = true
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(wait))
                    guard let self else { return }
                    self.reloadQueued = false
                    self.reload()
                }
                return
            }
        }
        lastReloadStart = Date()
        reloadNow()
    }

    private func reloadNow() {
        guard let store else { return }
        let location = libraryLocation
        // Conflict copies from two Macs are settled after a reload, at most every 10 seconds.
        let repairs = location.isSynced && Date().timeIntervalSince(lastRepair) >= 10
        if repairs { lastRepair = Date() }
        reloadGeneration += 1
        let generation = reloadGeneration
        let codeCache = self.codeCache
        let bodyCache = self.bodyTextCache
        let indexer = self.indexer
        Task.detached(priority: .userInitiated) {
            guard store.exists else {
                await MainActor.run { [weak self] in
                    guard let self, generation == self.reloadGeneration else { return }
                    self.libraryState = .missing(store.root)
                    self.watcher?.stop()
                }
                return
            }
            let snapshot = store.load()
            if repairs { _ = SyncRepair(store: store, probe: store.probe).run(snapshot) }
            let full = location.kind == .iCloudDrive && Self.iCloudIsFull(snapshot)
            // What the Mac already worked out about each save, in this Mac's cache folder.
            indexer?.loadFromDisk()
            let derived = indexer?.all ?? [:]
            // Only saves whose code files changed are read again.
            let index = SearchIndex(
                snapshot: snapshot,
                codeText: { codeCache.text(for: $0, store: store) },
                bodyText: { bodyCache.body(for: $0, store: store) },
                derived: { derived[$0.id] }
            )
            codeCache.keepOnly(snapshot.items)
            bodyCache.keepOnly(snapshot.items)
            let manifest = store.loadManifest()
            let usage = store.usage(items: snapshot.items)
            let space = DiskSpace.of(store.root)
            let websites = snapshot.websites
            await MainActor.run { [weak self] in
                guard let self, generation == self.reloadGeneration else { return }
                // Saves that arrived while the app is open are checked for duplicates.
                if self.hasLoadedOnce {
                    let known = Set(self.snapshot.items.map(\.id))
                    let arrived = snapshot.items.map(\.id).filter { !known.contains($0) && !self.duplicatedHere.contains($0) }
                    self.newSaveIDs.formUnion(arrived)
                }
                // Later changes animate: a new save springs in and the others make room. A big
                // import, or a change while the app is behind another, swaps at once.
                let before = Set(self.snapshot.items.map(\.id))
                let after = Set(snapshot.items.map(\.id))
                let inserted = after.subtracting(before)
                let bulk = inserted.count + before.subtracting(after).count > 24
                let active = NSApp?.isActive ?? true
                if before.isEmpty || bulk || !active {
                    self.snapshot = snapshot
                } else {
                    withCVAnimation { self.snapshot = snapshot }
                }
                if !before.isEmpty, !inserted.isEmpty, !bulk {
                    if active { self.markArrived(inserted) } else { self.arrivedWhileAway.formUnion(inserted) }
                }
                self.websites = websites
                self.hasLoadedOnce = true
                self.searchIndex = index
                self.manifest = manifest
                self.diskUsage = usage.localBytes
                self.libraryUsage = usage
                self.iCloudFull = full
                self.librarySpace = space
                self.libraryState = .ready
                if let id = self.pendingLinkID, snapshot.item(id: id) != nil {
                    self.pendingLinkID = nil
                    withCVAnimation { self.openSaveID = id }
                }
                self.licence = self.licenceStore.load()
                self.refreshExtensionStatus()
                if let id = self.openSaveID, snapshot.item(id: id) == nil { self.openSaveID = nil }
                self.duplicateNotices.removeAll { snapshot.item(id: $0.newID) == nil || snapshot.item(id: $0.existingID) == nil }
                self.lookAtSaves(snapshot)
                self.applyLaunchState()
            }
        }
    }

    /// True when one of the 10 newest saves can't upload because the iCloud plan is full.
    nonisolated private static func iCloudIsFull(_ snapshot: LibrarySnapshot) -> Bool {
        snapshot.items.prefix(10).contains { item in
            let url = item.folderURL.appendingPathComponent("save.json")
            guard let error = (try? url.resourceValues(forKeys: [.ubiquitousItemUploadingErrorKey]))?.ubiquitousItemUploadingError else { return false }
            return error.domain == NSCocoaErrorDomain && error.code == CocoaError.ubiquitousFileNotUploadedDueToQuota.rawValue
        }
    }

    /// The development options that need the library: ⌘K with a query, or its results.
    private func applyLaunchState() {
        if launchSearch != nil, !isSearchOpen { isSearchOpen = true }
        if let query = launchResults, !snapshot.items.isEmpty {
            launchResults = nil
            showResults(.text(query))
        }
        if let query = launchNewBook, hasLoadedOnce {
            launchNewBook = nil
            newBookQuery = query
            newBook()
        }
        if let path = launchImport, hasLoadedOnce {
            launchImport = nil
            importHighlights([URL(fileURLWithPath: (path as NSString).expandingTildeInPath)])
        }
        if let text = launchNewNote, hasLoadedOnce {
            launchNewNote = nil
            newNote()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let view = self?.noteEditor?.textView else { return }
                for character in text.replacingOccurrences(of: "\\n", with: "\n") {
                    if character == "\n" { view.insertNewline(nil) } else { view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
                }
            }
        }
    }

    // MARK: Looking at saves

    /// Has the Mac look at saves it has not seen yet (colours, fonts, text in pictures, look)
    /// on a low priority background queue, newest first. A newer snapshot cancels the run; what
    /// is done is kept, so nothing is read twice. Search gets the results in small batches.
    private func lookAtSaves(_ snapshot: LibrarySnapshot) {
        guard let store, let indexer else { return }
        indexRun?.cancel()
        let run = DerivedIndexer.Run()
        indexRun = run
        indexQueue.async { [weak self] in
            indexer.update(snapshot, store: store, batchSize: 6, isCancelled: { run.isCancelled }) { records, progress in
                Task { @MainActor [weak self] in
                    guard !run.isCancelled || !records.isEmpty else { return }
                    self?.received(records, progress: progress, snapshot: snapshot)
                }
            }
        }
    }

    private func received(_ records: [DerivedRecord], progress: DerivedIndexer.Progress, snapshot: LibrarySnapshot) {
        if !records.isEmpty { searchIndex = searchIndex.updating(records) }
        saveTextReaderNote()
        indexProgress = progress.isFinished ? nil : progress
        checkNewSavesForDuplicates(in: snapshot)
    }

    /// A new save that looks like one already in its space gets a quiet notice.
    private func checkNewSavesForDuplicates(in snapshot: LibrarySnapshot) {
        guard let indexer, !newSaveIDs.isEmpty else { return }
        let records = indexer.all
        for id in newSaveIDs where records[id] != nil {
            newSaveIDs.remove(id)
            guard let item = self.snapshot.item(id: id),
                  let match = DuplicateGuard.match(for: item, among: self.snapshot.items, records: records),
                  !duplicateNotices.contains(where: { $0.newID == id }) else { continue }
            withCVAnimation { duplicateNotices.insert(match, at: 0) }
            AccessibilityNotification.Announcement("\u{201C}\(item.title)\u{201D} looks like a save you already have").post()
        }
    }

    /// On some Macs the accurate text reader's model cannot run, and Vision only says so after
    /// up to a minute. That is remembered per macOS version in `vision.json`, next to
    /// `config.json`, so later launches read text with the fast reader straight away.
    private var textReaderNoteURL: URL { AppPaths.supportDirectory.appendingPathComponent("vision.json") }
    @ObservationIgnored private var textReaderNoteSaved = false

    private func loadTextReaderNote() {
        guard let data = try? Data(contentsOf: textReaderNoteURL),
              let note = try? JSONDecoder().decode([String: String].self, from: data),
              note["accurateTextFailedOn"] == ProcessInfo.processInfo.operatingSystemVersionString else { return }
        ImageFeatures.accurateTextReading = false
        textReaderNoteSaved = true
    }

    private func saveTextReaderNote() {
        guard ImageFeatures.accurateTextReading == false, !textReaderNoteSaved else { return }
        textReaderNoteSaved = true
        try? JSONFiles.write(["accurateTextFailedOn": ProcessInfo.processInfo.operatingSystemVersionString], to: textReaderNoteURL)
    }

    func duplicateNotice(for id: String) -> DuplicateGuard.Match? {
        duplicateNotices.first { $0.newID == id }
    }

    /// Keep both: the notice goes, both saves stay.
    func keepBoth(_ match: DuplicateGuard.Match) {
        withCVAnimation { duplicateNotices.removeAll { $0.id == match.id } }
    }

    /// Opens the save it looks like.
    func openOther(_ match: DuplicateGuard.Match) {
        guard let other = item(id: match.existingID) else { return }
        keepBoth(match)
        open(other)
    }

    // MARK: Results

    /// Shows saves found by words, a colour or by look as a grid. Back returns to where it began.
    func showResults(_ query: ResultsQuery) {
        if case .results = route {} else { resultsReturn = (route, openSaveID) }
        withCVAnimation {
            openSaveID = nil
            route = .results(query)
        }
    }

    /// Option click on a swatch: every save with a close colour, closest first.
    func findColour(_ hex: String) {
        showResults(.text(OKLab.canonicalHex(hex) ?? hex))
    }

    /// Find similar: saves that look like this one, closest first.
    func findSimilar(_ item: SavedItem) {
        showResults(.similar(id: item.id))
    }

    func closeResults() {
        let back = resultsReturn ?? (.library(.all), nil)
        resultsReturn = nil
        withCVAnimation {
            route = back.route
            if let id = back.saveID, item(id: id) != nil { openSaveID = id }
        }
    }

    func results(for query: ResultsQuery) -> [SearchHit] {
        switch query {
        case .text(let text): searchIndex.search(text, limit: 200)
        case .similar(let id): searchIndex.lookalikes(of: id, limit: 48)
        }
    }

    func refreshExtensionStatus() {
        extensionStatus = ExtensionStatus.load()
    }

    /// How the extension last reached the app: connected only when seen in the last 24 hours.
    var extensionConnection: ExtensionConnection { ExtensionConnection(status: extensionStatus, now: Date()) }

    var extensionConnected: Bool { extensionConnection.isConnected }

    func updateSettings(_ change: (inout LibrarySettings) -> Void) {
        guard let store else { return }
        var manifest = self.manifest
        change(&manifest.settings)
        guard manifest != self.manifest else { return }
        self.manifest = manifest
        do { try store.saveManifest(manifest) } catch { showError("Couldn\u{2019}t save that change to your library. Try again.") }
    }

    /// What setup finds in a folder: a library already there (from another Mac, maybe still
    /// downloading), room for a new one, or, in a synced folder, nothing yet. Writes nothing.
    func setupStart(for url: URL) -> LibraryStore.SetupStart {
        (try? LibraryStore(root: url, location: LibraryLocation.of(url)).prepareForSetup()) ?? .unknown
    }

    /// Setup step 1: opens the library found in `url` as it is, or makes a new one with a first
    /// space named "Inspiration" (renaming happens later in the sidebar), so a first save from
    /// Chrome lands there and shows up while setup is still on screen. In a synced folder with
    /// no library yet nothing is written and `.unknown` comes back: setup asks first, since the
    /// library may still be on its way from another Mac.
    @discardableResult
    func beginSetup(library url: URL) throws -> LibraryStore.SetupStart {
        let store = LibraryStore(root: url, location: LibraryLocation.of(url))
        let start = try store.prepareForSetup()
        switch start {
        case .unknown: return start
        case .new: try store.createLibrary()
        case .existing: break
        }
        updateConfig { $0.libraryPath = url.standardizedFileURL.path }
        openLibrary(at: url)
        return start
    }

    /// Setup's "Yes, start a new library": a new library in `url`, even in a synced folder.
    func createLibrary(at url: URL) throws {
        try LibraryStore(root: url, location: LibraryLocation.of(url)).createLibrary()
        updateConfig { $0.libraryPath = url.standardizedFileURL.path }
        openLibrary(at: url)
    }

    /// Setup's "No, wait for it": looks for the library every 3 seconds (the folder may not
    /// exist yet, so the watcher cannot watch it) and asks for `library.json` once its iCloud
    /// placeholder appears. True once the library is there; false when setup leaves the step.
    func waitForLibrary(at url: URL) async -> Bool {
        let store = LibraryStore(root: url, location: LibraryLocation.of(url))
        let placeholder = url.appendingPathComponent(".library.json.icloud")
        var asked = false
        while !Task.isCancelled {
            if !asked, FileManager.default.fileExists(atPath: placeholder.path) {
                store.probe.requestDownload(store.manifestURL)
                asked = true
            }
            if (try? store.prepareForSetup()) == .existing { return true }
            try? await Task.sleep(for: .seconds(3))
        }
        return false
    }

    /// Leaves setup for the library.
    func finishSetup() {
        updateConfig { $0.setupComplete = true }
        route = .library(.all)
    }

    /// Points the app at another existing folder (Settings, Folder missing).
    func chooseLibrary(_ url: URL) {
        updateConfig { $0.libraryPath = url.standardizedFileURL.path }
        openLibrary(at: url)
    }

    // MARK: Lookups

    func item(id: String?) -> SavedItem? { id.flatMap(snapshot.item(id:)) }
    func space(_ folder: String) -> Space? { snapshot.space(folder) }

    var openItem: SavedItem? { item(id: openSaveID) }

    func items(for filter: LibraryFilter) -> [SavedItem] { snapshot.items(in: filter) }

    private struct ShownKey: Equatable {
        var generation: Int
        var filter: LibraryFilter
        var kind: KindFilter
        var site: String?
        var sort: SaveSort
    }

    /// The saves a page shows: its saves, then the kinds chip and the opened pile's website,
    /// in the page's sort. Cached, so a view's body never filters or sorts thousands of saves.
    func shownItems(for filter: LibraryFilter) -> [SavedItem] {
        let key = ShownKey(generation: snapshotGeneration, filter: filter, kind: kindFilter, site: siteFilter, sort: sort(for: filter))
        _ = snapshot // keeps the calling view observing the library
        if let shownCache, shownCache.key == key { return shownCache.items }
        var items = snapshot.items(in: filter)
        if kindFilter != .all { items = items.filter { kindFilter.matches($0.kind) } }
        if let siteFilter { items = SitePile.filter(items, pile: siteFilter) }
        items = key.sort.apply(items)
        shownCache = (key, items)
        return items
    }

    /// How many of a page's saves each kinds chip would show, for VoiceOver. Cached per
    /// snapshot and page.
    func kindCounts(for filter: LibraryFilter) -> [KindFilter: Int] {
        // Read before the cache, as shownItems does: a view drawn from the cache alone would stop
        // observing the library, and its chips would keep the old counts after the next save.
        _ = snapshot
        if let kindCountCache, kindCountCache.generation == snapshotGeneration, kindCountCache.filter == filter {
            return kindCountCache.counts
        }
        let items = snapshot.items(in: filter)
        var counts: [KindFilter: Int] = [:]
        for kind in KindFilter.allCases { counts[kind] = items.reduce(0) { $0 + (kind.matches($1.kind) ? 1 : 0) } }
        kindCountCache = (snapshotGeneration, filter, counts)
        return counts
    }

    @ObservationIgnored private var kindCountCache: (generation: Int, filter: LibraryFilter, counts: [KindFilter: Int])?

    // MARK: Sort and size

    /// The picker shortcut the extension reported in its last ping, or the default one.
    var pickerShortcut: String {
        let reported = extensionStatus?.shortcut?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return reported.isEmpty ? Kbd.chromePicker : reported
    }

    /// The name of the page on screen, for the detail's Back button.
    var pageTitle: String {
        switch route {
        case .library(.all): "All saves"
        case .library(.recent): "Recent"
        case .library(.starred): "Starred"
        case .library(.content): "Content"
        case .library(.reading): "Reading"
        case .library(.space(let folder)): space(folder)?.name ?? "Space"
        case .library(.folder(_, let name)): SpaceFolder(name: name, saveCount: 0).displayName
        case .library(.website(let domain)): domain
        case .websites: "Websites"
        case .results(.text): "Search"
        case .results(.similar): "Find Similar"
        case .settings: "Settings"
        }
    }

    /// The library page on screen, if any.
    var currentFilter: LibraryFilter? {
        if case .library(let filter) = route { return filter }
        return nil
    }

    /// A page's sort, newest first unless it was changed.
    func sort(for filter: LibraryFilter) -> SaveSort {
        SaveSort.stored(in: config.sorts, for: filter) ?? .newest
    }

    func setSort(_ sort: SaveSort, for filter: LibraryFilter) {
        updateConfig { $0.sorts = SaveSort.storing(sort, for: filter, in: $0.sorts) }
    }

    /// ⌘+ and ⌘−, the View menu and a pinch.
    func stepCardSize(larger: Bool) {
        guard let next = larger ? cardSize.larger : cardSize.smaller else { return }
        withCVAnimation { cardSize = next }
    }

    /// Opens a Stack pile: the same page as a Grid of that website's saves.
    func openPile(_ pile: SitePile) {
        withCVAnimation {
            viewMode = .grid
            siteFilter = pile.id
        }
    }

    /// The pill's close button and ⌘[ on a pile: every save again, back in Stack.
    func closePile() {
        withCVAnimation {
            siteFilter = nil
            viewMode = .stack
        }
    }

    var licenceStatus: LicenceStatus { licenceStore.status(of: licence) }

    // MARK: Actions on saves

    func open(_ item: SavedItem) {
        // The detail acts on this save alone.
        selection = [item.id]
        selectionAnchor = item.id
        heroID = item.id
        withCVAnimation { openSaveID = item.id }
    }

    func closeDetail() {
        withCVAnimation { openSaveID = nil }
    }

    /// The order the detail steps through: the page's own saves, as the page shows them.
    var detailSequence: [SavedItem] {
        currentFilter.map(shownItems(for:)) ?? snapshot.items
    }

    /// The save before or after the open one on its page, if any.
    func neighbour(forward: Bool) -> SavedItem? {
        let sequence = detailSequence
        guard let id = openSaveID, let index = sequence.firstIndex(where: { $0.id == id }) else { return nil }
        let next = index + (forward ? 1 : -1)
        return sequence.indices.contains(next) ? sequence[next] : nil
    }

    /// ← and → or the toolbar chevrons in the detail: the next save slides in 24 pt from the
    /// side it comes from. The hidden grid follows, so Back grows into the right card.
    func showNeighbour(forward: Bool) {
        guard let next = neighbour(forward: forward) else { return }
        detailForward = forward
        selection = [next.id]
        selectionAnchor = next.id
        detailSteps += 1
        withCVAnimation { openSaveID = next.id }
        let id = next.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            if self?.openSaveID == id { self?.heroID = id }
        }
    }

    /// Rings the new saves for a moment and announces them. The ring fades over 1.6 s.
    private func markArrived(_ ids: Set<String>) {
        justArrived.formUnion(ids)
        lastArrivalCount = ids.count
        arrivalTick += 1
        let titles = ids.compactMap { snapshot.item(id: $0) }
        if titles.count == 1, let save = titles.first {
            AccessibilityNotification.Announcement("New save: \(save.title), from \(save.domain)").post()
        } else {
            AccessibilityNotification.Announcement("\(Formatting.plural(ids.count, "new save"))").post()
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.justArrived.subtract(ids)
        }
    }

    /// Back from another app: the saves that arrived meanwhile get their ring now. The licence is
    /// checked when due (never before the launch check), and a licence turned off is said once.
    func appBecameActive() {
        runLicenceCheck(.becameActive)
        showLicenceTurnedOffIfNeeded()
        guard !arrivedWhileAway.isEmpty else { return }
        let ids = arrivedWhileAway.filter { snapshot.item(id: $0) != nil }
        arrivedWhileAway = []
        if !ids.isEmpty { markArrived(ids) }
    }

    /// Stars or unstars a save, or the whole selection it is part of: when any of them is
    /// not starred yet, they all get the star. ⌘Z puts each back as it was.
    func toggleStar(_ item: SavedItem) {
        let items = targets(for: item)
        let star = items.contains { !$0.save.starred }
        let before = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.save.starred) })
        for target in items where target.save.starred != star { mutate(target) { $0.starred = star } }
        registerUndo(star ? "Star" : "Unstar") { model in
            for (id, starred) in before { if let current = model.item(id: id) { model.mutate(current) { $0.starred = starred } } }
        }
    }

    func rename(_ item: SavedItem, to title: String) {
        let trimmed = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !trimmed.isEmpty, trimmed != item.title else { return }
        let old = item.save.title
        mutate(item) { $0.title = trimmed }
        registerUndo("Rename") { model in if let current = model.item(id: item.id) { model.mutate(current) { $0.title = old } } }
    }

    func setNote(_ item: SavedItem, _ note: String) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let old = item.save.note
        guard (trimmed.isEmpty ? nil : trimmed) != old else { return }
        mutate(item) { $0.note = trimmed.isEmpty ? nil : trimmed }
        registerUndo("Note") { model in if let current = model.item(id: item.id) { model.mutate(current) { $0.note = old } } }
    }

    func mutate(_ item: SavedItem, _ change: (inout Save) -> Void) {
        guard let store else { return }
        var save = item.save
        change(&save)
        do {
            let updated = try store.update(item, with: save)
            replace(updated)
        } catch {
            showError("Couldn\u{2019}t save your change to \u{201C}\(item.title)\u{201D}. Try again.")
        }
    }

    // MARK: Selection

    var selectedItems: [SavedItem] { snapshot.items.filter { selection.contains($0.id) } }

    /// What an action on `item` applies to: the whole selection when `item` is in a selection
    /// of two or more, else just `item`.
    func targets(for item: SavedItem) -> [SavedItem] {
        selection.count > 1 && selection.contains(item.id) ? selectedItems : [item]
    }

    /// A click on a save in `items` (the page, in its order): plain selects only it, ⌘
    /// toggles it, ⇧ selects the range from the anchor.
    func select(_ item: SavedItem, in items: [SavedItem], toggle: Bool = false, extend: Bool = false) {
        if extend, let anchor = selectionAnchor,
           let from = items.firstIndex(where: { $0.id == anchor }), let to = items.firstIndex(where: { $0.id == item.id }) {
            selection = Set(items[min(from, to)...max(from, to)].map(\.id))
        } else if toggle {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
            selectionAnchor = item.id
        } else {
            selection = [item.id]
            selectionAnchor = item.id
        }
    }

    func selectAll(_ items: [SavedItem]) {
        selection = Set(items.map(\.id))
        selectionAnchor = items.first?.id
    }

    func clearSelection() {
        if !selection.isEmpty { selection = [] }
        selectionAnchor = nil
    }

    // MARK: Quick Look

    /// The file Quick Look shows for a save: the original image, else the preview.
    /// What Quick Look and a drag show of a save: its picture, or a note's own Markdown file.
    /// An animation's is a frame of its own recording, once made on this Mac (`MotionPosters`).
    nonisolated static func peekURL(_ item: SavedItem) -> URL? {
        item.kind == .note ? item.textURL : item.imageURL ?? MotionPosters.cachedFile(for: item) ?? item.previewURL ?? item.screenshotURL
    }

    /// Space: Quick Look on the selection (or `item`), starting at `item`.
    func quickLook(_ item: SavedItem) {
        let urls = targets(for: item).compactMap(Self.peekURL)
        guard let start = Self.peekURL(item) ?? urls.first else {
            show(Toast(style: .info, message: "\u{201C}\(item.title)\u{201D} has no picture to preview"))
            return
        }
        quickLookURLs = urls.isEmpty ? [start] : urls
        quickLookURL = start
    }

    // MARK: Undo

    /// Registers an undo on the window's undo manager. The handler runs on the main actor.
    func registerUndo(_ name: String, _ handler: @escaping @MainActor (AppModel) -> Void) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { handler(model) }
        }
        undoManager.setActionName(name)
    }

    /// A save the app just made, shown at once, before the folder is read again.
    func showMade(_ item: SavedItem) {
        guard snapshot.item(id: item.id) == nil else { return }
        withCVAnimation { snapshot.items.insert(item, at: 0) }
    }

    func replace(_ item: SavedItem) {
        if let index = snapshot.items.firstIndex(where: { $0.id == item.id }) {
            snapshot.items[index] = item
        }
    }

    /// Delete or Move to Trash on a save: it (or the selection it is in) goes to the Trash at
    /// once, with Undo in the toast and on ⌘Z. Nothing asks first; the Trash keeps it.
    func requestDelete(_ item: SavedItem) { trash(targets(for: item)) }

    func delete(_ item: SavedItem) { trash([item]) }

    func trash(_ items: [SavedItem]) {
        guard let store, !items.isEmpty else { return }
        // What was just typed in the open note is written before its folder goes.
        noteEditor?.saveNow()
        var moved: [(original: URL, trashed: URL)] = []
        var gone: Set<String> = []
        for item in items {
            do {
                if let trashed = try store.trash(item) { moved.append((item.folderURL, trashed)) }
                gone.insert(item.id)
            } catch {
                showError("Couldn\u{2019}t move \u{201C}\(item.title)\u{201D} to the Trash. Use Show in Finder to delete it there.")
            }
        }
        guard !gone.isEmpty else { return }
        if let open = openSaveID, gone.contains(open) { openSaveID = nil }
        selection.subtract(gone)
        withCVAnimation { snapshot.items.removeAll { gone.contains($0.id) } }
        let message = gone.count == 1
            ? "Moved \u{201C}\(items.first { gone.contains($0.id) }?.title ?? "the save")\u{201D} to the Trash"
            : "Moved \(gone.count) saves to the Trash"
        registerUndo("Move to Trash") { model in model.putBack(moved) }
        show(Toast(style: .success, message: message, actionTitle: moved.isEmpty ? nil : "Undo", action: moved.isEmpty ? nil : { [weak self] in
            guard let self else { return }
            if self.undoManager?.undoActionName == "Move to Trash", self.undoManager?.canUndo == true { self.undoManager?.undo() } else { self.putBack(moved) }
        }))
        reload()
    }

    /// Undo of Move to Trash: each save folder comes back where it was.
    private func putBack(_ moved: [(original: URL, trashed: URL)]) {
        guard let store else { return }
        var back = 0
        for entry in moved {
            do {
                try store.restore(trashed: entry.trashed, to: entry.original)
                back += 1
            } catch {
                showError("Couldn\u{2019}t put that save back. It\u{2019}s still in the Trash, where you can drag it out.")
            }
        }
        if back > 0 { show(Toast(style: .success, message: back == 1 ? "Put back from the Trash" : "Put \(back) saves back from the Trash")) }
        reload()
    }

    func deleteAllSaves() {
        guard let store else { return }
        do {
            let count = try store.trashAllSaves()
            show(Toast(style: .success, message: "Moved \(Formatting.saves(count)) to the Trash"))
            reload()
        } catch {
            showError("Some saves couldn\u{2019}t move to the Trash. Click Delete all to try again.")
        }
    }

    func move(_ item: SavedItem, to space: Space, folder: String? = nil) {
        move(targets(for: item), to: space, folder: folder)
    }

    /// Moves saves to a space, or one of its folders; ones already there stay put and are
    /// not counted. ⌘Z moves each back where it was.
    func move(_ items: [SavedItem], to space: Space, folder: String? = nil) {
        guard let store else { return }
        noteEditor?.saveNow()
        var undo: [(id: String, space: String, folder: String?)] = []
        for item in items where !(item.spaceFolder == space.folder && item.subfolder == folder) {
            do {
                try store.move(item, toSpace: space.folder, subfolder: folder)
                undo.append((item.id, item.spaceFolder, item.subfolder))
            } catch {
                showError("Couldn\u{2019}t move \u{201C}\(item.title)\u{201D} to \(space.name). Try again.")
            }
        }
        if !undo.isEmpty {
            let place = folder.map { "\(SpaceFolder(name: $0, saveCount: 0).displayName) in \(space.name)" } ?? space.name
            show(Toast(style: .success, message: undo.count == 1 ? "Moved to \(place)" : "Moved \(undo.count) saves to \(place)"))
            registerUndo("Move") { model in model.moveBack(undo) }
        }
        reload()
    }

    private func moveBack(_ entries: [(id: String, space: String, folder: String?)]) {
        guard let store else { return }
        let current = store.load()
        for entry in entries {
            guard let item = current.item(id: entry.id) else { continue }
            try? store.move(item, toSpace: entry.space, subfolder: entry.folder)
        }
        reload()
    }

    /// Drops on a space or a folder: dragged saves (the save type, checked first) move
    /// there; files from the Finder are imported as new saves.
    func drop(_ providers: [NSItemProvider], on space: Space, folder: String? = nil) {
        Task { @MainActor in
            var ids: [String] = []
            var files: [URL] = []
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.creativeVaultSave.identifier),
                   let drag = await provider.loadSaveDrag() {
                    ids.append(contentsOf: drag.ids)
                } else if let url = await provider.loadFileURL() {
                    files.append(url)
                }
            }
            let saves = ids.compactMap { snapshot.item(id: $0) } + files.compactMap(savedItem(at:))
            let newFiles = files.filter { savedItem(at: $0) == nil }
            if !saves.isEmpty { move(saves, to: space, folder: folder) }
            if !newFiles.isEmpty { importFiles(newFiles, into: space) }
        }
    }

    /// The save whose folder this is, when it is in this library.
    func savedItem(at url: URL) -> SavedItem? { snapshot.item(atFolder: url) }

    /// Things dropped on a space: cards (save folders of this library) move there, files are
    /// imported as new saves.
    func drop(_ urls: [URL], on space: Space) {
        let saves = urls.compactMap(savedItem(at:))
        let files = urls.filter { savedItem(at: $0) == nil }
        if !saves.isEmpty { move(saves, to: space) }
        if !files.isEmpty { importFiles(files, into: space) }
    }

    /// A copy is a new save: it needs a free save and counts like one. A copy of a note is a
    /// note, which never needs one.
    func duplicate(_ item: SavedItem) {
        guard let store else { return }
        guard !CountedWrites.countsAsSave(item.kind) || !licenceBlocksSaving() else { return }
        if item.kind == .note { noteEditor?.saveNow() }
        do {
            let copy = try CountedWrites(store: store, licence: licenceStore).duplicate(item)
            duplicatedHere.insert(copy.id)
            licence = licenceStore.load()
            reload()
        } catch LicenceError.trialEnded {
            licence = licenceStore.load()
            dialog = .trialEnded
        } catch {
            showError("Couldn\u{2019}t duplicate \u{201C}\(item.title)\u{201D}. Check that your Mac has free space, then try again.")
        }
    }

    /// The ways the app adds saves, each checked and counted.
    func countedWrites(_ store: LibraryStore) -> CountedWrites {
        CountedWrites(store: store, licence: licenceStore)
    }

    func showInFinder(_ item: SavedItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.folderURL])
    }

    /// Opens the page a save came from in the default browser. A section or an animation
    /// opens scrolled to the saved part, by a text fragment of its first visible words
    /// (`SourceLink`); without words it is the plain page. A file from this Mac is shown in
    /// the Finder instead. Nothing but `http` and `https` is ever opened.
    func openSource(_ item: SavedItem) {
        if SourceLink.isLocal(item.save) { showInFinder(item); return }
        let html = item.kind == .section || item.kind == .motion ? store?.readText(item.htmlURL, limit: 64 * 1024) : nil
        guard let url = SourceLink.openURL(for: item.save, html: html) else {
            show(Toast(style: .info, message: "\u{201C}\(item.title)\u{201D} has no web address to open"))
            return
        }
        if !NSWorkspace.shared.open(url) { showError("Couldn\u{2019}t open \(item.domain). Use Copy Link and paste it into your browser.") }
    }

    func copyLink(_ item: SavedItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.save.source.url, forType: .string)
        show(Toast(style: .success, message: "Link copied"))
    }

    // MARK: Copy for AI

    func copyForAIText(_ item: SavedItem, settings: CopyForAISettings? = nil) -> String {
        let settings = settings ?? self.settings.copyForAI
        return CopyForAI.build(copyForAIInput(item, settings: settings), settings: settings)
    }

    func copyForAIInput(_ item: SavedItem, settings: CopyForAISettings) -> CopyForAI.Input {
        switch item.kind {
        case .prompt, .code, .board, .note, .book:
            // The whole text, up to 1 or 2 MB, never readText's 512 KB.
            let results = item.resultURLs.count
            let pictures = item.kind == .board ? item.boardImageURLs.count : results
            let attachment: CopyForAI.Input.Attachment = item.kind == .code || item.kind == .note || item.kind == .book || pictures == 0 || !settings.screenshot
                ? .none : (pictures == 1 && item.kind == .prompt ? .image : .contactSheet)
            return CopyForAI.Input(
                save: item.save,
                text: item.kind == .board ? nil : store?.readSaveText(item),
                results: results,
                captions: (item.save.board?.items ?? []).map { $0.caption ?? "" },
                attachment: attachment
            )
        case _ where CopyForAI.isContent(item.kind):
            // Animations, links, posts, videos and images: their content, never their code.
            return CopyForAI.Input(save: item.save, attachment: CopyForAI.attachment(for: item, settings: settings))
        default:
            let html = settings.code ? store?.readText(item.htmlURL) : nil
            let css = settings.code ? store?.readText(item.cssURL) : nil
            return CopyForAI.Input(save: item.save, html: html, css: css, hasScreenshot: item.previewURL != nil, hasImage: item.imageURL != nil)
        }
    }

    /// The save whose Copy for AI button reads "Copied" for a moment.
    var copiedID: String?

    /// Copy for AI, the same from every place it runs (the card's capsule, menus, the
    /// inspector, ⇧⌘C, the book page), by what the save is (docs/spec.md section 5): saves
    /// with code inside paste the code with their screenshot; an animation pastes its video
    /// file and its link; links, posts, videos and images paste their title, link and picture.
    /// Always one clipboard item, so a single paste in a chat carries all of it.
    ///
    /// `inline`: from a Copy for AI button, which also confirms in place ("Copied" with a
    /// check for 1.5 s). The short toast always shows, since Copy for AI often runs from a
    /// menu or the keyboard.
    func copyForAI(_ item: SavedItem, inline: Bool = false) {
        guard filesHere(copyForAIFiles(item), then: "Copy for AI") else { return }
        if [.prompt, .code, .board, .note, .book].contains(item.kind) { return copyKindForAI(item, inline: inline) }
        let options = settings.copyForAI
        let input = copyForAIInput(item, settings: options)
        let support = AppPaths.supportDirectory
        let video = input.attachment == .video ? item.videoURL : nil
        // The part alone, the post's picture or the original image, never the whole page.
        let picture = item.kind == .motion || input.attachment == CopyForAI.Input.Attachment.none
            ? nil : (CopyForAI.isContent(item.kind) || options.screenshot ? item.previewURL : nil)
        let id = item.id
        let title = item.title
        Task { @MainActor [weak self] in
            // Off the main thread: a video on another volume is a real copy, not a clone.
            let (png, file) = await Task.detached { () -> (Data?, URL?) in
                let png = picture.flatMap(AppModel.pastePNG)
                let file = video.map { url in (try? PasteCache(support: support).copy(of: url, id: id, title: title)) ?? url }
                return (png, file.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil })
            }.value
            guard let self else { return }
            let made = CopyForAI.clipboard(input, settings: options, png: png, video: file)
            guard !made.entry.isEmpty else {
                self.show(Toast(style: .info, message: "\u{201C}\(title)\u{201D} has no video or link to copy"))
                return
            }
            made.entry.write(to: NSPasteboard.general)
            self.show(Toast(style: .success, message: made.summary))
            guard inline else { return }
            withAnimation(Motion.fade) { self.copiedID = id }
            try? await Task.sleep(for: .seconds(1.5))
            if self.copiedID == id { withAnimation(Motion.fade) { self.copiedID = nil } }
        }
    }

    /// Copy Image: the picture alone, as PNG.
    func copyImage(_ item: SavedItem) {
        guard let url = Self.peekURL(item), let png = Self.pastePNG(url) else {
            show(Toast(style: .info, message: "\u{201C}\(item.title)\u{201D} has no picture to copy"))
            return
        }
        let entry = NSPasteboardItem()
        entry.setData(png, forType: .png)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([entry])
        show(Toast(style: .success, message: "Image copied"))
    }

    /// Copy Code: the saved HTML, then the CSS.
    func copyCode(_ item: SavedItem) {
        let parts = [store?.readText(item.htmlURL, limit: 4 * 1024 * 1024), store?.readText(item.cssURL, limit: 4 * 1024 * 1024)].compactMap { $0 }
        guard !parts.isEmpty else { return }
        copyText(parts.joined(separator: "\n\n"), confirmation: "Code copied")
    }

    /// PNG bytes of a saved image for the clipboard. SVG and anything ImageIO cannot read are
    /// drawn by AppKit.
    nonisolated static func pastePNG(_ url: URL) -> Data? {
        if let data = PasteImage.pngData(from: url) { return data }
        guard let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }

    func copyText(_ text: String, confirmation: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        show(Toast(style: .success, message: confirmation))
    }

    /// The files Copy for AI reads for a save, with the settings it uses.
    private func copyForAIFiles(_ item: SavedItem) -> [URL] {
        CopyForAI.files(for: item, settings: settings.copyForAI)
    }

    /// True when every file an action reads is on this Mac. Otherwise nothing happens, the
    /// files are asked for, and a toast says to try again in a moment.
    private func filesHere(_ urls: [URL], then action: String) -> Bool {
        guard !cloud.notLocal(urls).isEmpty else { return true }
        show(Toast(style: .info, message: "This save is still downloading from \(cloud.provider). Click \(action) again in a moment."))
        return false
    }

    // MARK: Exports

    func export(_ format: ColourExport, item: SavedItem) {
        let colours = item.save.colours ?? []
        guard !colours.isEmpty else { return }
        let title = "\(item.title), from \(item.domain)"
        let data = ColourExporter.export(format, colours: colours, title: title)
        guard let ext = format.fileExtension else {
            copyText(String(decoding: data, as: UTF8.self), confirmation: "Figma variables copied")
            return
        }
        saveFile(data, suggestedName: "\(FolderNames.slug(item.title).isEmpty ? "colours" : FolderNames.slug(item.title)).\(ext)")
    }

    /// Saves a copy of the original image, byte for byte, where the user picks.
    func exportImage(_ item: SavedItem) {
        guard let source = item.imageURL, filesHere([source], then: "Export") else { return }
        let slug = FolderNames.slug(item.title)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(slug.isEmpty ? "image" : slug).\(source.pathExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let fm = FileManager.default
        do {
            // The panel already asked before replacing a file.
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.copyItem(at: source, to: destination)
            show(Toast(style: .success, message: "Saved \(destination.lastPathComponent)"))
        } catch {
            showError("Couldn\u{2019}t save \(destination.lastPathComponent) there. Choose another folder and try again.")
        }
    }

    /// Shows the saved font files in the Finder, selected.
    func showFontFiles(_ item: SavedItem) {
        guard !item.fontURLs.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(item.fontURLs)
    }

    /// Writes fonts.css and copies the saved font files into a folder the user picks.
    func exportFonts(_ item: SavedItem) {
        guard filesHere(item.fontURLs, then: "Export") else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export here"
        panel.message = "Choose a folder for the fonts and fonts.css"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let fm = FileManager.default
        do {
            var paths: [String] = []
            let fontsFolder = folder.appendingPathComponent("fonts", isDirectory: true)
            if !item.fontURLs.isEmpty { try fm.createDirectory(at: fontsFolder, withIntermediateDirectories: true) }
            for url in item.fontURLs {
                let destination = fontsFolder.appendingPathComponent(url.lastPathComponent)
                if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                try fm.copyItem(at: url, to: destination)
                paths.append("fonts/\(url.lastPathComponent)")
            }
            let css = FontExporter.css(fonts: item.save.fonts ?? [], fontFiles: paths, title: "\(item.title), from \(item.domain)")
            try Data(css.utf8).write(to: folder.appendingPathComponent("fonts.css"))
            show(Toast(style: .success, message: "Exported fonts.css"))
        } catch {
            showError("Couldn\u{2019}t export the fonts there. Choose another folder and try again.")
        }
    }

    func saveFile(_ data: Data, suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            show(Toast(style: .success, message: "Saved \(url.lastPathComponent)"))
        } catch {
            showError("Couldn\u{2019}t save \(url.lastPathComponent) there. Choose another folder and try again.")
        }
    }

    /// One .zip with every save, its code and files.
    func exportLibrary() {
        guard let root = libraryURL else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "CreativeVault \(Date().formatted(.iso8601.year().month().day())).zip"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        if let provider = libraryLocation.providerName {
            // Every save is read, so the ones still in the cloud download first, here.
            if let space = librarySpace, space.free < libraryUsage.totalBytes {
                showError(LibraryError.diskFull(needed: libraryUsage.totalBytes, free: space.free).localizedDescription)
                return
            }
            show(Toast(style: .info, message: "Exporting the library. Saves still in \(provider) download first, so this can take a while."))
        } else {
            show(Toast(style: .info, message: "Exporting the library…"))
        }
        zip(root, to: destination, name: "the library")
    }

    /// Zips a folder with ditto off the main thread. Success is said only when ditto
    /// finished without an error.
    private func zip(_ folder: URL, to destination: URL, name: String) {
        Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", folder.path, destination.path]
            do {
                try process.run()
                process.waitUntilExit()
                let ok = process.terminationStatus == 0
                await MainActor.run { [weak self] in
                    if ok { self?.show(Toast(style: .success, message: "Exported \(destination.lastPathComponent)")) }
                    else { self?.showError("Couldn\u{2019}t export \(name). Check that there\u{2019}s free space where you saved it, then try again.") }
                }
            } catch {
                await MainActor.run { [weak self] in self?.showError("Couldn\u{2019}t export \(name). Check that there\u{2019}s free space where you saved it, then try again.") }
            }
        }
    }

    // MARK: Spaces

    /// A new space, in `colour` or the next colour not used yet.
    @discardableResult
    func createSpace(named name: String, colour: SpaceColour? = nil) -> Space? {
        guard let store else { return nil }
        do {
            let space = try store.createSpace(name: name, colour: colour)
            reload()
            withCVAnimation { route = .library(.space(space.folder)) }
            return space
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t create that space. Try again."))
            return nil
        }
    }

    func renameSpace(_ space: Space, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let store, !trimmed.isEmpty else { return }
        var info = space.info
        info.name = trimmed
        do { try store.updateSpace(space.folder, info: info); reload() } catch { showError(Self.message(for: error, otherwise: "Couldn\u{2019}t update \(space.name). Try again.")) }
    }

    // MARK: Folders

    /// New Folder (⇧⌘N): in the space or folder on screen, else it says where to go first.
    func requestNewFolder(in space: Space? = nil) {
        if let space = space ?? currentSpace {
            withCVAnimation { dialog = .newFolder(space) }
        } else {
            show(Toast(style: .info, message: "Open a space first, then make a folder in it."))
        }
    }

    /// The space on screen: the space page, or the space of the folder page.
    var currentSpace: Space? {
        switch route {
        case .library(.space(let folder)), .library(.folder(space: let folder, name: _)): space(folder)
        default: nil
        }
    }

    func createFolder(named name: String, in space: Space) {
        guard let store else { return }
        do {
            let folder = try store.createFolder(named: name, inSpace: space.folder)
            expandedSpaces.insert(space.folder)
            show(Toast(style: .success, message: "Made the folder \(SpaceFolder(name: folder, saveCount: 0).displayName) in \(space.name)"))
            reload()
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t create that folder. Try again."))
        }
    }

    func renameFolder(_ folder: SpaceFolder, in space: Space, to name: String) {
        guard let store else { return }
        noteEditor?.saveNow()
        do {
            let renamed = try store.renameFolder(folder.name, inSpace: space.folder, to: name)
            if route == .library(.folder(space: space.folder, name: folder.name)) {
                route = .library(.folder(space: space.folder, name: renamed))
            }
            reload()
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t rename \(folder.displayName). Try again."))
        }
    }

    func requestTrashFolder(_ folder: SpaceFolder, in space: Space) {
        withCVAnimation { dialog = .trashFolder(space, folder) }
    }

    func trashFolder(_ folder: SpaceFolder, in space: Space) {
        guard let store else { return }
        noteEditor?.saveNow()
        do {
            try store.trashFolder(folder.name, inSpace: space.folder)
            if route == .library(.folder(space: space.folder, name: folder.name)) { route = .library(.space(space.folder)) }
            show(Toast(style: .success, message: "Moved the folder \(folder.displayName) to the Trash"))
            reload()
        } catch {
            showError("Couldn\u{2019}t move \(folder.displayName) to the Trash. Use Show in Finder to delete it there.")
        }
    }

    func showInFinder(_ folder: SpaceFolder, in space: Space) {
        NSWorkspace.shared.activateFileViewerSelecting([space.url.appendingPathComponent(folder.name, isDirectory: true)])
    }

    /// Changes a space's colour at once; ⌘Z puts the old one back.
    func setColour(_ colour: SpaceColour, for space: Space) {
        guard let store else { return }
        // The space a menu holds may be older than the library: read it again.
        let current = snapshot.spaces.first { $0.folder == space.folder } ?? space
        guard colour != current.colour else { return }
        let before = current.colour
        var info = current.info
        info.colour = colour
        do {
            try store.updateSpace(current.folder, info: info)
            // Shown at once, as rename and star are, so an Undo pressed before the reload lands
            // compares against the new colour and puts the old one back.
            if let index = snapshot.spaces.firstIndex(where: { $0.folder == current.folder }) {
                snapshot.spaces[index].info.colour = colour
            }
            reload()
            registerUndo("Change Colour") { model in
                guard let now = model.snapshot.spaces.first(where: { $0.folder == current.folder }) else { return }
                model.setColour(before, for: now)
            }
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t update \(current.name). Try again."))
        }
    }

    func togglePin(_ space: Space) {
        guard let store else { return }
        var info = space.info
        info.pinned.toggle()
        do { try store.updateSpace(space.folder, info: info); reload() } catch { showError(Self.message(for: error, otherwise: "Couldn\u{2019}t update \(space.name). Try again.")) }
    }

    func showInFinder(_ space: Space) {
        NSWorkspace.shared.activateFileViewerSelecting([space.url])
    }

    /// Move space to Trash asks first: it takes every save in the space with it.
    func requestTrashSpace(_ space: Space) {
        withCVAnimation { dialog = .trashSpace(space) }
    }

    func trashSpace(_ space: Space) {
        guard let store else { return }
        do {
            try store.trashSpace(space.folder)
            if case .library(.space(space.folder)) = route { route = .library(.all) }
            show(Toast(style: .success, message: "Moved \(space.name) to the Trash"))
            reload()
        } catch {
            showError("Couldn\u{2019}t move \(space.name) to the Trash. Use Show in Finder to delete it there.")
        }
    }

    func exportSpace(_ space: Space) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(space.name).zip"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        show(Toast(style: .info, message: "Exporting \(space.name)…"))
        zip(space.url, to: destination, name: space.name)
    }

    /// A folder of a space as a zip, like Export for a space.
    func exportFolder(_ folder: SpaceFolder, in space: Space) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(folder.displayName).zip"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        show(Toast(style: .info, message: "Exporting \(folder.displayName)…"))
        zip(space.url.appendingPathComponent(folder.name, isDirectory: true), to: destination, name: folder.displayName)
    }

    /// The space new imports go to when the page is not a space: the first one.
    /// Spaces are only ever made by the user, so with none yet this asks for one.
    func defaultSpace(askIfNone: Bool = true) -> Space? {
        if case .library(.space(let folder)) = route, let space = space(folder) { return space }
        if case .library(.folder(let folder, _)) = route, let space = space(folder) { return space }
        if let first = snapshot.spaces.first { return first }
        if askIfNone {
            show(Toast(style: .info, message: "Create a space first. Your saves will go into it."))
            dialog = .newSpace
        }
        return nil
    }

    // MARK: Importing

    /// Dropped or imported files become saves. Each one counts as a save for the licence.
    func importFiles(_ urls: [URL], into space: Space? = nil) {
        // Kindle's My Clippings.txt and a Readwise export are highlights, never text saves.
        let highlights = urls.filter { HighlightImport.source(of: $0) != nil }
        if !highlights.isEmpty { importHighlights(highlights, into: space) }
        let urls = urls.filter { !highlights.contains($0) }
        guard !urls.isEmpty else { return }
        guard let store, let target = space ?? defaultSpace() else { return }
        var saved = 0
        var skipped = 0
        var skills = 0
        for url in urls {
            guard !licenceBlocksSaving() else { break }
            let skillFolder = LibraryStore.skillFile(in: url) != nil
            guard LibraryStore.ImportKind.of(url) != nil || skillFolder else { skipped += 1; continue }
            if skillFolder { skills += 1 }
            do {
                // Counted only when the file was read and written.
                if try countedWrites(store).importFile(url, into: target.folder) != nil { saved += 1 } else { skipped += 1 }
                licence = licenceStore.load()
            } catch LicenceError.trialEnded {
                licence = licenceStore.load()
                dialog = .trialEnded
                break
            } catch let error as LibraryError {
                // Too long or too big: the store's own sentence names the file and what to do.
                showError(Self.message(for: error, otherwise: "Couldn\u{2019}t import \(url.lastPathComponent). Check that it opens on your Mac, then try again."))
            } catch {
                showError("Couldn\u{2019}t import \(url.lastPathComponent). Check that it opens on your Mac, then try again.")
            }
        }
        if skills > 0, saved > 0 {
            show(Toast(style: .success, message: "Saved SKILL.md as a skill. The rest of the folder wasn\u{2019}t kept."))
        } else if saved > 0 {
            show(Toast(style: .success, message: "Saved \(Formatting.plural(saved, "file")) to \(target.name)"))
        }
        if skipped > 0 { show(Toast(style: .info, message: "Skipped \(Formatting.plural(skipped, "file")). CreativeVault imports images, icons, fonts, videos, text and code.")) }
        reload()
    }

    func importWithPanel(into space: Space? = nil) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Import"
        panel.message = "Images, icons, fonts, videos, text and code files become saves"
        guard panel.runModal() == .OK else { return }
        importFiles(panel.urls, into: space)
    }

    /// Adds a post or video by link (Content › Add a post). Counts as a save.
    func addPost(url string: String, into space: Space?) -> Bool {
        guard let store, let target = space ?? defaultSpace() else { return false }
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        // Magic links, ?token= and signed addresses never reach save.json or Copy for AI.
        text = URLScrub.scrub(text)
        guard let url = URL(string: text), let host = url.host(), url.scheme == "https" || url.scheme == "http" else {
            showError("That doesn\u{2019}t look like a link. Copy the address from your browser and paste it here.")
            return false
        }
        guard !licenceBlocksSaving() else { return false }
        let domain = Platform.normalisedDomain(host)
        let kind: SaveKind = Platform(domain: domain)?.isVideo == true ? .video : .post
        let save = Save(id: ULID.make(), kind: kind, title: url.absoluteString, source: .init(url: url.absoluteString, domain: domain), space: target.folder, createdAt: Date())
        do {
            try countedWrites(store).write(save)
            licence = licenceStore.load()
            show(Toast(style: .success, message: "Saved to \(target.name)"))
            reload()
            return true
        } catch LicenceError.trialEnded {
            licence = licenceStore.load()
            dialog = .trialEnded
            return false
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save that link. Try again."))
            return false
        }
    }

    // MARK: Capture

    /// Opens the browser, where ⌃ ⇧ C (or the key set there) starts capturing. The app
    /// cannot capture by itself, so it never says it does.
    func startCapture() {
        guard !licenceBlocksSaving() else { return }
        guard openChrome() else { return }
        show(Toast(style: .info, message: "In \(browserName), press \(pickerShortcut) on any page to start capturing."))
    }

    /// The Chromium browser to capture in: the default browser when it is one, else the first
    /// installed (Chrome, Arc, Brave, Edge, Chromium).
    let captureBrowser: ChromiumBrowser? = {
        let workspace = NSWorkspace.shared
        let defaultBrowser = URL(string: "https://example.org").flatMap { workspace.urlForApplication(toOpen: $0) }.flatMap { Bundle(url: $0)?.bundleIdentifier }
        return ChromiumBrowser.pick(defaultBrowser: defaultBrowser) { workspace.urlForApplication(withBundleIdentifier: $0) != nil }
    }()

    /// "Chrome", "Arc", "Brave" or "Edge", for buttons and hints.
    var browserName: String { captureBrowser?.name ?? "Chrome" }

    /// Opens the capture browser, at `url` when given. Returns false, after saying why, when
    /// there is none.
    @discardableResult
    func openChrome(url: URL? = nil) -> Bool {
        let workspace = NSWorkspace.shared
        guard let browser = captureBrowser, let app = workspace.urlForApplication(withBundleIdentifier: browser.bundleID) else {
            showError("CreativeVault saves from Chrome, Arc, Brave or Edge. Install one of them to start capturing.")
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        if let url {
            workspace.open([url], withApplicationAt: app, configuration: configuration)
        } else {
            workspace.openApplication(at: app, configuration: configuration)
        }
        return true
    }

    // MARK: Links

    /// Answers `creativevault://open`, `save/<id>` and `settings` (`AppLink`). A save that is
    /// not in the library yet (still being written, or arriving from iCloud) opens as soon as
    /// it is, or after a few seconds the app says so.
    func handle(_ url: URL) {
        guard let link = AppLink(url: url) else { return }
        NSApp.activate(ignoringOtherApps: true)
        isSearchOpen = false
        switch link {
        case .open:
            withCVAnimation {
                route = .library(.all)
                openSaveID = nil
            }
        case .settings:
            withCVAnimation { route = .settings(.general) }
        case .licence:
            // From a checkout success page: Settings › Licence with Restore purchase. A build with
            // no Polar settings has nothing to restore yet, so it shows the Licence page alone.
            withCVAnimation { route = .settings(.licence) }
            refreshLicence()
            if purchasePageURL != nil, !licenceStore.ownerBuild, licenceStatus != .licensed, !dialogBusy {
                dialog = .restorePurchase(afterUnlock: true)
            }
        case .save(let id):
            if case .library = route {} else { route = .library(.all) }
            if snapshot.item(id: id) != nil {
                withCVAnimation { openSaveID = id }
                return
            }
            pendingLinkID = id
            reload()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard let self, self.pendingLinkID == id else { return }
                self.pendingLinkID = nil
                let message = self.libraryLocation.providerName.map { "That save hasn\u{2019}t arrived yet. If it\u{2019}s syncing from \($0), it will appear in All saves soon." }
                    ?? "That save hasn\u{2019}t arrived yet. It will appear in All saves soon."
                self.show(Toast(style: .info, message: message))
            }
        }
    }

    // MARK: Licence

    func refreshLicence() { licence = licenceStore.load() }

    /// True when the licence stops a save, after saying why: the trial ended dialog, or, when
    /// the licence could not be read, an error with Retry (never "trial ended" for that).
    func licenceBlocksSaving() -> Bool {
        refreshLicence()
        switch licenceStatus {
        case .trialEnded:
            dialog = .trialEnded
            return true
        case .unreadable:
            showError("Couldn\u{2019}t check your licence. Your saves are safe. Click Try again.") { [weak self] in self?.refreshLicence() }
            return true
        case .trial, .licensed:
            return false
        }
    }

    enum LicenceActivationResult: Equatable {
        case unlocked
        case macsInUse
        case failed(String)
    }

    /// Restore purchase: activates this Mac with `key`.
    func activateLicence(key: String) async -> LicenceActivationResult {
        guard let checker = licenceChecker else {
            return .failed(LicenceDisplay.activationMessage(machine == nil ? .storeUnavailable : .polar(.unavailable)))
        }
        do {
            _ = try await checker.activate(key: key)
            refreshLicence()
            return .unlocked
        } catch .polar(.activationLimitReached) {
            return .macsInUse
        } catch {
            refreshLicence()
            return .failed(LicenceDisplay.activationMessage(error))
        }
    }

    /// Deactivate this Mac. Nil when it worked, else the inline error.
    func deactivateThisMac() async -> String? {
        guard let checker = licenceChecker else { return LicenceDisplay.deactivationMessage(.notThisMac) }
        do {
            try await checker.deactivateThisMac()
            refreshLicence()
            return nil
        } catch {
            return LicenceDisplay.deactivationMessage(error)
        }
    }

    /// True when Settings › Licence offers Deactivate this Mac.
    var canDeactivateThisMac: Bool { licenceChecker?.canDeactivateThisMac(licence) ?? false }

    /// The record came from another Mac and joins the licence at the next check (states 4 and 5).
    var licenceMovedHere: Bool { licenceChecker?.isMovedHere(licence) ?? false }

    /// The buyer's purchase page at Polar, when this build has Polar settings.
    var purchasePageURL: URL? { PolarConfig.current?.portalURL }

    func openPurchasePage() {
        guard let url = purchasePageURL, !NSWorkspace.shared.open(url) else { return }
        showError("Couldn\u{2019}t open your purchase page. Check that a browser is set as default, then try again.")
    }

    /// Unlock for 49 €: the checkout in the browser, when this build has one, and Restore purchase
    /// to paste the key into after paying.
    func unlock() {
        if let checkout = PolarConfig.current?.checkoutURL, NSWorkspace.shared.open(checkout) {
            dialog = .restorePurchase(afterUnlock: true)
        } else {
            dialog = .restorePurchase(afterUnlock: false)
        }
    }

    func restorePurchase() {
        dialog = .restorePurchase(afterUnlock: false)
    }

    /// Settings › Licence › This Mac, Deactivate this Mac.
    func askToDeactivate() {
        dialog = .deactivateMac
    }

    /// The one time dialog after an online check turned this Mac's licence off, shown the next time
    /// the app is in front with no other dialog open.
    private func showLicenceTurnedOffIfNeeded() {
        refreshLicence()
        guard NSApp.isActive, dialog == nil, let off = licence.turnedOff, !off.shown, licenceStatus != .licensed else { return }
        _ = try? licenceStore.mutate { $0.turnedOff?.shown = true }
        refreshLicence()
        dialog = .licenceTurnedOff
    }

    /// Builds the checker (never for the owner build) and starts the checks: once 5 to 60 seconds
    /// after launch, when the app becomes active, and 10 to 30 seconds after the Mac wakes. Each
    /// checks only when due, never while the Mac is offline, and never in a burst.
    private func startLicenceChecks() {
        guard !licenceStore.ownerBuild else { return }
        do {
            let identity = try licenceStore.machineIdentity()
            machine = identity
            machineName = identity.name
        } catch {
            return // The record cannot be read now: no checker, and Restore purchase says so.
        }
        guard let machine else { return }
        let config = PolarConfig.current
        let service: any LicenceService = config.map { PolarClient(config: $0, session: PolarClient.makeSession()) } ?? UnavailableLicenceService()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        licenceChecker = LicenceChecker(store: licenceStore, service: service, config: config, machine: machine, appVersion: version)
        guard config != nil else { return }

        pathMonitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.networkUp = up
                if up, self.launchCheckWaiting { self.runLicenceCheck(.launch) }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.designcheer.creativevault.network", qos: .utility))
        launchCheckTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Double.random(in: 5...60)))
            guard !Task.isCancelled else { return }
            self?.runLicenceCheck(.launch)
        }
        // NSWorkspace posts wake on its own centre, never NotificationCenter.default.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.wakeCheckTask?.cancel()
                self.wakeCheckTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(Double.random(in: 10...30)))
                    guard !Task.isCancelled else { return }
                    self?.runLicenceCheck(.wake)
                }
            }
        }
    }

    /// One check when the gate lets `trigger` through and Polar is due. Offline, nothing is
    /// touched: not the record, not the gate. A launch check that finds the Mac offline waits for
    /// the network, since the gate lets no other check through before it.
    private func runLicenceCheck(_ trigger: LicenceCheckTrigger) {
        guard let checker = licenceChecker, checker.config != nil else { return }
        guard networkUp, !licenceCheckRunning else {
            if trigger == .launch { launchCheckWaiting = true }
            return
        }
        if trigger == .launch { launchCheckWaiting = false }
        guard licenceGate.allows(trigger, now: LicenceClock.live()) else { return }
        licenceCheckRunning = true
        Task { @MainActor [weak self] in
            let outcome = await checker.checkIfDue()
            guard let self else { return }
            self.licenceCheckRunning = false
            self.refreshLicence()
            switch outcome {
            case .movedHere:
                self.show(Toast(style: .success, message: "CreativeVault is set up on this Mac too."))
            case .turnedOff:
                self.showLicenceTurnedOffIfNeeded()
            default:
                break
            }
        }
    }

    // MARK: Toasts

    /// Info toasts stay 4 s, toasts with an action (Undo) 8 s, an error with an action until
    /// it is closed or used, other errors 8 s. A hovered toast waits (`toastHovered`).
    func show(_ toast: Toast) {
        // The same message again (Copy for AI twice) restarts the toast on screen instead of
        // stacking a copy of it.
        var shown = toast
        if let last = toasts.last, last.message == toast.message, last.style == toast.style, last.actionTitle == toast.actionTitle {
            shown = last
        } else {
            withCVAnimation { toasts.append(toast) }
        }
        // VoiceOver reads a toast as it appears, not only when the user moves to it (WCAG 4.1.3).
        AccessibilityNotification.Announcement(toast.message).post()
        let hasAction = shown.actionTitle != nil
        if shown.style == .error && hasAction { return }
        let id = shown.id
        toastTimers[id, default: 0] += 1
        let timer = toastTimers[id]
        let seconds: Double = hasAction || shown.style == .error ? 8 : 4
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            while let self, self.hoveredToast == id { try? await Task.sleep(for: .seconds(1)) }
            // A later show of the same toast started its own timer.
            guard let self, self.toastTimers[id] == timer else { return }
            self.toastTimers[id] = nil
            self.dismissToast(id)
        }
    }

    @ObservationIgnored private var toastTimers: [UUID: Int] = [:]

    /// The toast under the pointer, which stays until the pointer leaves.
    var hoveredToast: UUID?

    /// A library error's own sentence when it helps (a name taken, an unusable name, a full
    /// disk), else `otherwise`. Never the system's text: it names files and folders in
    /// Apple's words.
    nonisolated static func message(for error: Error, otherwise: String) -> String {
        switch error as? LibraryError {
        case .spaceExists, .folderExists, .invalidName, .diskFull, .spaceNotFound, .fileTooBig, .textTooLong, .changedElsewhere, .missingText, .notOnThisMac:
            error.localizedDescription
        default: otherwise
        }
    }

    func showError(_ message: String, retry: (() -> Void)? = nil) {
        show(Toast(style: .error, message: message, actionTitle: retry == nil ? nil : "Try again", action: retry))
    }

    func dismissToast(_ id: UUID) {
        withCVAnimation { toasts.removeAll { $0.id == id } }
    }

    // MARK: Problems

    /// iCloud Drive is in use but this Mac is not signed in to iCloud, so nothing syncs. The
    /// token is there for an unsigned build too, while signed in (checked on a real Mac).
    var iCloudSyncPaused: Bool {
        libraryLocation.kind == .iCloudDrive && FileManager.default.ubiquityIdentityToken == nil
    }

    /// Settings › Library › Sync: a status from where the library lives, never a switch.
    var syncSubtitle: String {
        switch libraryLocation.kind {
        case .iCloudDrive:
            iCloudSyncPaused ? "Paused \u{00B7} sign in to iCloud in System Settings to sync" : "On \u{00B7} iCloud Drive keeps this library the same on your Macs"
        case .dropbox: "On \u{00B7} Dropbox keeps this library the same on your Macs"
        case .otherCloud(let name): "On \u{00B7} \(name) keeps this folder in sync"
        case .thisMac: "Off \u{00B7} this library is only on this Mac"
        case .externalDrive(let volume): "Off \u{00B7} this library is on \(volume)"
        }
    }

    /// "820 of 1,000 saves are downloaded. The rest download when you open them." Saves whose
    /// info has not arrived yet count among the rest.
    var downloadedSummary: String {
        let total = libraryUsage.saves + snapshot.pending.count
        let here = min(libraryUsage.savesOnThisMac, total)
        return "\(here.formatted()) of \(total.formatted()) saves are downloaded. The rest download when you open them."
    }

    /// Opens System Settings at the Apple Account, where iCloud lives.
    func openICloudSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane")!)
    }

    /// The disk that holds the library is nearly full: under 5 GB or 5 percent free.
    /// The library has no limit of its own, so this is the only storage warning.
    var diskAlmostFull: Bool { librarySpace?.isNearlyFull ?? false }

    /// "12 KB used, 412 GB free on Macintosh HD"; synced, "1.2 GB in iCloud Drive, 340 MB on
    /// this Mac · 412 GB free on Macintosh HD".
    var storageSummary: String {
        if let provider = libraryLocation.providerName {
            // Small files take a whole disk block each, so what is here never reads as more than all.
            let here = min(libraryUsage.localBytes, libraryUsage.totalBytes)
            let used = "\(Formatting.bytes(libraryUsage.totalBytes)) in \(provider), \(Formatting.bytes(here)) on this Mac"
            guard let space = librarySpace else { return used }
            return "\(used) \u{00B7} \(Formatting.bytes(space.free)) free on \(space.volumeName)"
        }
        let used = "\(Formatting.bytes(diskUsage)) used"
        guard let space = librarySpace else { return used }
        return "\(used), \(Formatting.bytes(space.free)) free on \(space.volumeName)"
    }

    /// Opens System Settings › General › Storage.
    func openStorageSettings() {
        let workspace = NSWorkspace.shared
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage"), workspace.open(url) { return }
        workspace.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }
}

/// Command line options for development: `--library <path>` preselects a folder in setup,
/// `--reset-setup` shows the setup flow again, `--window-size 1040x680` sizes the library
/// window, `--reduce-motion` applies the reduced motion path as if macOS asked for it.
/// The app never ships or loads sample content.
struct LaunchOptions {
    var library: URL?
    var resetSetup = false
    var windowSize: CGSize?
    var reduceMotion = false
    /// For checking a page without clicking: `--page space/shapes` opens that page (a
    /// `SaveSort.pageKey`), `--site linear.app` opens that Stack pile on it, and
    /// `--select <id>,<id>` selects those saves.
    var page: LibraryFilter?
    var site: String?
    var selection: [String] = []
    /// `--open <id>` opens that save once the library has loaded.
    var open: String?
    /// `--settings storage` opens that settings page.
    var settings: SettingsPage?
    /// `--live <width>` opens a section's Live tab at that width (0: as captured), and
    /// `--compare` turns Compare on.
    var liveWidth: Int?
    var compare = false
    /// Debug builds only, for checking states: `--search <query>` opens ⌘K with it,
    /// `--results <query>` opens its results grid, `--expand <space>,<space>` opens those
    /// spaces' folders in the sidebar.
    var search: String?
    var results: String?
    /// Debug builds only: `--websites` opens the Websites page, `--scroll-to <id>` scrolls the
    /// page to that save.
    var websites = false
    var scrollTo: String?
    /// Debug builds only: `--setup-ask first-mac` (or `waiting`) shows setup's question for a
    /// synced folder with no library yet, for the folder `--library` names.
    var setupAsk: String?
    var newNote: String?
    var newBook: String?
    var importHighlights: String?
    var importConfirm = false
    var expand: [String] = []

    static var current: LaunchOptions {
        var options = LaunchOptions()
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--library"), index + 1 < args.count {
            options.library = URL(fileURLWithPath: (args[index + 1] as NSString).expandingTildeInPath, isDirectory: true)
        }
        options.resetSetup = args.contains("--reset-setup")
        options.reduceMotion = args.contains("--reduce-motion")
        func value(_ flag: String) -> String? {
            guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
            return args[index + 1]
        }
        options.page = value("--page").flatMap(LibraryFilter.init(pageKey:))
        options.site = value("--site")
        options.selection = value("--select")?.split(separator: ",").map(String.init) ?? []
        options.open = value("--open")
        options.settings = value("--settings").flatMap(SettingsPage.init(rawValue:))
        options.liveWidth = value("--live").flatMap(Int.init)
        options.compare = args.contains("--compare")
        #if DEBUG
        options.search = value("--search")
        options.results = value("--results")
        options.websites = args.contains("--websites")
        options.scrollTo = value("--scroll-to")
        options.expand = value("--expand")?.split(separator: ",").map(String.init) ?? []
        options.setupAsk = value("--setup-ask")
        options.newNote = value("--new-note")
        options.newBook = value("--new-book")
        options.importHighlights = value("--import-highlights")
        options.importConfirm = args.contains("--import-confirm")
        #endif
        if let index = args.firstIndex(of: "--window-size"), index + 1 < args.count {
            let parts = args[index + 1].split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 { options.windowSize = CGSize(width: max(1040, parts[0]), height: max(680, parts[1])) }
        }
        return options
    }
}
