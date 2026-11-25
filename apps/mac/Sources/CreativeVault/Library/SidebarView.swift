import CreativeVaultCore
import SwiftUI
import UniformTypeIdentifiers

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
                    SidebarItem(title: "All saves", icon: .squaresFour, count: model.snapshot.items.count, route: .library(.all))
                    SidebarItem(title: "Recent", icon: .clockCounterClockwise, count: model.snapshot.count(.recent), route: .library(.recent))
                    SidebarItem(title: "Starred", icon: .star, count: model.snapshot.count(.starred), route: .library(.starred))
                    SidebarItem(title: "Content", icon: .chatCenteredText, count: model.snapshot.count(.content), route: .library(.content))
                    SidebarItem(title: "Reading", icon: .bookOpen, count: model.snapshot.count(.reading), route: .library(.reading))
                    SidebarItem(title: "Websites", icon: .globeSimple, count: model.websites.count, route: .websites)
                    SidebarLabel(title: "Spaces") {
                        IconButton(icon: .plus, label: "New space", size: 22, bordered: false, tint: Theme.textSecondary) {
                            model.dialog = .newSpace
                        }
                    }
                    ForEach(model.snapshot.spaces) { space in
                        SpaceTreeRow(space: space)
                    }
                }
            }
            .scrollIndicators(.never)
            if let progress = model.indexProgress, progress.total >= 3 {
                IndexingNote(progress: progress, compact: true)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }
            TrialCard()
            Spacer().frame(height: 6)
            SidebarItem(title: "Settings", icon: .gearSix, count: nil, route: .settings(.general), matchesAnySettings: true)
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
        // The same left edge as the row icons.
        .padding(.horizontal, SidebarMetrics.inset)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }
}

/// The sidebar's columns. Every row puts its icon in the same column on the left and its count
/// in the same right aligned column, so the counts of library, space and folder rows line up.
enum SidebarMetrics {
    static let inset: CGFloat = 12
    static let gap: CGFloat = 8
    static let iconColumn: CGFloat = 20
    static let iconSize: CGFloat = 17
    static let countColumn: CGFloat = 28
    /// A folder row starts under its space's name.
    static var folderIndent: CGFloat { inset + iconColumn + gap }
}

/// A sidebar count in the shared right hand column: tabular figures, hidden at zero and until
/// the library is read (the column keeps its width, so nothing shifts).
private struct SidebarCount: View {
    @Environment(AppModel.self) private var model
    let count: Int

    var body: some View {
        ZStack(alignment: .trailing) {
            if count > 0, model.hasLoadedOnce {
                Text(verbatim: String(count))
                    .textStyle(.micro)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(Theme.textTertiary)
                    .contentTransition(.numericText(value: Double(count)))
                    .accessibilityLabel(Formatting.saves(count))
            }
        }
        // At least the column's width, right aligned; a count of 1000 or more widens it.
        .frame(minWidth: SidebarMetrics.countColumn, alignment: .trailing)
    }
}

/// A space's or a folder's icon: Phosphor's flat filled folder in the space's colour, the only
/// coloured icon in the sidebar.
struct SpaceFolderIcon: View {
    let colour: SpaceColour
    var size: CGFloat = SidebarMetrics.iconSize

    var body: some View {
        AppIconImage(.folderSimpleFill, size: size)
            .foregroundStyle(colour.tones.solid)
    }
}

/// The "…" button a hovered space or folder row shows in place of its count, like the sidebars
/// of chat apps. It opens the row's own menu (the same as a right click). Not a Tab stop and
/// hidden from VoiceOver: the row's custom actions reach the same commands.
struct SidebarMoreButton<Items: View>: View {
    let label: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu {
            items
        } label: {
            AppIconImage(.dotsThree, size: 16)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: SidebarMetrics.countColumn, height: 24, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .focusable(false)
        .help(label)
        .accessibilityHidden(true)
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
                AppIconImage(.magnifyingGlass, size: SidebarMetrics.iconSize)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: SidebarMetrics.iconColumn)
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
    let icon: AppIcon
    let count: Int?
    let route: Route
    var matchesAnySettings = false
    @ViewState private var hovering = false

    /// The page you are on stays highlighted while a save is open over it.
    private var isSelected: Bool {
        if matchesAnySettings, case .settings = model.route { return true }
        return model.route == route
    }

