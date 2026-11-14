import AppKit
import CreativeVaultCore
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
    case general, storage, capture, copyForAI, ai, licence

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .storage: "Library and storage"
        case .capture: "Capture"
        case .copyForAI: "Copy for AI"
        case .ai: "AI connections"
        case .licence: "Licence and profile"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .storage: "cloud"
        case .capture: "scope"
        case .copyForAI: "chevron.left.forwardslash.chevron.right"
        case .ai: "powerplug"
        case .licence: "checkmark.circle"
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
    case licenceKey
    case newSpace
    case renameSpace(Space)
    case addPost
    case trashSpace(Space)
    case renameSave(SavedItem)
    case newFolder(Space)
    case trashFolder(Space, SpaceFolder)

    var id: String {
        switch self {
        case .deleteAll: "delete-all"
        case .trialEnded: "trial-ended"
        case .licenceKey: "licence-key"
        case .newSpace: "new-space"
        case .renameSpace(let space): "rename-\(space.folder)"
        case .addPost: "add-post"
        case .trashSpace(let space): "trash-space-\(space.folder)"
        case .renameSave(let item): "rename-save-\(item.id)"
        case .newFolder(let space): "new-folder-\(space.folder)"
        case .trashFolder(let space, let folder): "trash-folder-\(space.folder)-\(folder.name)"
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
    @ObservationIgnored private var hasLoadedOnce = false
    /// New saves to check against the others once the Mac has looked at them.
    @ObservationIgnored private var newSaveIDs: Set<String> = []
    /// Copies made with Duplicate, which are meant to look the same.
    @ObservationIgnored private var duplicatedHere: Set<String> = []
    /// Where Back goes from a results page: the page and the save that was open.
    @ObservationIgnored private var resultsReturn: (route: Route, saveID: String?)?
    private(set) var libraryState: LibraryState = .notConfigured
    private(set) var diskUsage: Int64 = 0
    /// Free and total space on the disk that holds the library, read with `diskUsage`.
    private(set) var librarySpace: DiskSpace?
    private(set) var extensionStatus: ExtensionStatus?
    private var watcher: FolderWatcher?
    private var reloadGeneration = 0
    @ObservationIgnored private var codeCache = CodeTextCache()

    // Navigation
    var route: Route = .library(.all) {
        didSet {
            if oldValue != route {
                openSaveID = nil
                clearSelection()
                // A pile's website belongs to the page it was opened on.
                siteFilter = nil
            }
        }
    }
    var openSaveID: String?
    /// A save a `creativevault://save/<id>` link asked for before it was in the library.
    @ObservationIgnored private var pendingLinkID: String?

    /// The three newest saves of each folder, keyed "space/folder", for the pocket cards.
    /// Worked out with the snapshot, so a card never filters thousands of saves.
    private(set) var folderPeeks: [String: [SavedItem]] = [:]

    nonisolated static func folderPeeks(_ items: [SavedItem]) -> [String: [SavedItem]] {
        var groups: [String: [SavedItem]] = [:]
        for item in items {
            guard let folder = item.subfolder else { continue }
            groups["\(item.spaceFolder)/\(folder)", default: []].append(item)
        }
        return groups.mapValues { Array($0.sorted { $0.createdAt > $1.createdAt }.prefix(3)) }
    }

    /// The space or folder being renamed in place in the sidebar.
    var sidebarRename: SidebarRename?

    // Selection, like the Finder: a click selects, ⌘ click toggles, ⇧ click extends from the
    // anchor, ⌘A selects all, Escape clears. Actions on a selected save apply to them all.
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
    var isSearchOpen = false
    var toasts: [Toast] = []
    var dropTarget: String?

    /// Folder chosen on the command line with `--library <path>`, offered in setup.
    let suggestedLibrary: URL?
    /// Library window size from `--window-size <width>x<height>`, for checking small and large windows.
    let launchWindowSize: CGSize?
    /// Debug builds: `--search <query>` opens ⌘K with this query once the library is read.
    var launchSearch: String?
    /// Debug builds: `--open <title>` opens the save with this title once the library is read.
    @ObservationIgnored private var launchOpenTitle: String?
    /// Debug builds: `--results <query>` opens the results grid for this query.
    @ObservationIgnored private var launchResults: String?

    init(configStore: AppConfigStore = AppConfigStore(), licenceStore: LicenceStore = .live(), launch: LaunchOptions = .current) {
        self.configStore = configStore
        self.licenceStore = licenceStore
        var config = configStore.load()
        if launch.resetSetup { config.setupComplete = false }
        self.config = config
        self.licence = licenceStore.load()
        self.suggestedLibrary = launch.library
        self.launchWindowSize = launch.windowSize
        self.launchSearch = launch.search
        self.launchOpenTitle = launch.openTitle
        self.launchResults = launch.results
        Motion.forcedReduce = launch.reduceMotion
        viewMode = config.viewMode
        cardSize = config.cardSize
        applyAppearance()
        if config.setupComplete, let url = config.libraryURL {
            openLibrary(at: url)
            if let page = launch.page { route = .library(page) }
            siteFilter = launch.site
            selection = Set(launch.selection)
        }
        refreshExtensionStatus()
        installChromeHelper()
        loadTextReaderNote()
        refreshBundledExtension()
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
            showError("This copy of CreativeVault has no Chrome extension inside.")
            return false
        }
        do {
            try BundledExtension.install(from: source, to: extensionFolder)
        } catch {
            showError("Could not prepare the Chrome extension: \(error.localizedDescription)")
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
            showError("Could not change Open at login: \(error.localizedDescription)")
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
        do { try configStore.save(copy) } catch { showError("Could not save your settings: \(error.localizedDescription)") }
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
        let store = LibraryStore(root: url)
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
            showError("Could not prepare the library folder: \(error.localizedDescription)")
        }
        self.store = store
        indexer = DerivedIndexer(store: store)
        manifest = store.loadManifest()
        libraryState = .ready
        reload()
        let watcher = FolderWatcher(url: url)
        watcher.start { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
        self.watcher = watcher
    }

    /// Re-reads the folder in the background and rebuilds the search index.
    func reload() {
        guard let store else { return }
        reloadGeneration += 1
        let generation = reloadGeneration
        let codeCache = self.codeCache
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
            // What the Mac already worked out about each save, from `.creativevault/derived`.
            indexer?.loadFromDisk()
            let derived = indexer?.all ?? [:]
            // Only saves whose code files changed are read again.
            let index = SearchIndex(snapshot: snapshot, codeText: { codeCache.text(for: $0, store: store) }, derived: { derived[$0.id] })
            codeCache.keepOnly(snapshot.items)
            let manifest = store.loadManifest()
            let usage = store.diskUsage()
            let space = DiskSpace.of(store.root)
            let peeks = AppModel.folderPeeks(snapshot.items)
            await MainActor.run { [weak self] in
                guard let self, generation == self.reloadGeneration else { return }
                // Saves that arrived while the app is open are checked for duplicates.
                if self.hasLoadedOnce {
                    let known = Set(self.snapshot.items.map(\.id))
                    let arrived = snapshot.items.map(\.id).filter { !known.contains($0) && !self.duplicatedHere.contains($0) }
                    self.newSaveIDs.formUnion(arrived)
                }
                self.hasLoadedOnce = true
                // Later changes animate: a new save springs in and the others make room.
                if self.snapshot.items.isEmpty {
                    self.snapshot = snapshot
                } else {
                    withCVAnimation { self.snapshot = snapshot }
                }
                self.searchIndex = index
                self.folderPeeks = peeks
                self.manifest = manifest
                self.diskUsage = usage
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

    /// The development options that need the library: open a save, open ⌘K with a query.
    private func applyLaunchState() {
        if let title = launchOpenTitle, let item = snapshot.items.first(where: { $0.title == title }) {
            launchOpenTitle = nil
            openSaveID = item.id
        }
        if launchSearch != nil, !isSearchOpen { isSearchOpen = true }
        if let query = launchResults, !snapshot.items.isEmpty {
            launchResults = nil
            showResults(.text(query))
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

    var extensionConnected: Bool {
        guard let status = extensionStatus else { return false }
        return Date().timeIntervalSince(status.lastSeen) < 30 * 24 * 3600
    }

    func updateSettings(_ change: (inout LibrarySettings) -> Void) {
        guard let store else { return }
        var manifest = self.manifest
        change(&manifest.settings)
        guard manifest != self.manifest else { return }
        self.manifest = manifest
        do { try store.saveManifest(manifest) } catch { showError("Could not save the library settings: \(error.localizedDescription)") }
    }

    /// Setup step 1: prepares the library, makes a first space named "Inspiration" when it has
    /// none (renaming happens later in the sidebar), and opens it, so a first save from Chrome
    /// lands there and shows up while setup is still on screen.
    func beginSetup(library url: URL) throws {
        let store = LibraryStore(root: url)
        try store.prepare()
        if store.load().spaces.isEmpty {
            try store.createSpace(name: "Inspiration")
        }
        updateConfig { $0.libraryPath = url.standardizedFileURL.path }
        openLibrary(at: url)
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

    // MARK: Sort and size

    /// The library page on screen, if any.
    var currentFilter: LibraryFilter? {
        if case .library(let filter) = route { return filter }
        return nil
    }

    /// A page's sort, newest first unless it was changed.
    func sort(for filter: LibraryFilter) -> SaveSort {
        config.sorts[SaveSort.pageKey(filter)] ?? .newest
    }

    func setSort(_ sort: SaveSort, for filter: LibraryFilter) {
        let key = SaveSort.pageKey(filter)
        updateConfig { $0.sorts[key] = sort == .newest ? nil : sort }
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
        withCVAnimation { openSaveID = item.id }
    }

    func closeDetail() {
        withCVAnimation { openSaveID = nil }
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

    fileprivate func mutate(_ item: SavedItem, _ change: (inout Save) -> Void) {
        guard let store else { return }
        var save = item.save
        change(&save)
        do {
            let updated = try store.update(item, with: save)
            replace(updated)
        } catch {
            showError("Couldn't update \u{201C}\(item.title)\u{201D}: \(error.localizedDescription)")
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
    nonisolated static func peekURL(_ item: SavedItem) -> URL? { item.imageURL ?? item.previewURL ?? item.screenshotURL }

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
    private func registerUndo(_ name: String, _ handler: @escaping @MainActor (AppModel) -> Void) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { handler(model) }
        }
        undoManager.setActionName(name)
    }

    private func replace(_ item: SavedItem) {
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
        var moved: [(original: URL, trashed: URL)] = []
        var gone: Set<String> = []
        for item in items {
            do {
                if let trashed = try store.trash(item) { moved.append((item.folderURL, trashed)) }
                gone.insert(item.id)
            } catch {
                showError("Couldn't move \u{201C}\(item.title)\u{201D} to the Trash: \(error.localizedDescription)")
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
                showError("Couldn't put \(entry.original.lastPathComponent) back. It is still in the Trash.")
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
            showError("Could not delete the saves: \(error.localizedDescription)")
        }
    }

    func move(_ item: SavedItem, to space: Space, folder: String? = nil) {
        move(targets(for: item), to: space, folder: folder)
    }

    /// Moves saves to a space, or one of its folders; ones already there stay put and are
    /// not counted. ⌘Z moves each back where it was.
    func move(_ items: [SavedItem], to space: Space, folder: String? = nil) {
        guard let store else { return }
        var undo: [(id: String, space: String, folder: String?)] = []
        for item in items where !(item.spaceFolder == space.folder && item.subfolder == folder) {
            do {
                try store.move(item, toSpace: space.folder, subfolder: folder)
                undo.append((item.id, item.spaceFolder, item.subfolder))
            } catch {
                showError("Couldn't move \u{201C}\(item.title)\u{201D}: \(error.localizedDescription)")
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

    /// A copy is a new save: it needs a free save and counts like one.
    func duplicate(_ item: SavedItem) {
        guard let store else { return }
        guard !licenceBlocksSaving() else { return }
        do {
            let copy = try CountedWrites(store: store, licence: licenceStore).duplicate(item)
            duplicatedHere.insert(copy.id)
            licence = licenceStore.load()
            reload()
        } catch LicenceError.trialEnded {
            licence = licenceStore.load()
            dialog = .trialEnded
        } catch {
            showError("Could not duplicate \u{201C}\(item.title)\u{201D}: \(error.localizedDescription)")
        }
    }

    /// The ways the app adds saves, each checked and counted.
    private func countedWrites(_ store: LibraryStore) -> CountedWrites {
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
        if !NSWorkspace.shared.open(url) { showError("Could not open \(item.domain) in your browser.") }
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
        let html = settings.code ? store?.readText(item.htmlURL) : nil
        let css = settings.code ? store?.readText(item.cssURL) : nil
        let input = CopyForAI.Input(save: item.save, html: html, css: css, hasScreenshot: item.screenshotURL != nil, hasImage: item.imageURL != nil)
        return CopyForAI.build(input, settings: settings)
    }

    /// Puts the Markdown (or JSON) on the clipboard, plus the original image of an image save
    /// (or else the screenshot) as a second item.
    func copyForAI(_ item: SavedItem) {
        let text = copyForAIText(item)
        // One clipboard item with both the text and the image, so a single paste in a
        // browser chat carries both (chats read only the first item).
        let entry = NSPasteboardItem()
        entry.setString(text, forType: .string)
        if settings.copyForAI.screenshot, let url = item.imageURL ?? item.screenshotURL, let png = Self.pastePNG(url) {
            entry.setData(png, forType: .png)
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([entry])
        show(Toast(style: .success, message: "Copied \u{201C}\(item.title)\u{201D} for AI"))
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
        guard let source = item.imageURL else { return }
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
            showError("Could not save \(destination.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// Shows the saved font files in the Finder, selected.
    func showFontFiles(_ item: SavedItem) {
        guard !item.fontURLs.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(item.fontURLs)
    }

    /// Writes fonts.css and copies the saved font files into a folder the user picks.
    func exportFonts(_ item: SavedItem) {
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
            showError("Could not export the fonts: \(error.localizedDescription)")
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
            showError("Could not save \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// One .zip with every save, its code and files.
    func exportLibrary() {
        guard let root = libraryURL else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "CreativeVault \(Date().formatted(.iso8601.year().month().day())).zip"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        show(Toast(style: .info, message: "Exporting the library…"))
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
                    else { self?.showError("Could not export \(name).") }
                }
            } catch {
                await MainActor.run { [weak self] in self?.showError("Could not export \(name): \(error.localizedDescription)") }
            }
        }
    }

    // MARK: Spaces

    @discardableResult
    func createSpace(named name: String) -> Space? {
        guard let store else { return nil }
        do {
            let space = try store.createSpace(name: name)
            reload()
            withCVAnimation { route = .library(.space(space.folder)) }
            return space
        } catch {
            showError(error.localizedDescription)
            return nil
        }
    }

    func renameSpace(_ space: Space, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let store, !trimmed.isEmpty else { return }
        var info = space.info
        info.name = trimmed
        do { try store.updateSpace(space.folder, info: info); reload() } catch { showError(error.localizedDescription) }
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
            showError(error.localizedDescription)
        }
    }

    func renameFolder(_ folder: SpaceFolder, in space: Space, to name: String) {
        guard let store else { return }
        do {
            let renamed = try store.renameFolder(folder.name, inSpace: space.folder, to: name)
            if route == .library(.folder(space: space.folder, name: folder.name)) {
                route = .library(.folder(space: space.folder, name: renamed))
            }
            reload()
        } catch {
            showError(error.localizedDescription)
        }
    }

    func requestTrashFolder(_ folder: SpaceFolder, in space: Space) {
        withCVAnimation { dialog = .trashFolder(space, folder) }
    }

    func trashFolder(_ folder: SpaceFolder, in space: Space) {
        guard let store else { return }
        do {
            try store.trashFolder(folder.name, inSpace: space.folder)
            if route == .library(.folder(space: space.folder, name: folder.name)) { route = .library(.space(space.folder)) }
            show(Toast(style: .success, message: "Moved the folder \(folder.displayName) to the Trash"))
            reload()
        } catch {
            showError(error.localizedDescription)
        }
    }

    func showInFinder(_ folder: SpaceFolder, in space: Space) {
        NSWorkspace.shared.activateFileViewerSelecting([space.url.appendingPathComponent(folder.name, isDirectory: true)])
    }

    func setColour(_ colour: SpaceColour, for space: Space) {
        guard let store else { return }
        var info = space.info
        info.colour = colour
        do { try store.updateSpace(space.folder, info: info); reload() } catch { showError(error.localizedDescription) }
    }

    func togglePin(_ space: Space) {
        guard let store else { return }
        var info = space.info
        info.pinned.toggle()
        do { try store.updateSpace(space.folder, info: info); reload() } catch { showError(error.localizedDescription) }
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
            showError(error.localizedDescription)
        }
    }

    func exportSpace(_ space: Space) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(space.name).zip"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        show(Toast(style: .info, message: "Exporting \(space.name)…"))
        zip(space.url, to: destination, name: space.name)
    }

    /// The space new imports go to when the page is not a space: the first one.
    /// Spaces are only ever made by the user, so with none yet this asks for one.
    func defaultSpace(askIfNone: Bool = true) -> Space? {
        if case .library(.space(let folder)) = route, let space = space(folder) { return space }
        if case .library(.folder(let folder, _)) = route, let space = space(folder) { return space }
        if let first = snapshot.spaces.first { return first }
        if askIfNone {
            show(Toast(style: .info, message: "Make a space first, then add your files to it"))
            dialog = .newSpace
        }
        return nil
    }

    // MARK: Importing

    /// Dropped or imported files become saves. Each one counts as a save for the licence.
    func importFiles(_ urls: [URL], into space: Space? = nil) {
        guard let store, let target = space ?? defaultSpace() else { return }
        var saved = 0
        var skipped = 0
        for url in urls {
            guard !licenceBlocksSaving() else { break }
            guard LibraryStore.ImportKind.of(url) != nil else { skipped += 1; continue }
            do {
                // Counted only when the file was read and written.
                if try countedWrites(store).importFile(url, into: target.folder) != nil { saved += 1 } else { skipped += 1 }
                licence = licenceStore.load()
            } catch LicenceError.trialEnded {
                licence = licenceStore.load()
                dialog = .trialEnded
                break
            } catch {
                showError("Could not save \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if saved > 0 { show(Toast(style: .success, message: "Saved \(Formatting.plural(saved, "file")) to \(target.name)")) }
        if skipped > 0 { show(Toast(style: .info, message: "Skipped \(Formatting.plural(skipped, "file")) that could not be read or are not images, fonts or videos")) }
        reload()
    }

    func importWithPanel(into space: Space? = nil) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Import"
        panel.message = "Images, icons, fonts and videos become saves"
        guard panel.runModal() == .OK else { return }
        importFiles(panel.urls, into: space)
    }

    /// Adds a post or video by link (Content › Add a post). Counts as a save.
    func addPost(url string: String, into space: Space?) -> Bool {
        guard let store, let target = space ?? defaultSpace() else { return false }
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let host = url.host(), url.scheme == "https" || url.scheme == "http" else {
            showError("That doesn't look like a link.")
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
            showError(error.localizedDescription)
            return false
        }
    }

    // MARK: Capture

    /// Opens the browser, where ⌃ ⇧ C (or the key set there) starts capturing. The app
    /// cannot capture by itself, so it never says it does.
    func startCapture() {
        guard !licenceBlocksSaving() else { return }
        guard openChrome() else { return }
        show(Toast(style: .info, message: "In \(browserName), press \(Kbd.chromePicker) on any page to start capturing, or the key you set there"))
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
            showError("CreativeVault captures in Chrome, Arc, Brave or Edge, and none of them is installed.")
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
                self.show(Toast(style: .info, message: "That save is not in the library yet. If it is syncing from iCloud, it opens from the library once it arrives."))
            }
        }
    }

    // MARK: Licence

    func refreshLicence() { licence = licenceStore.load() }

    /// True when the licence stops a save, after saying why: the trial ended dialog, or, when
    /// the licence could not be read, an error with Retry (never "trial ended" for that).
    private func licenceBlocksSaving() -> Bool {
        refreshLicence()
        switch licenceStatus {
        case .trialEnded:
            dialog = .trialEnded
            return true
        case .unreadable:
            showError("Couldn\u{2019}t read your licence, try again.") { [weak self] in self?.refreshLicence() }
            return true
        case .trial, .licensed:
            return false
        }
    }

    func activateLicence(key: String) async -> String? {
        do {
            let record = try await UnavailableLicenceActivator().activate(key: key)
            try licenceStore.storeActivation(record)
            refreshLicence()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: Toasts

    /// Info toasts stay 4 s, toasts with an action (Undo) 8 s, an error with an action until
    /// it is closed or used, other errors 8 s. A hovered toast waits (`toastHovered`).
    func show(_ toast: Toast) {
        withCVAnimation { toasts.append(toast) }
        // VoiceOver reads a toast as it appears, not only when the user moves to it (WCAG 4.1.3).
        AccessibilityNotification.Announcement(toast.message).post()
        let hasAction = toast.actionTitle != nil
        if toast.style == .error && hasAction { return }
        let id = toast.id
        let seconds: Double = hasAction || toast.style == .error ? 8 : 4
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            while let self, self.hoveredToast == id { try? await Task.sleep(for: .seconds(1)) }
            self?.dismissToast(id)
        }
    }

    /// The toast under the pointer, which stays until the pointer leaves.
    var hoveredToast: UUID?

    func showError(_ message: String, retry: (() -> Void)? = nil) {
        show(Toast(style: .error, message: message, actionTitle: retry == nil ? nil : "Retry", action: retry))
    }

    func dismissToast(_ id: UUID) {
        withCVAnimation { toasts.removeAll { $0.id == id } }
    }

    // MARK: Problems

    /// iCloud Drive is in use but this Mac is not signed in to iCloud, so nothing syncs.
    var iCloudSyncPaused: Bool {
        guard let url = libraryURL, AppPaths.isInICloudDrive(url) else { return false }
        return FileManager.default.ubiquityIdentityToken == nil
    }

    /// The disk that holds the library is nearly full: under 5 GB or 5 percent free.
    /// The library has no limit of its own, so this is the only storage warning.
    var diskAlmostFull: Bool { librarySpace?.isNearlyFull ?? false }

    /// "12 KB used, 412 GB free on Macintosh HD".
    var storageSummary: String {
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
    /// Debug builds only, for checking states: `--search <query>`, `--open <save title>`,
    /// `--results <query>`.
    var search: String?
    var openTitle: String?
    var results: String?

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
        #if DEBUG
        if let index = args.firstIndex(of: "--search"), index + 1 < args.count { options.search = args[index + 1] }
        if let index = args.firstIndex(of: "--open"), index + 1 < args.count { options.openTitle = args[index + 1] }
        if let index = args.firstIndex(of: "--results"), index + 1 < args.count { options.results = args[index + 1] }
        #endif
        if let index = args.firstIndex(of: "--window-size"), index + 1 < args.count {
            let parts = args[index + 1].split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 { options.windowSize = CGSize(width: max(1040, parts[0]), height: max(680, parts[1])) }
        }
        return options
    }
}
