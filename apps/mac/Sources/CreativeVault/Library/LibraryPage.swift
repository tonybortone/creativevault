import CreativeVaultCore
import SwiftUI

/// All saves, Recent, Starred, a space, a folder or a website.
struct LibraryPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let filter: LibraryFilter

    private var allItems: [SavedItem] { model.items(for: filter) }
    /// After the kinds chip and the opened pile, in the page's sort (worked out in the model).
    private var items: [SavedItem] { model.shownItems(for: filter) }
    /// Saves still arriving from iCloud on this page. Their kind and site are not known yet,
    /// so a kinds chip other than All or an opened pile hides them.
    private var allPending: [PendingSave] { model.snapshot.pending(in: filter) }
    private var pending: [PendingSave] { model.kindFilter == .all && model.siteFilter == nil ? allPending : [] }
    /// The first save at the top of the scroll view, kept in place when the card size or
    /// the view changes.
    @ViewState private var topEntry: String?
    /// The big heading is in view, so the toolbar does not repeat the page's name.
    @ViewState private var headingVisible = true
    /// New saves that arrived above while scrolled down: the "3 new saves" pill.
    @ViewState private var newAbove = 0
    @ViewState private var newAboveTask: Task<Void, Never>?

    /// Nothing saved anywhere yet, and nothing on its way from iCloud.
    private var libraryEmpty: Bool {
        model.hasLoadedOnce && model.snapshot.items.isEmpty && model.snapshot.pending.isEmpty
    }

    private var isEmptySpace: Bool {
        if case .space = filter, let space, allItems.isEmpty, allPending.isEmpty, space.folders.isEmpty { return true }
        return false
    }

    private var space: Space? {
        switch filter {
        case .space(let folder), .folder(let folder, _): model.space(folder)
        default: nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar(title: title, onBack: backAction, titleVisible: !headingVisible || isEmptySpace) {
                // An empty library keeps one way to start: the empty state's own button.
                if !libraryEmpty { LibraryToolbarControls(filter: filter) }
            }
            if model.hasLoadedOnce, isEmptySpace, let space {
                EmptySpaceView(space: space)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            heading
                                .id(Self.pageTop)
                            notices
                            if case .space = filter, let space, !space.folders.isEmpty {
                                FoldersSection(space: space)
                                SectionLabel(title: "Saves")
                            }
                            if !model.hasLoadedOnce {
                                // The folder is still being read: no empty state, no zeros.
                                EmptyView()
                            } else if filter == .all && model.snapshot.items.isEmpty && allPending.isEmpty {
                                NothingSavedYet()
                                    .padding(.top, 60)
                            } else {
                                KindsFilterBar(page: filter)
                                if items.isEmpty && pending.isEmpty {
                                    NoMatchesView(filter: filter, hasAny: !allItems.isEmpty || !allPending.isEmpty)
                                } else {
                                    // Grid, List and Stack crossfade with a slight scale; no
                                    // morph between thumbnails.
                                    Group {
                                        switch model.viewMode {
                                        case .grid: SaveGrid(items: items, pending: pending, sort: model.sort(for: filter))
                                        case .list: SaveList(items: items, pending: pending, filter: filter)
                                        case .stack: SaveStacks(items: items)
                                        }
                                    }
                                    .id(model.viewMode)
                                    .transition(Motion.swap(reduceMotion))
                                }
                            }
                        }
                        .padding(.horizontal, 32)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                        // A click on the page around the saves clears the selection; a right
                        // click offers the page's own actions.
                        .background(
                            Color.clear.contentShape(Rectangle())
                                .onTapGesture { model.clearSelection() }
                                .contextMenu { PageMenuItems(filter: filter, space: space) }
                        )
                    }
                    .scrollIndicators(.automatic)
                    .tracksPageHeading($headingVisible)
                    .scrollPosition(id: $topEntry, anchor: .top)
                    .onChange(of: model.cardSize) { keepTop(proxy) }
                    .onChange(of: model.viewMode) { keepTop(proxy) }
                    // While a save is open, the hidden grid follows it, so Back grows into
                    // the right card.
                    .onChange(of: model.detailSteps) {
                        if let id = model.openSaveID { proxy.scrollTo("save-\(id)", anchor: .center) }
                    }
                    .onChange(of: model.arrivalTick) { noteArrivals() }
                    // Debug builds: `--scroll-to <id>`, once the saves are on screen.
                    .task(id: model.hasLoadedOnce) {
                        guard model.hasLoadedOnce, let id = model.launchScrollTo else { return }
                        try? await Task.sleep(for: .milliseconds(600))
                        model.launchScrollTo = nil
                        proxy.scrollTo("save-\(id)", anchor: .top)
                    }
                    .onChange(of: topEntry) { _, top in
                        if top == firstEntryID { withCVAnimation { newAbove = 0 } }
                    }
                    .overlay(alignment: .top) {
                        if newAbove > 0 {
                            Button {
                                withCVAnimation {
                                    newAbove = 0
                                    proxy.scrollTo(Self.pageTop, anchor: .top)
                                }
                            } label: {
                                AppLabel(Formatting.plural(newAbove, "new save"), icon: .arrowUp)
                            }
                            .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                            .floatShadow()
                            .padding(.top, 12)
                            .transition(Motion.present(.top, reduceMotion))
                        }
                    }
                    .simultaneousGesture(pinch)
                }
            }
        }
    }

    private static let pageTop = "page-top"

    private var firstEntryID: String? { items.first.map { "save-\($0.id)" } }

    /// Saves arrived while scrolled down a newest first page: offer a way up for 6 s.
    private func noteArrivals() {
        guard model.sort(for: filter) == .newest, model.openSaveID == nil,
              let top = topEntry, top != firstEntryID else { return }
        withCVAnimation { newAbove += model.lastArrivalCount }
        newAboveTask?.cancel()
        newAboveTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withCVAnimation { newAbove = 0 }
        }
    }

    /// After a size or view change, the save that was at the top stays at the top. At the top
    /// of the page nothing moves, so the heading stays in view.
    private func keepTop(_ proxy: ScrollViewProxy) {
        guard let id = topEntry, id != firstEntryID else { return }
        Task { @MainActor in proxy.scrollTo(id, anchor: .top) }
    }

    /// Pinch out for larger cards, in for smaller, one step per pinch, in the Grid.
    private var pinch: some Gesture {
        MagnifyGesture()
            .onEnded { value in
                guard model.viewMode == .grid else { return }
                if value.magnification > 1.15 { model.stepCardSize(larger: true) }
                else if value.magnification < 0.87 { model.stepCardSize(larger: false) }
            }
    }

    private var backAction: (() -> Void)? {
        if model.siteFilter != nil { return { model.closePile() } }
        return switch filter {
        case .folder(let folder, _): { model.route = .library(.space(folder)) }
        case .website: { model.route = .websites }
        default: nil
        }
    }

    private var title: String {
        switch filter {
        case .all: "All saves"
        case .recent: "Recent"
        case .starred: "Starred"
        case .content: "Content"
        case .reading: "Reading"
        case .space: space?.name ?? "Space"
        case .folder(_, let name): SpaceFolder(name: name, saveCount: 0).displayName
        case .website(let domain): domain
        }
    }

    private var subtitle: String {
        let count = allItems.count
        switch filter {
        case .all:
            let spaces = model.snapshot.spaces.count
            return spaces > 1 ? "\(Formatting.saves(count)) in \(Formatting.plural(spaces, "space"))" : Formatting.saves(count)
        case .recent:
            return "\(Formatting.saves(count)) from the last 7 days"
        case .starred:
            // The empty state says how to star; no subtitle repeats it.
            return count == 0 ? "" : "\(Formatting.saves(count)) you starred"
        case .content:
            return Formatting.saves(count)
        case .reading:
            return Formatting.plural(count, "book")
        case .space:
            let folders = space?.folders.count ?? 0
            return folders == 0 ? Formatting.saves(count) : "\(Formatting.saves(count)) · \(Formatting.plural(folders, "folder"))"
        case .folder(let folder, _):
            return "\(Formatting.saves(count)) in \(model.space(folder)?.name ?? folder)"
        case .website:
            let last = allItems.first.map { " · last \(Formatting.age($0.createdAt))" } ?? ""
            return "\(Formatting.saves(count))\(last)"
        }
    }

    @ViewBuilder
    private var heading: some View {
        PageHeading(title: title, subtitle: subtitle, glyph: space?.colour) {
            if let space, !allItems.isEmpty {
                switch filter {
                case .space: CopySpaceForAIButton(space: space)
                case .folder(_, let name): CopySpaceForAIButton(space: space, folder: SpaceFolder(name: name, saveCount: allItems.count))
                default: EmptyView()
                }
            }
            if let space, case .space = filter {
                Menu {
                    SpaceMenuItems(space: space)
                } label: {
                    AppIconImage(.dotsThree, size: 16)
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(Theme.surfacePage, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.lineHairline))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Space actions")
            }
        }
    }

    @ViewBuilder
    private var notices: some View {
        ForEach(model.duplicateNotices.filter { notice in allItems.contains { $0.id == notice.newID } }) { match in
            DuplicateNoticeView(match: match)
                .cvTransition(.top)
        }
        if model.iCloudSyncPaused, !model.isDismissed("sync-paused") {
            Banner(
                style: .warning,
                title: "iCloud sync is paused",
                message: "This Mac isn\u{2019}t signed in to iCloud. Your saves are safe here and sync again once you sign in.",
                actionTitle: "Open iCloud settings",
                action: { model.openICloudSettings() },
                onClose: { model.dismiss("sync-paused") }
            )
        }
        if model.iCloudFull, !model.isDismissed("icloud-full") {
            Banner(
                style: .warning,
                title: "iCloud is full",
                message: "New saves stay on this Mac and sync once there\u{2019}s room in iCloud.",
                actionTitle: "Open iCloud settings",
                action: { model.openICloudSettings() },
                onClose: { model.dismiss("icloud-full") }
            )
        }
        if !model.snapshot.problems.isEmpty, filter == .all {
            Banner(
                style: .error,
                title: "\(Formatting.plural(model.snapshot.problems.count, "save")) can\u{2019}t be opened",
                message: "Their info file was changed outside CreativeVault. Click Show in Finder to fix or delete them.",
                actionTitle: "Show in Finder",
                action: { NSWorkspace.shared.activateFileViewerSelecting(model.snapshot.problems.map(\.url)) }
            )
        }
    }
}