    var body: some View {
        Button {
            withCVAnimation {
                model.openSaveID = nil
                model.route = route
            }
        } label: {
            HStack(spacing: SidebarMetrics.gap) {
                // One quiet grey for every icon; the selected row's in the text colour.
                AppIconImage(icon, size: SidebarMetrics.iconSize)
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                    .frame(width: SidebarMetrics.iconColumn)
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                Spacer(minLength: 4)
                if let count { SidebarCount(count: count) }
            }
            .padding(.horizontal, SidebarMetrics.inset)
            .frame(height: 32)
            .background { SidebarRowBackground(isSelected: isSelected, hovering: hovering) }
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 8))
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

    /// Only the space's own page; an open save never moves the highlight here.
    private var isSelected: Bool {
        if case .library(.space(let folder)) = model.route { return folder == space.folder }
        return false
    }

    /// Opened by hovering a dragged save over it, and closed again if the drag moves on.
    @ViewState private var springLoaded = false
    @ViewState private var springTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if model.sidebarRename == .space(space.folder) {
                    HStack(spacing: SidebarMetrics.gap) {
                        SpaceFolderIcon(colour: space.colour).frame(width: SidebarMetrics.iconColumn)
                        InlineRenameField(initial: space.name) { model.renameSpace(space, to: $0) }
                    }
                    .padding(.horizontal, SidebarMetrics.inset)
                } else {
                    // One hit area for the whole row: the icon, the name and the count open the
                    // space, and a double click anywhere on it renames it.
                    Button(action: open) {
                        HStack(spacing: SidebarMetrics.gap) {
                            SpaceFolderIcon(colour: space.colour)
                                .frame(width: SidebarMetrics.iconColumn)
                                .opacity(showsChevron ? 0 : 1)
                            Text(space.name)
                                .textStyle(.labelRegular)
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 4)
                            SidebarCount(count: space.saveCount)
                                .opacity(hovering ? 0 : 1)
                        }
                        .padding(.horizontal, SidebarMetrics.inset)
                        .frame(height: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // Rename in place, as in the Finder: double click, or Return on the selected row.
                    .simultaneousGesture(TapGesture(count: 2).onEnded { model.sidebarRename = .space(space.folder) })
                    .onKeyPress(.return) {
                        guard isSelected else { return .ignored }
                        model.sidebarRename = .space(space.folder)
                        return .handled
                    }
                    .accessibilityLabel("\(space.name), \(space.colour.displayName.lowercased()) space, \(Formatting.saves(space.saveCount))")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityActions {
                        if !space.folders.isEmpty {
                            Button(expanded ? "Hide folders" : "Show folders") { toggleExpanded() }
                        }
                        Button("Rename") { model.sidebarRename = .space(space.folder) }
                        Button("New Folder") { model.requestNewFolder(in: space) }
                        Button("Export") { model.exportSpace(space) }
                        Button("Move to Trash") { model.requestTrashSpace(space) }
                    }
                    .overlay(alignment: .leading) {
                        if showsChevron { chevron.padding(.leading, SidebarMetrics.inset) }
                    }
                    .overlay(alignment: .trailing) {
                        if hovering {
                            SidebarMoreButton(label: "More for \(space.name)") { SpaceMenuItems(space: space) }
                                .padding(.trailing, SidebarMetrics.inset)
                        }
                    }
                }
            }
            .frame(height: 32)
            .background { SidebarRowBackground(isSelected: isSelected, hovering: hovering, dropTones: dropTargeted ? space.colour.tones : nil) }
            .onHover { hovering = $0 }
            // A dragged save is checked first, so it moves instead of being imported.
            .onDrop(of: [.creativeVaultSave, .fileURL], isTargeted: $dropTargeted) { providers in
                springLoaded = false
                model.drop(providers, on: space)
                return true
            }
            .sensoryFeedback(.alignment, trigger: dropTargeted) { _, now in now }
            .onChange(of: dropTargeted) { _, now in springLoad(now) }
            .onChange(of: model.dropTarget) { _, target in
                if springLoaded, target == nil, !dropTargeted { closeSpringLoaded() }
            }
            .contextMenu { SpaceMenuItems(space: space) }

