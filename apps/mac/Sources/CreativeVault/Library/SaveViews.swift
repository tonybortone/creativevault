import CreativeVaultCore
import SwiftUI

// MARK: Grid

/// The saves as cards. One Tab stop per card; arrow keys move between cards, ⇧ extends the
/// selection, Return opens, Space shows Quick Look.
struct SaveGrid: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let items: [SavedItem]
    /// Saves still arriving from iCloud, placed by date among the others.
    var pending: [PendingSave] = []
    @FocusState private var focused: String?
    @ViewState private var width: CGFloat = 0

    static let minimum: CGFloat = 250
    static let spacing: CGFloat = 32

    /// Columns the adaptive grid lays out at this width, for ↑ and ↓.
    private var columns: Int { max(1, Int((width + Self.spacing) / (Self.minimum + Self.spacing))) }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.minimum, maximum: 420), spacing: Self.spacing, alignment: .top)], alignment: .leading, spacing: 28) {
            ForEach(LibraryEntry.merge(items, pending)) { entry in
                switch entry {
                case .save(let item):
                    SaveCard(item: item, items: items, focused: $focused) { move(from: item, $0) }
                        .transition(Motion.arrival(reduceMotion))
                case .pending(let save):
                    DownloadingCard(save: save).transition(Motion.arrival(reduceMotion))
                }
            }
        }
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { width = proxy.size.width }
                .onChange(of: proxy.size.width) { _, new in width = new }
        })
    }

    private func move(from item: SavedItem, _ direction: MoveCommandDirection) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let step: Int
        switch direction {
        case .left: step = -1
        case .right: step = 1
        case .up: step = -columns
        case .down: step = columns
        @unknown default: step = 0
        }
        let target = min(max(index + step, 0), items.count - 1)
        guard target != index else { return }
        model.select(items[target], in: items, extend: NSEvent.modifierFlags.contains(.shift))
        focused = items[target].id
    }
}

/// A save, or a save still arriving from iCloud, in one list sorted newest first.
enum LibraryEntry: Identifiable {
    case save(SavedItem)
    case pending(PendingSave)

    var id: String {
        switch self {
        case .save(let item): "save-\(item.id)"
        case .pending(let save): "pending-\(save.id)"
        }
    }

    var date: Date {
        switch self {
        case .save(let item): item.createdAt
        case .pending(let save): save.createdAt
        }
    }

    static func merge(_ items: [SavedItem], _ pending: [PendingSave]) -> [LibraryEntry] {
        guard !pending.isEmpty else { return items.map(LibraryEntry.save) }
        return (items.map(LibraryEntry.save) + pending.map(LibraryEntry.pending)).sorted { $0.date > $1.date }
    }
}

/// True only while focus arrived from the keyboard (Tab), not from a click or from code,
/// so hover actions never show on their own (CLAUDE.md: hover actions also on focus).
func isKeyboardFocusChange() -> Bool {
    NSApp.currentEvent?.type == .keyDown
}

/// Click, keyboard and accessibility behaviour shared by cards and rows: a click selects
/// (⌘ toggles, ⇧ extends), a double click or Return opens, Space shows Quick Look, ⌘A selects
/// all, Escape clears, Delete moves to the Trash. The whole save is one Tab stop; its actions
/// are VoiceOver custom actions, the right click menu and the … menu.
private struct SaveInteraction: ViewModifier {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    let items: [SavedItem]
    let focused: FocusState<String?>.Binding
    let move: (MoveCommandDirection) -> Void
    let label: String

