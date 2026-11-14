import CreativeVaultCore
import SwiftUI

/// Sidebar: search, Library, the Spaces tree, the trial card and Settings.
struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var selection

    var body: some View {
        content.environment(\.sidebarNamespace, selection)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Room for the window controls, 20 px from the top left.
            Color.clear.frame(height: 24)
            Spacer().frame(height: 10)
            SearchFieldButton()
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    SidebarLabel(title: "Library")
                    SidebarItem(title: "All saves", symbol: "square.grid.2x2", tint: Theme.accentBlueSolid, count: model.snapshot.items.count, route: .library(.all))
                    SidebarItem(title: "Recent", symbol: "clock", tint: Theme.accentBlueSolid, count: model.snapshot.count(.recent), route: .library(.recent))
                    SidebarItem(title: "Starred", symbol: "star", tint: Theme.accentYellowSolid, count: model.snapshot.count(.starred), route: .library(.starred))
                    SidebarItem(title: "Content", symbol: "bubble.left", tint: Theme.accentBlueSolid, count: model.snapshot.count(.content), route: .library(.content))
                    SidebarItem(title: "Websites", symbol: "globe", tint: Theme.accentBlueSolid, count: model.snapshot.websites.count, route: .websites)
                    SidebarLabel(title: "Spaces") {
                        IconButton(symbol: "plus", label: "New space", size: 22, bordered: false, tint: Theme.textSecondary) {
                            model.dialog = .newSpace
                        }
                    }
                    ForEach(model.snapshot.spaces) { space in
                        SpaceTreeRow(space: space)
                    }
                }
            }
            .scrollIndicators(.never)
            TrialCard()
            Spacer().frame(height: 6)
            SidebarItem(title: "Settings", symbol: "gearshape", tint: Theme.textSecondary, count: nil, route: .settings(.general), matchesAnySettings: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar")
    }
}

private struct SidebarLabel<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            Text(title)
                .textStyle(.label)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .padding(.horizontal, 8)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }
}

extension SidebarLabel where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// The search field opens the ⌘K command palette.
private struct SearchFieldButton: View {
    @Environment(AppModel.self) private var model
    @ViewState private var hovering = false

    var body: some View {
        Button {
            model.isSearchOpen = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                Text("Search")
                    .textStyle(.labelRegular)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Kbd(keys: "⌘K")
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(Theme.surfaceSelected, in: RoundedRectangle(cornerRadius: Radius.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(hovering ? Theme.lineStrong : Theme.lineHairline))
            .hairlineShadow()
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.panel))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Search the library")
        .accessibilityHint("Command K")
    }
}

/// A Library row. Selected is a white raised row with primary text.
struct SidebarItem: View {
    @Environment(AppModel.self) private var model
    let title: String
    let symbol: String
    let tint: Color
    let count: Int?
    let route: Route
    var matchesAnySettings = false
    @ViewState private var hovering = false

    private var isSelected: Bool {
        if matchesAnySettings, case .settings = model.route { return model.openSaveID == nil }
        return model.route == route && model.openSaveID == nil
    }