            if expanded {
                // Folders unfold just under the space row: a short drop, never a slide over the
                // next space. No clip, so the selection can still slide in from other rows.
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(space.folders) { folder in
                        FolderTreeRow(space: space, folder: folder) { springLoaded = false }
                    }
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -8)))
            }
        }
    }

    /// Like Notion, the disclosure chevron takes the folder icon's place while the pointer is
    /// over a space with folders, or while it is open.
    private var showsChevron: Bool { !space.folders.isEmpty && (hovering || expanded) }

    /// Not a Tab stop and hidden from VoiceOver, which opens folders with the row's Show
    /// folders action.
    private var chevron: some View {
        Button { toggleExpanded() } label: {
            AppIconImage(.caretRight, size: 14)
                .foregroundStyle(Theme.textSecondary)
                .rotationEffect(.degrees(expanded ? 90 : 0))
                .frame(width: SidebarMetrics.iconColumn, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(expanded ? "Hide folders" : "Show folders")
        .accessibilityHidden(true)
    }

    private func open() {
        withCVAnimation {
            model.openSaveID = nil
            model.route = .library(.space(space.folder))
        }
    }

    private func toggleExpanded() {
        withCVAnimation {
            if expanded { model.expandedSpaces.remove(space.folder) } else { model.expandedSpaces.insert(space.folder) }
        }
    }

    /// Like the Finder: a drag that rests 0.7 s on a closed space with folders opens it, so
    /// its folders become targets.
    private func springLoad(_ targeted: Bool) {
        springTask?.cancel()
        if targeted {
            model.dropTarget = "space/\(space.folder)"
            guard !expanded, !space.folders.isEmpty else { return }
            springTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, dropTargeted, !expanded else { return }
                springLoaded = true
                withCVAnimation { _ = model.expandedSpaces.insert(space.folder) }
            }
        } else {
            if model.dropTarget == "space/\(space.folder)" { model.dropTarget = nil }
        }
    }

    /// The drag left the space and its folders without dropping: close it again.
    private func closeSpringLoaded() {
        springTask?.cancel()
        springTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, springLoaded, model.dropTarget == nil, !dropTargeted else { return }
            springLoaded = false
            withCVAnimation { _ = model.expandedSpaces.remove(space.folder) }
        }
    }
}

/// The background of a sidebar row: the selection that slides between rows, a hover that
/// fades, or, under a drag, the space's own colour. Radius 8 in every state.
private struct SidebarRowBackground: View {
    let isSelected: Bool
    let hovering: Bool
    var dropTones: AccentTones? = nil

    var body: some View {
        ZStack {
            if let dropTones {
                RoundedRectangle(cornerRadius: 8).fill(dropTones.tint)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(dropTones.solid))
            } else if isSelected {
                RoundedRectangle(cornerRadius: 8).fill(Theme.surfaceSelected).hairlineShadow().sidebarSelectionGeometry()
            }
            RoundedRectangle(cornerRadius: 8)
                .fill(Theme.surfaceControl.opacity(0.6))
                .opacity(hovering && !isSelected && dropTones == nil ? 1 : 0)
                .animation(Motion.fade, value: hovering)
        }
    }
}

private struct FolderTreeRow: View {
    @Environment(AppModel.self) private var model
    let space: Space
    let folder: SpaceFolder
    /// A drop here keeps a space opened by a resting drag open.
    var onDrop: () -> Void = {}
    @ViewState private var hovering = false

    private var isSelected: Bool {
        model.route == .library(.folder(space: space.folder, name: folder.name))
    }

    private var targetKey: String { "folder/\(space.folder)/\(folder.name)" }

    @ViewState private var dropTargeted = false

