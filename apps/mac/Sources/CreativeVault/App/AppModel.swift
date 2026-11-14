import AppKit
import CreativeVaultCore
import Observation
import SwiftUI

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

enum ViewMode: String, CaseIterable, Hashable {
    case list, grid, stack
}

enum LibraryState: Equatable {
    case notConfigured
    case ready
    /// The folder was moved, renamed or its drive is not connected.
    case missing(URL)
}

enum Dialog: Identifiable {
    case delete(SavedItem)
    case deleteAll
    case trialEnded
    case licenceKey
    case newSpace
    case renameSpace(Space)
    case addPost
    case connectAI(AIApp?)

    var id: String {
        switch self {
        case .delete(let item): "delete-\(item.id)"
        case .deleteAll: "delete-all"
        case .trialEnded: "trial-ended"
        case .licenceKey: "licence-key"
        case .newSpace: "new-space"
        case .renameSpace(let space): "rename-\(space.folder)"
        case .addPost: "add-post"
        case .connectAI(let app): "ai-\(app?.rawValue ?? "all")"
        }
    }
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

/// AI apps from Settings › AI connections and the setup flow.
enum AIApp: String, CaseIterable, Identifiable {
    case claude, chatgpt, gemini, grok, perplexity, cursor

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        case .gemini: "Gemini"
        case .grok: "Grok"
        case .perplexity: "Perplexity"
        case .cursor: "Cursor"
        }
    }

    var domain: String {
        switch self {
        case .claude: "claude.ai"
        case .chatgpt: "chatgpt.com"
        case .gemini: "gemini.google.com"
        case .grok: "grok.com"
        case .perplexity: "perplexity.ai"
        case .cursor: "cursor.com"
        }
    }

    /// Apps that can connect over MCP. The others use Copy for AI.
    var supportsMCP: Bool { self != .grok && self != .perplexity }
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
    private(set) var snapshot = LibrarySnapshot.empty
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
        didSet { if oldValue != route { openSaveID = nil } }
    }
    var openSaveID: String?
    var viewMode: ViewMode = .grid
    var kindFilter: KindFilter = .all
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
        applyAppearance()
        if config.setupComplete, let url = config.libraryURL {
            openLibrary(at: url)
        }
        refreshExtensionStatus()
        installChromeHelper()
        loadTextReaderNote()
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
                self.manifest = manifest
                self.diskUsage = usage
                self.librarySpace = space
                self.libraryState = .ready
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

    var licenceStatus: LicenceStatus { licenceStore.status(of: licence) }

    // MARK: Actions on saves

    func open(_ item: SavedItem) {
        withCVAnimation { openSaveID = item.id }
    }

    func closeDetail() {
        withCVAnimation { openSaveID = nil }
    }

    func toggleStar(_ item: SavedItem) {
        mutate(item) { $0.starred.toggle() }
    }

    func rename(_ item: SavedItem, to title: String) {
        let trimmed = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !trimmed.isEmpty else { return }
        mutate(item) { $0.title = trimmed }
    }

    func setNote(_ item: SavedItem, _ note: String) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate(item) { $0.note = trimmed.isEmpty ? nil : trimmed }
    }

    private func mutate(_ item: SavedItem, _ change: (inout Save) -> Void) {
        guard let store else { return }
        var save = item.save
        change(&save)
        do {
            let updated = try store.update(item, with: save)
            replace(updated)
        } catch {
            showError("Could not update \(item.title): \(error.localizedDescription)")
        }
    }

    private func replace(_ item: SavedItem) {
        if let index = snapshot.items.firstIndex(where: { $0.id == item.id }) {
            snapshot.items[index] = item
        }
    }

    func requestDelete(_ item: SavedItem) { dialog = .delete(item) }

    func delete(_ item: SavedItem) {
        guard let store else { return }
        do {
            try store.trash(item)
            if openSaveID == item.id { openSaveID = nil }
            snapshot.items.removeAll { $0.id == item.id }
            show(Toast(style: .success, message: "Moved \u{201C}\(item.title)\u{201D} to the Trash"))
            reload()
        } catch {
            showError("Could not delete \u{201C}\(item.title)\u{201D}: \(error.localizedDescription)")
        }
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

    func move(_ item: SavedItem, to space: Space) {
        guard let store else { return }
        do {
            try store.move(item, toSpace: space.folder)
            show(Toast(style: .success, message: "Moved to \(space.name)"))
            reload()
        } catch {
            showError("Could not move \u{201C}\(item.title)\u{201D}: \(error.localizedDescription)")
        }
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
        guard let url = SourceLink.openURL(for: item.save, html: html) else { return }
        NSWorkspace.shared.open(url)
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
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        var objects: [NSPasteboardWriting] = [text as NSString]
        if settings.copyForAI.screenshot, let url = item.imageURL ?? item.screenshotURL, let image = NSImage(contentsOf: url) {
            objects.append(image)
        }
        pasteboard.writeObjects(objects)
        show(Toast(style: .success, message: "Copied \u{201C}\(item.title)\u{201D} for AI"))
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
        Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", root.path, destination.path]
            do {
                try process.run()
                process.waitUntilExit()
                let ok = process.terminationStatus == 0
                await MainActor.run { [weak self] in
                    if ok { self?.show(Toast(style: .success, message: "Exported \(destination.lastPathComponent)")) }
                    else { self?.showError("Could not export the library.") }
                }
            } catch {
                await MainActor.run { [weak self] in self?.showError("Could not export the library: \(error.localizedDescription)") }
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
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", space.url.path, destination.path]
        do {
            try process.run()
            process.waitUntilExit()
            show(Toast(style: .success, message: "Exported \(destination.lastPathComponent)"))
        } catch {
            showError("Could not export \(space.name): \(error.localizedDescription)")
        }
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

    /// Opens Chrome, where ⌃ ⇧ C (or the key set in Chrome) starts capturing.
    func startCapture() {
        guard !licenceBlocksSaving() else { return }
        openChrome()
        show(Toast(style: .info, message: "In Chrome, press \(Kbd.chromePicker) on any page to start capturing, or the key you set in Chrome"))
    }

    func openChrome(url: URL? = nil) {
        let workspace = NSWorkspace.shared
        guard let chrome = workspace.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            showError("Google Chrome is not installed. CreativeVault captures from Chrome.")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        if let url {
            workspace.open([url], withApplicationAt: chrome, configuration: configuration)
        } else {
            workspace.openApplication(at: chrome, configuration: configuration)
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

    func show(_ toast: Toast) {
        withCVAnimation { toasts.append(toast) }
        // VoiceOver reads a toast as it appears, not only when the user moves to it (WCAG 4.1.3).
        AccessibilityNotification.Announcement(toast.message).post()
        let id = toast.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(toast.style == .error ? 8 : 4))
            self?.dismissToast(id)
        }
    }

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
