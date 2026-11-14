import CreativeVaultCore
import SwiftUI

/// All saves, Recent, Starred, a space, a folder or a website.
struct LibraryPage: View {
    @Environment(AppModel.self) private var model
    let filter: LibraryFilter

    private var allItems: [SavedItem] { model.items(for: filter) }
    private var items: [SavedItem] { allItems.filter { model.kindFilter.matches($0.kind) } }
    /// Saves still arriving from iCloud on this page. Their kind is not known yet, so a
    /// kinds filter other than All hides them.
    private var allPending: [PendingSave] { model.snapshot.pending(in: filter) }
    private var pending: [PendingSave] { model.kindFilter == .all ? allPending : [] }

    private var space: Space? {
        switch filter {
        case .space(let folder), .folder(let folder, _): model.space(folder)
        default: nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar(title: title, onBack: backAction) {
                ViewModeSwitch()
                CaptureButton()
            }
            if case .space = filter, let space, allItems.isEmpty, allPending.isEmpty, space.folders.isEmpty {
                EmptySpaceView(space: space)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        heading
                        notices
                        if case .space = filter, let space, !space.folders.isEmpty {
                            FoldersSection(space: space)
                            SectionLabel(title: "Saves")
                        }
                        if filter == .all && model.snapshot.items.isEmpty && allPending.isEmpty {
                            NothingSavedYet()
                                .padding(.top, 60)
                        } else {
                            KindsFilterBar(items: allItems)
                            if items.isEmpty && pending.isEmpty {
                                NoMatchesView(filter: filter, hasAny: !allItems.isEmpty || !allPending.isEmpty)
                            } else {
                                switch model.viewMode {
                                case .grid: SaveGrid(items: items, pending: pending)
                                case .list: SaveList(items: items, pending: pending)
                                case .stack: SaveStacks(items: items)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 32)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                    // A click on the page around the saves clears the selection.
                    .background(Color.clear.contentShape(Rectangle()).onTapGesture { model.clearSelection() })
                }
                .scrollIndicators(.automatic)
            }
        }
    }

    private var backAction: (() -> Void)? {
        switch filter {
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
        case .space: space?.name ?? "Space"
        case .folder(_, let name): SpaceFolder(name: name, saveCount: 0).displayName
        case .website(let domain): domain
        }
    }

    private var subtitle: String {
        let count = allItems.count
        switch filter {
        case .all:
            return "\(Formatting.saves(count)) in \(Formatting.plural(model.snapshot.spaces.count, "space"))"
        case .recent:
            return "\(Formatting.saves(count)) from the last 7 days"
        case .starred:
            return count == 0 ? "Star a save to keep it here" : "\(Formatting.saves(count)) you starred"
        case .content:
            return Formatting.saves(count)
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
        PageHeading(title: title, subtitle: subtitle) {
            if let space, case .space = filter {
                Menu {
                    SpaceMenuItems(space: space)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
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
        if model.iCloudSyncPaused, !model.isDismissed("sync-paused") {
            Banner(
                style: .warning,
                title: "iCloud sync is paused",
                message: "Your saves stay on this Mac and sync again when iCloud is back.",
                actionTitle: "Open iCloud settings",
                action: { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane")!) },
                onClose: { model.dismiss("sync-paused") }
            )
        }
        if !model.snapshot.problems.isEmpty, filter == .all {
            Banner(
                style: .error,
                title: "\(Formatting.plural(model.snapshot.problems.count, "save")) could not be read",
                message: "Their save.json is missing a field or is not valid JSON.",
                actionTitle: "Show in Finder",
                action: { NSWorkspace.shared.activateFileViewerSelecting(model.snapshot.problems.map(\.url)) }
            )
        }
    }
}

/// All, Sections, Animations, Images, Icons, Fonts, Colours.
struct KindsFilterBar: View {
    @Environment(AppModel.self) private var model
    let items: [SavedItem]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(KindFilter.allCases) { filter in
                Pill(title: filter.title, isSelected: model.kindFilter == filter) {
                    withCVAnimation { model.kindFilter = filter }
                }
                .accessibilityValue("\(items.filter { filter.matches($0.kind) }.count) saves")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Kinds")
    }
}

/// The folders inside a space, as cards.
private struct FoldersSection: View {
    @Environment(AppModel.self) private var model
    let space: Space

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "Folders")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 16)], alignment: .leading, spacing: 16) {
                ForEach(space.folders) { folder in
                    FolderCard(space: space, folder: folder)
                }
            }
        }
    }
}

private struct FolderCard: View {
    @Environment(AppModel.self) private var model
    let space: Space
    let folder: SpaceFolder
    @ViewState private var hovering = false

    var body: some View {
        Button {
            withCVAnimation { model.route = .library(.folder(space: space.folder, name: folder.name)) }
        } label: {
            HStack(spacing: 12) {
                FolderIcon(colour: space.colour, size: 22)
                VStack(alignment: .leading, spacing: 4) {
                    Text(folder.displayName).textStyle(.label).foregroundStyle(Theme.textPrimary)
                    Text(Formatting.saves(folder.saveCount)).textStyle(.caption).foregroundStyle(Theme.textTertiary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(hovering ? Theme.surfaceControl : Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.panel))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(folder.displayName), \(Formatting.saves(folder.saveCount))")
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
                    Button { model.startCapture() } label: { Label("Open \(model.browserName)", systemImage: "arrow.up.right.square") }
                        .buttonStyle(PillButtonStyle(kind: .primary))
                    Button { model.importWithPanel() } label: { Label("Import files", systemImage: "square.and.arrow.down") }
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
        case .starred: "Star a save from its page or its … menu."
        case .recent: "Saves from the last 7 days show up here."
        default: "Capture a section, an animation, a font or a palette from any website."
        }
    }
}