    private var selected: Bool { model.selection.contains(item.id) }

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { click() }
            .simultaneousGesture(TapGesture(count: 2).onEnded { model.open(item) })
            .focusable()
            .focusEffectDisabled()
            .focused(focused, equals: item.id)
            .onKeyPress(.return) { model.open(item); return .handled }
            .onKeyPress(.space) { model.quickLook(item); return .handled }
            .onKeyPress(characters: ["a"]) { press in
                guard press.modifiers.contains(.command) else { return .ignored }
                model.selectAll(items)
                return .handled
            }
            .onMoveCommand(perform: move)
            .onExitCommand { model.clearSelection() }
            .onDeleteCommand { model.requestDelete(item) }
            .contextMenu { ItemMenuItems(item: item) }
            .draggable(SaveDrag(items: model.targets(for: item)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint("Press Return to open")
            .accessibilityAction { model.open(item) }
            .accessibilityActions {
                Button("Quick Look") { model.quickLook(item) }
                Button(item.save.starred ? "Unstar" : "Star") { model.toggleStar(item) }
                Button("Copy for AI") { model.copyForAI(item) }
                if item.webURL != nil { Button("Open website") { model.openSource(item) } }
                Button("Move to Trash") { model.requestDelete(item) }
            }
    }

    private func click() {
        let flags = NSEvent.modifierFlags
        model.select(item, in: items, toggle: flags.contains(.command), extend: flags.contains(.shift))
        focused.wrappedValue = item.id
    }
}

extension SavedItem {
    /// "Linear hero, Section from linear.app, saved 2 hours ago, starred".
    var spokenSummary: String {
        let label = "\(title), \(kind.displayName) from \(domain), saved \(Formatting.spokenAge(createdAt))"
        return save.starred ? label + ", starred" : label
    }
}

/// A save in the grid, like a gallery card: the saved preview, the kind and the source inside
/// at the bottom, the title underneath. Hover or keyboard focus lifts it and shows Star,
/// Copy for AI, Open website and …; selection draws the focus ring on its outline.
struct SaveCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let item: SavedItem
    /// The page's saves in order, for ⇧ click and ⌘A.
    var items: [SavedItem] = []
    var focused: FocusState<String?>.Binding
    var move: (MoveCommandDirection) -> Void = { _ in }
    @ViewState private var hovering = false
    @ViewState private var keyboardFocus = false

    private var selected: Bool { model.selection.contains(item.id) }
    private var active: Bool { hovering || keyboardFocus }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            card
                .overlay(alignment: .topTrailing) { hoverActions }
            HStack(spacing: 8) {
                Text(item.title)
                    .textStyle(.label)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if item.save.starred {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.accentYellowText)
                }
                Text(Formatting.age(item.createdAt))
                    .font(CVFonts.mono(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 4)
        }
        .modifier(SaveInteraction(item: item, items: items, focused: focused, move: move, label: item.spokenSummary))
        .onHover { hovering = $0 }
        .onChange(of: focused.wrappedValue == item.id) { _, now in keyboardFocus = now && isKeyboardFocusChange() }
        .animation(Motion.animation(reduceMotion), value: active)
        .animation(Motion.animation(reduceMotion), value: selected)
    }

    /// Star, Copy for AI, Open website and …, on hover or keyboard focus. Not Tab stops:
    /// the same actions are in the menus and in VoiceOver's actions.
    private var hoverActions: some View {
        HStack(spacing: 8) {
            IconButton(symbol: item.save.starred ? "star.fill" : "star", label: item.save.starred ? "Unstar" : "Star", size: 28, bordered: false, floating: true, tint: item.save.starred ? Theme.accentYellowText : Theme.textPrimary) {
                model.toggleStar(item)
            }
            .focusable(false)
            Button { model.copyForAI(item) } label: {
                Label("Copy for AI", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.surfacePage, in: Capsule())
                    .floatShadow()
            }
            .buttonStyle(.plain)
            .focusable(false)
            if item.webURL != nil {
                IconButton(symbol: "arrow.up.right", label: "Open \(item.domain) in your browser", size: 28, bordered: false, floating: true) {
                    model.openSource(item)
                }
                .focusable(false)
            }
            MoreMenuButton(item: item, floating: true)
                .focusable(false)
        }
        .padding(12)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(active)
        .accessibilityHidden(true)
    }

    private var card: some View {
        SaveArtboard(item: item, playing: active && !reduceMotion)
            .scaleEffect(active && !reduceMotion ? 1.02 : 1)
            .overlay(alignment: .bottom) { CardBottomRow(item: item) }
        .aspectRatio(4.0 / 3.0, contentMode: .fit)
        .background(Theme.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                .strokeBorder(selected ? Theme.lineFocus : (active ? Theme.lineStrong : Theme.lineHairline), lineWidth: selected ? 2 : 1)
        )
        .shadow(color: active ? Shadows.floatColor : .clear, radius: 10, y: 6)
        .offset(y: active && !reduceMotion ? -2 : 0)
        .heroGeometry(item.id, isSource: model.openSaveID != item.id)
    }
}

// MARK: List

struct SaveList: View {
    @Environment(AppModel.self) private var model
    let items: [SavedItem]
    var pending: [PendingSave] = []
    @FocusState private var focused: String?

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 16) {
                Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                Text("Type").frame(width: 130, alignment: .leading)
                Text("Added").frame(width: 84, alignment: .trailing)
                Color.clear.frame(width: SaveRow.actionsWidth, height: 1)
            }
            .textStyle(.label)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .accessibilityHidden(true)
            LazyVStack(spacing: 4) {
                ForEach(LibraryEntry.merge(items, pending)) { entry in
                    switch entry {
                    case .save(let item): SaveRow(item: item, items: items, focused: $focused) { move(from: item, $0) }
                    case .pending(let save): DownloadingRow(save: save)
                    }
                }
            }
        }
    }

    private func move(from item: SavedItem, _ direction: MoveCommandDirection) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let step = direction == .up ? -1 : direction == .down ? 1 : 0
        let target = min(max(index + step, 0), items.count - 1)
        guard step != 0, target != index else { return }
        model.select(items[target], in: items, extend: NSEvent.modifierFlags.contains(.shift))
        focused = items[target].id
    }
}