    var body: some View {
        Group {
            if model.sidebarRename == .folder(space: space.folder, name: folder.name) {
                HStack(spacing: SidebarMetrics.gap) {
                    SpaceFolderIcon(colour: space.colour).frame(width: SidebarMetrics.iconColumn)
                    InlineRenameField(initial: folder.displayName) { model.renameFolder(folder, in: space, to: $0) }
                }
                .padding(.leading, SidebarMetrics.folderIndent)
                .padding(.trailing, 8)
                .frame(height: 32)
            } else {
                Button {
                    withCVAnimation {
                        model.openSaveID = nil
                        model.route = .library(.folder(space: space.folder, name: folder.name))
                    }
                } label: {
                    HStack(spacing: SidebarMetrics.gap) {
                        SpaceFolderIcon(colour: space.colour)
                            .frame(width: SidebarMetrics.iconColumn)
                        Text(folder.displayName).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        Spacer(minLength: 4)
                        SidebarCount(count: folder.saveCount)
                            .opacity(hovering ? 0 : 1)
                    }
                    // Indented under its space's name on the left only; the count sits in the
                    // same column as every other row's.
                    .padding(.leading, SidebarMetrics.folderIndent)
                    .padding(.trailing, SidebarMetrics.inset)
                    .frame(height: 32)
                    .background { SidebarRowBackground(isSelected: isSelected, hovering: hovering, dropTones: dropTargeted ? space.colour.tones : nil) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture(count: 2).onEnded { model.sidebarRename = .folder(space: space.folder, name: folder.name) })
                .onKeyPress(.return) {
                    guard isSelected else { return .ignored }
                    model.sidebarRename = .folder(space: space.folder, name: folder.name)
                    return .handled
                }
                .accessibilityLabel("\(folder.displayName), folder in \(space.name), \(Formatting.saves(folder.saveCount))")
                .accessibilityActions {
                    Button("Rename") { model.sidebarRename = .folder(space: space.folder, name: folder.name) }
                    Button("Export") { model.exportFolder(folder, in: space) }
                    Button("Move to Trash") { model.requestTrashFolder(folder, in: space) }
                }
                .overlay(alignment: .trailing) {
                    if hovering {
                        SidebarMoreButton(label: "More for \(folder.displayName)") { FolderMenuItems(space: space, folder: folder) }
                            .padding(.trailing, SidebarMetrics.inset)
                    }
                }
            }
        }
        .onHover { hovering = $0 }
        .onDrop(of: [.creativeVaultSave, .fileURL], isTargeted: $dropTargeted) { providers in
            onDrop()
            model.drop(providers, on: space, folder: folder.name)
            return true
        }
        .sensoryFeedback(.alignment, trigger: dropTargeted) { _, now in now }
        .onChange(of: dropTargeted) { _, now in
            if now { model.dropTarget = targetKey } else if model.dropTarget == targetKey { model.dropTarget = nil }
        }
        .contextMenu { FolderMenuItems(space: space, folder: folder) }
    }
}

/// Space actions, shared by the sidebar's right click and … menus and the … button on a space
/// page: Rename, Colour, New Folder, Export first, then the rest.
struct SpaceMenuItems: View {
    @Environment(AppModel.self) private var model
    let space: Space

    var body: some View {
        Button("Rename") { model.sidebarRename = .space(space.folder) }
        // The nine colours as a row of circles, the space's own ringed, like Finder's tags.
        Menu("Colour") {
            Picker("Colour", selection: Binding(get: { space.colour }, set: { model.setColour($0, for: space) })) {
                ForEach(SpaceColour.allCases, id: \.self) { colour in
                    Label { Text(colour.displayName) } icon: {
                        Image(nsImage: ColourDot.image(colour, selected: colour == space.colour, size: 18))
                    }
                    .tag(colour)
                }
            }
            .pickerStyle(.palette)
            .paletteSelectionEffect(.custom)
        }
        Button("New Folder\u{2026}") { model.requestNewFolder(in: space) }
        Button("Export\u{2026}") { model.exportSpace(space) }
        Divider()
        Button(space.info.pinned ? "Unpin" : "Pin") { model.togglePin(space) }
        Button("Import Files\u{2026}") { model.importWithPanel(into: space) }
        Button("Show in Finder") { model.showInFinder(space) }
        Divider()
        Button("Move to Trash\u{2026}", role: .destructive) { model.requestTrashSpace(space) }
    }
}

/// A filled circle in a space colour, for menus (menus draw images, not SwiftUI shapes). The
/// selected one is smaller inside a ring of the same colour.
enum ColourDot {
    @MainActor static func image(_ colour: SpaceColour, selected: Bool = false, size: CGFloat = 12) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let fill = NSColor(colour.tones.solid)
            fill.setFill()
            if selected {
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                ring.lineWidth = 1.5
                fill.setStroke()
                ring.stroke()
                NSBezierPath(ovalIn: rect.insetBy(dx: size * 0.22, dy: size * 0.22)).fill()
            } else {
                NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            }
            return true
        }
        image.accessibilityDescription = colour.displayName
        return image
    }
}

/// The name field for renaming a space or folder in place: Return keeps it, Escape cancels,
/// clicking elsewhere keeps it.
struct InlineRenameField: View {
    @Environment(AppModel.self) private var model
    let initial: String
    let commit: (String) -> Void
    @ViewState private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Name", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .foregroundStyle(Theme.textPrimary)
            .focused($focused)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.lineFocus, lineWidth: 2))
            .onAppear {
                text = initial
                focused = true
            }
            .onSubmit { finish(keep: true) }
            .onExitCommand { finish(keep: false) }
            .onChange(of: focused) { _, now in if !now { finish(keep: true) } }
            .accessibilityLabel("Name")
    }

    private func finish(keep: Bool) {
        guard model.sidebarRename != nil else { return }
        model.sidebarRename = nil
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if keep, !trimmed.isEmpty, trimmed != initial { commit(trimmed) }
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
            card(title: "You\u{2019}ve used your \(Licence.freeSaves) free saves")
        case .unreadable:
            card(title: "Couldn\u{2019}t check your licence", button: "Try again") { model.refreshLicence() }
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