/// All, Sections, Animations, Images, Icons, Fonts, Colours, and the website of an opened
/// Stack pile as one more chosen pill with a close mark.
struct KindsFilterBar: View {
    @Environment(AppModel.self) private var model
    let page: LibraryFilter

    var body: some View {
        let counts = model.kindCounts(for: page)
        // The chips wrap onto a second line when a page has many kinds, never inside a word.
        WrapRow(spacing: 8) {
            // Only the kinds this page has, each with its count, so no chip leads nowhere.
            ForEach(KindFilter.shown(counts: counts, chosen: model.kindFilter)) { filter in
                Pill(title: filter.title, isSelected: model.kindFilter == filter, count: counts[filter] ?? 0) {
                    withCVAnimation { model.kindFilter = filter }
                }
                .accessibilityValue(Formatting.saves(counts[filter] ?? 0))
            }
            if let site = model.siteFilter.map(SitePile.title(of:)) {
                Pill(title: site, isSelected: true, trailingIcon: .x) { model.closePile() }
                    .help("Show every website again")
                    .accessibilityLabel("\(site), filter")
                    .accessibilityHint("Removes the filter and goes back to Stack")
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Kinds")
    }
}

/// The right click menu of the page around the saves: New Folder in a space, New Note, Import Files,
/// Sort By and View As.
struct PageMenuItems: View {
    @Environment(AppModel.self) private var model
    let filter: LibraryFilter
    let space: Space?

    var body: some View {
        if let space {
            Button("New Folder…") { model.requestNewFolder(in: space) }
        }
        Button("New Note") { model.newNote() }
        Button("New Book\u{2026}") { model.newBook() }
        Button("Import Files…") { model.importWithPanel(into: space) }
        Button("Import Highlights\u{2026}") { model.importHighlightsWithPanel(into: space) }
        Divider()
        if model.viewMode != .stack {
            Menu("Sort By") { SortMenuItems(filter: filter) }
        }
        Menu("View As") { ViewAsMenuItems() }
    }
}

/// The folders inside a space, as a compact row of chips that wraps.
private struct FoldersSection: View {
    let space: Space

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "Folders")
            WrapRow(spacing: 8) {
                ForEach(space.folders) { folder in
                    FolderChip(space: space, folder: folder)
                }
            }
        }
    }
}