struct SaveRow: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    var items: [SavedItem] = []
    var focused: FocusState<String?>.Binding
    var move: (MoveCommandDirection) -> Void = { _ in }
    /// Open website and the … menu at the end of the row.
    static let actionsWidth: CGFloat = 28 + 4 + 28
    @ViewState private var hovering = false
    @ViewState private var keyboardFocus = false

    private var selected: Bool { model.selection.contains(item.id) }
    private var active: Bool { hovering || keyboardFocus }

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 16) {
                SavePreview(item: item, colourful: model.config.colourfulPreviews, iconSize: 14)
                    .frame(width: 64, height: 40)
                    .background(Theme.surfaceCard)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.lineHairline))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    HStack(spacing: 8) {
                        Favicon(url: item.faviconURL, domain: item.domain)
                        Text(item.domain).textStyle(.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            KindTag(kind: item.kind)
                .frame(width: 130, alignment: .leading)
            Text(Formatting.age(item.createdAt))
                .font(CVFonts.mono(size: 13))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 84, alignment: .trailing)
            HStack(spacing: 4) {
                if item.webURL != nil {
                    IconButton(symbol: "arrow.up.right", label: "Open \(item.domain) in your browser", size: 28, bordered: false, tint: active ? Theme.textPrimary : Theme.textTertiary) {
                        model.openSource(item)
                    }
                    .focusable(false)
                } else {
                    Color.clear.frame(width: 28, height: 28)
                }
                MoreMenuButton(item: item, floating: false, highlighted: active)
                    .frame(width: 28)
                    .focusable(false)
            }
            .frame(width: Self.actionsWidth)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(selected ? Theme.surfaceSelected : (active ? Theme.surfaceRaised : .clear), in: RoundedRectangle(cornerRadius: Radius.control))
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(selected ? Theme.lineFocus : .clear, lineWidth: 2))
        .modifier(SaveInteraction(item: item, items: items, focused: focused, move: move, label: item.spokenSummary))
        .onHover { hovering = $0 }
        .onChange(of: focused.wrappedValue == item.id) { _, now in keyboardFocus = now && isKeyboardFocusChange() }
    }
}

// MARK: Stack

/// Stack folds the saves into one pile per kind. Opening a pile shows it as a grid.
struct SaveStacks: View {
    @Environment(AppModel.self) private var model
    let items: [SavedItem]

    private var piles: [(KindFilter, [SavedItem])] {
        KindFilter.allCases.dropFirst().compactMap { filter in
            let matching = items.filter { filter.matches($0.kind) }
            return matching.isEmpty ? nil : (filter, matching)
        } + otherPile
    }

    private var otherPile: [(KindFilter, [SavedItem])] {
        let rest = items.filter { item in !KindFilter.allCases.dropFirst().contains { $0.matches(item.kind) } }
        return rest.isEmpty ? [] : [(.all, rest)]
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 32, alignment: .top)], alignment: .leading, spacing: 36) {
            ForEach(piles, id: \.0) { filter, pile in
                Pile(title: filter == .all ? "Links and posts" : filter.title, items: pile) {
                    withCVAnimation {
                        model.kindFilter = filter
                        model.viewMode = filter == .all ? .list : .grid
                    }
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct Pile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let title: String
    let items: [SavedItem]
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 16) {
                ZStack {
                    ForEach(Array(items.prefix(4).enumerated().reversed()), id: \.element.id) { index, item in
                        SavePreview(item: item, colourful: model.config.colourfulPreviews, iconSize: 22)
                            .frame(width: 180, height: 113)
                            .background(Theme.surfaceCard)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.lineHairline))
                            .shadow(color: Shadows.hairlineColor, radius: 2, y: 1)
                            .rotationEffect(.degrees(rotation(index)))
                            .offset(x: Double(index) * (hovering && !reduceMotion ? 10 : 4), y: Double(index) * -4)
                    }
                }
                .frame(height: 150)
                VStack(spacing: 4) {
                    Text(title).textStyle(.label).foregroundStyle(Theme.textPrimary)
                    Text(Formatting.saves(items.count)).textStyle(.caption).foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.animation(reduceMotion), value: hovering)
        .accessibilityLabel("\(title), \(Formatting.saves(items.count))")
        .accessibilityHint("Shows this pile")
    }

    private func rotation(_ index: Int) -> Double {
        guard !reduceMotion else { return 0 }
        return [0, 3, -3, 5][index % 4] * (hovering ? 1.6 : 1)
    }
}