    var body: some View {
        Button {
            withCVAnimation {
                model.openSaveID = nil
                model.route = route
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                Spacer()
                if let count {
                    Text(verbatim: String(count))
                        .textStyle(.micro)
                        .foregroundStyle(Theme.textTertiary)
                        .accessibilityLabel(Formatting.saves(count))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.surfaceSelected).hairlineShadow().sidebarSelectionGeometry()
                } else if hovering {
                    RoundedRectangle(cornerRadius: 10).fill(Theme.surfaceControl.opacity(0.6))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A space in the tree, with its folders when open. Files dropped on it are saved there.
private struct SpaceTreeRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let space: Space
    @ViewState private var hovering = false
    @ViewState private var dropTargeted = false

    private var expanded: Bool { model.expandedSpaces.contains(space.folder) }

    private var isSelected: Bool {
        guard model.openSaveID == nil else {
            return model.openItem?.spaceFolder == space.folder
        }
        if case .library(.space(let folder)) = model.route { return folder == space.folder }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    withCVAnimation {
                        if expanded { model.expandedSpaces.remove(space.folder) } else { model.expandedSpaces.insert(space.folder) }
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(space.folders.isEmpty)
                .opacity(space.folders.isEmpty ? 0.5 : 1)
                .accessibilityLabel(expanded ? "Close \(space.name)" : "Open \(space.name)")

                Button {
                    withCVAnimation {
                        model.openSaveID = nil
                        model.route = .library(.space(space.folder))
                    }
                } label: {
                    HStack(spacing: 8) {
                        FolderIcon(colour: space.colour, open: expanded)
                        Text(space.name)
                            .textStyle(.labelRegular)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        if dropTargeted {
                            Text("+")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.textOnInverse)
                                .frame(width: 18, height: 18)
                                .background(Theme.accentBlueSolid, in: Circle())
                        } else {
                            Text(verbatim: String(space.saveCount))
                                .font(CVFonts.mono(size: 13))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(space.name), \(Formatting.saves(space.saveCount))")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.accentBlueTint)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.accentBlueSolid))
                } else if isSelected {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.surfaceSelected).hairlineShadow().sidebarSelectionGeometry()
                } else if hovering {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.surfaceControl.opacity(0.6))
                }
            }
            .onHover { hovering = $0 }
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                Task { @MainActor in
                    var urls: [URL] = []
                    for provider in providers { if let url = await provider.loadFileURL() { urls.append(url) } }
                    model.drop(urls, on: space)
                }
                return true
            }
            .contextMenu { SpaceMenuItems(space: space) }

            if expanded {
                ForEach(space.folders) { folder in
                    FolderTreeRow(space: space, folder: folder)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }
}

private struct FolderTreeRow: View {
    @Environment(AppModel.self) private var model
    let space: Space
    let folder: SpaceFolder
    @ViewState private var hovering = false

    private var isSelected: Bool {
        model.route == .library(.folder(space: space.folder, name: folder.name)) && model.openSaveID == nil
    }

    var body: some View {
        Button {
            withCVAnimation {
                model.openSaveID = nil
                model.route = .library(.folder(space: space.folder, name: folder.name))
            }
        } label: {
            HStack(spacing: 8) {
                FolderIcon(colour: space.colour)
                Text(folder.displayName).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Spacer()
                Text(verbatim: String(folder.saveCount)).font(CVFonts.mono(size: 13)).foregroundStyle(Theme.textTertiary)
            }
            .padding(.leading, 32)
            .padding(.trailing, 8)
            .frame(height: 32)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.surfaceSelected).hairlineShadow().sidebarSelectionGeometry()
                } else if hovering {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.surfaceControl.opacity(0.6))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(folder.displayName), folder in \(space.name), \(Formatting.saves(folder.saveCount))")
    }
}

/// Space actions, shared by the sidebar context menu and the … button on a space page.
struct SpaceMenuItems: View {
    @Environment(AppModel.self) private var model
    let space: Space

    var body: some View {
        Button("View gallery") {
            model.route = .library(.space(space.folder))
            model.viewMode = .grid
        }
        Button(space.info.pinned ? "Unpin space" : "Pin space") { model.togglePin(space) }
        Button("Rename…") { model.dialog = .renameSpace(space) }
        Menu("Colour") {
            ForEach(SpaceColour.allCases, id: \.self) { colour in
                Button(colour.displayName) { model.setColour(colour, for: space) }
            }
        }
        Divider()
        Button("Import files…") { model.importWithPanel(into: space) }
        Button("Show in Finder") { model.showInFinder(space) }
        Button("Export space…") { model.exportSpace(space) }
        Divider()
        Button("Move space to Trash", role: .destructive) { model.trashSpace(space) }
    }
}

/// A quiet "14 of 20 free saves left" until 5 are left, then that count with Unlock, or the
/// trial ended state. Hidden once licensed. It never sells before the app has shown its value.
private struct TrialCard: View {
    @Environment(AppModel.self) private var model
    static let unlockFrom = 5

    var body: some View {
        switch model.licenceStatus {
        case .licensed:
            EmptyView()
        case .trial(_, let left) where left > Self.unlockFrom:
            Button { model.route = .settings(.licence) } label: {
                Text("\(left) of \(Licence.freeSaves) free saves left")
                    .textStyle(.caption).fontWeight(.regular)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Your licence")
            .accessibilityLabel("\(left) of \(Licence.freeSaves) free saves left")
            .accessibilityHint("Shows your licence")
        case .trial(_, let left):
            card(title: left == 1 ? "1 free save left" : "\(left) free saves left")
        case .trialEnded:
            card(title: "Your free saves are used")
        case .unreadable:
            card(title: "Couldn\u{2019}t read your licence", button: "Try again") { model.refreshLicence() }
        }
    }

    private func card(title: String, button: String? = nil, action: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).textStyle(.label).foregroundStyle(Theme.textPrimary)
            Button(button ?? "Unlock for \(Licence.price)") {
                if let action { action() } else { model.route = .settings(.licence) }
            }
            .buttonStyle(PillButtonStyle(kind: .primary, fullWidth: true))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.panel))
        .hairlineShadow()
        .accessibilityElement(children: .contain)
    }
}