/// A folder inside a space: its folder icon in the space colour, its name and its count, one click target
/// that opens it. Dropping saves or files on it moves them in; a right click shows its menu.
struct FolderChip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let space: Space
    let folder: SpaceFolder
    @ViewState private var hovering = false
    @ViewState private var targeted = false

    var body: some View {
        Button {
            withCVAnimation { model.route = .library(.folder(space: space.folder, name: folder.name)) }
        } label: {
            HStack(spacing: 8) {
                SpaceFolderIcon(colour: space.colour)
                Text(folder.displayName)
                    .textStyle(.label)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(folder.saveCount == 0 ? "Empty" : "\(folder.saveCount)")
                    .font(CVFonts.mono(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .contentTransition(.numericText(value: Double(folder.saveCount)))
                    .fixedSize()
            }
            .padding(.leading, 10)
            .padding(.trailing, 12)
            // A long name ends in "…" at 260 pt; the count always shows.
            .frame(maxWidth: 260, alignment: .leading)
            .frame(height: 36)
            .background(targeted ? space.colour.tones.tint : hovering ? Theme.surfaceControl : Theme.surfaceCard,
                        in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(targeted ? space.colour.tones.solid : Theme.lineHairline, lineWidth: targeted ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        }
        .buttonStyle(CardPressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.animation(reduceMotion), value: hovering)
        .animation(Motion.animation(reduceMotion), value: targeted)
        .onDrop(of: [.creativeVaultSave, .fileURL], isTargeted: $targeted) { providers in
            model.drop(providers, on: space, folder: folder.name)
            return true
        }
        .contextMenu { FolderMenuItems(space: space, folder: folder) }
        .accessibilityLabel("\(folder.displayName), folder, \(folder.saveCount == 0 ? "empty" : Formatting.saves(folder.saveCount))")
        .accessibilityHint("Opens the folder")
    }
}

/// A gentle press: the card sinks to 0.985 while held.
struct CardPressStyle: ButtonStyle {
    @Environment(\.cvReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(Motion.animation(reduceMotion), value: configuration.isPressed)
    }
}

/// Folder actions, on a folder row in the sidebar (right click and its … button) and on its
/// pocket card.
struct FolderMenuItems: View {
    @Environment(AppModel.self) private var model
    let space: Space
    let folder: SpaceFolder

    var body: some View {
        Button("Rename") { model.sidebarRename = .folder(space: space.folder, name: folder.name) }
        Button("Copy for AI") { model.copyForAI(space, folder: folder) }
            .disabled(folder.saveCount == 0 || model.preparingForAI != nil)
        Button("Export\u{2026}") { model.exportFolder(folder, in: space) }
        Button("Show in Finder") { model.showInFinder(folder, in: space) }
        Divider()
        Button("Move to Trash\u{2026}", role: .destructive) { model.requestTrashFolder(folder, in: space) }
    }
}

/// When a filter or kind leaves nothing to show.
private struct NoMatchesView: View {
    @Environment(AppModel.self) private var model
    let filter: LibraryFilter
    let hasAny: Bool

    var body: some View {
        VStack(spacing: 12) {
            Text(hasAny ? "No \(model.kindFilter.title.lowercased()) here" : emptyTitle)
                .textStyle(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(hasAny ? "Pick another kind or show all." : emptyMessage)
                .textStyle(.callout)
                .fontWeight(.regular)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            if hasAny {
                Button("Show all") { withCVAnimation { model.kindFilter = .all } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
            } else if filter == .all {
                HStack(spacing: 12) {
                    Button { model.startCapture() } label: { AppLabel("Open \(model.browserName)", icon: .arrowSquareOut) }
                        .buttonStyle(PillButtonStyle(kind: .primary))
                    Button { model.importWithPanel() } label: { AppLabel("Import files", icon: .downloadSimple) }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    private var emptyTitle: String {
        switch filter {
        case .starred: "Nothing starred yet"
        case .recent: "Nothing new this week"
        default: "Nothing saved yet"
        }
    }

    private var emptyMessage: String {
        switch filter {
        case .starred: "Click the star on any save to keep it here."
        case .recent: "Saves from the last 7 days show up here."
        default: "Capture a section, an animation, a font or a palette from any website."
        }
    }
}