// MARK: Menus

/// The right click and … menu of a save, in groups: open, copy, organise, Finder, Trash.
/// On a save in a selection of two or more, the actions apply to the whole selection.
struct ItemMenuItems: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    private var targets: [SavedItem] { model.targets(for: item) }
    private var many: Bool { targets.count > 1 }

    var body: some View {
        if many {
            Button("Quick Look \(targets.count) Saves") { model.quickLook(item) }
        } else {
            Button("Open") { model.open(item) }
            Button("Quick Look") { model.quickLook(item) }
            if item.webURL != nil { Button("Open Website") { model.openSource(item) } }
            Divider()
            Button("Copy for AI") { model.copyForAI(item) }
            if AppModel.peekURL(item) != nil { Button("Copy Image") { model.copyImage(item) } }
            if item.kind == .section, item.htmlURL != nil { Button("Copy Code") { model.copyCode(item) } }
            if item.webURL != nil { Button("Copy Link") { model.copyLink(item) } }
        }
        Divider()
        Button(targets.allSatisfy(\.save.starred) ? "Unstar" : "Star") { model.toggleStar(item) }
        if !many { Button("Rename\u{2026}") { withCVAnimation { model.dialog = .renameSave(item) } } }
        Menu(many ? "Move \(targets.count) Saves To" : "Move To") {
            ForEach(model.snapshot.spaces) { space in
                if space.folders.isEmpty {
                    Button(space.name) { model.move(item, to: space) }
                } else {
                    Menu(space.name) {
                        Button(space.name) { model.move(item, to: space) }
                        Divider()
                        ForEach(space.folders) { folder in
                            Button(folder.displayName) { model.move(item, to: space, folder: folder.name) }
                        }
                    }
                }
            }
        }
        if !many {
            Button("Duplicate") { model.duplicate(item) }
            Divider()
            Button("Show in Finder") { model.showInFinder(item) }
        }
        Divider()
        Button(many ? "Move \(targets.count) Saves to Trash" : "Move to Trash", role: .destructive) { model.requestDelete(item) }
    }
}

struct MoreMenuButton: View {
    let item: SavedItem
    var floating = false
    var highlighted = false

    var body: some View {
        Menu {
            ItemMenuItems(item: item)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 28, height: 28)
                .background(floating ? Theme.surfacePage : (highlighted ? Theme.surfaceControl : .clear), in: Circle())
                .shadow(color: floating ? Shadows.floatColor : .clear, radius: 4, y: 2)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("More actions for \(item.title)")
    }
}

// MARK: Downloading

/// A save whose folder came from iCloud before its save.json. Only the folder name is known,
/// so it shows the title from it, until the save is complete and takes its place.
struct DownloadingCard: View {
    let save: PendingSave

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Image(systemName: "icloud.and.arrow.down")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.textTertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    Text("DOWNLOADING")
                        .font(CVFonts.mono(size: 12, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.surfacePage, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.lineHairline))
                    Spacer()
                    Text("iCloud").textStyle(.caption).foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .background(Theme.surfaceCard)
            .overlay { Shimmer() }
            .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
            HStack(spacing: 8) {
                Text(save.title)
                    .textStyle(.label)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("Downloading")
                    .font(CVFonts.mono(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(save.title), downloading from iCloud")
    }
}

struct DownloadingRow: View {
    let save: PendingSave

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 16) {
                ProgressView().controlSize(.small)
                    .frame(width: 64, height: 40)
                    .background(Theme.surfaceCard)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.lineHairline))
                VStack(alignment: .leading, spacing: 4) {
                    Text(save.title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Text("Downloading from iCloud").textStyle(.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: 130 + 84 + SaveRow.actionsWidth + 32, height: 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(save.title), downloading from iCloud")
    }
}

/// A quiet light band that passes over a card while its save is still downloading.
/// Status, not decoration; none with reduced motion.
struct Shimmer: View {
    @Environment(\.cvReduceMotion) private var reduceMotion
    @ViewState private var phase: CGFloat = 0

    var body: some View {
        if !reduceMotion {
            GeometryReader { proxy in
                LinearGradient(colors: [.clear, Theme.surfacePage.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: proxy.size.width * 0.6)
                    .offset(x: -proxy.size.width * 0.6 + phase * proxy.size.width * 1.6)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { phase = 1 }
            }
        }
    }
}
