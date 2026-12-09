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
    var sort: SaveSort = .newest
    @FocusState private var focused: String?
    @ViewState private var width: CGFloat = 0

    private var size: CardSize { model.cardSize }

    /// Columns the adaptive grid lays out at this width, for ↑ and ↓.
    private var columns: Int { size.columns(width: width) }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size.minimum, maximum: size.maximum), spacing: size.spacing, alignment: .top)], alignment: .leading, spacing: size.rowSpacing) {
            ForEach(LibraryEntry.merge(items, pending, sort: sort)) { entry in
                switch entry {
                case .save(let item):
                    SaveCard(item: item, items: items, focused: $focused) { move(from: item, $0) }
                        .transition(Motion.arrival(reduceMotion))
                case .pending(let save):
                    DownloadingCard(save: save).transition(Motion.arrival(reduceMotion))
                }
            }
        }
        .scrollTargetLayout()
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

/// A save, or a save still arriving from iCloud, in one list in the page's order.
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

    /// Arriving saves take their place by date when the page is sorted by date, and come last
    /// in any other sort, since their name and kind are not known yet.
    static func merge(_ items: [SavedItem], _ pending: [PendingSave], sort: SaveSort = .newest) -> [LibraryEntry] {
        guard !pending.isEmpty else { return items.map(LibraryEntry.save) }
        let saves = items.map(LibraryEntry.save)
        let arriving = pending.map(LibraryEntry.pending)
        guard sort.key == .date else { return saves + arriving }
        return (saves + arriving).sorted { sort.ascending ? $0.date < $1.date : $0.date > $1.date }
    }
}

/// True only while focus arrived from the keyboard (Tab), not from a click or from code,
/// so hover actions never show on their own (CLAUDE.md: hover actions also on focus).
func isKeyboardFocusChange() -> Bool {
    NSApp.currentEvent?.type == .keyDown
}

/// Click, keyboard and accessibility behaviour shared by cards and rows: one click or Return
/// opens (⌘ click toggles, ⇧ click extends, `SaveClick`), Space shows Quick Look, ⌘A selects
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
            .draggable(SaveDrag(items: model.targets(for: item))) {
                SaveDragPreview(item: item, count: model.targets(for: item).count)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint("Press Return to open")
            .accessibilityAction { model.open(item) }
            .accessibilityActions {
                Button("Quick Look") { model.quickLook(item) }
                Button(item.save.starred ? "Unstar" : "Star") { model.toggleStar(item) }
                if item.kind == .prompt || item.kind == .code {
                    Button(AppModel.primaryCopyTitle(item)) { model.copyPrimary(item) }
                }
                // An animation offers its two ways to share: the video and the code.
                if MotionShare.options(for: item).isEmpty {
                    Button("Copy for AI") { model.copyForAI(item) }
                } else {
                    ForEach(MotionShare.options(for: item)) { share in
                        Button(share.buttonTitle) { model.copyForAI(item, share: share) }
                    }
                }
                let offer = DesignExport.offer(for: item)
                if offer.contains(.figma) { Button("Copy for Figma") { model.copyForFigma(item) } }
                if offer.contains(.webflow) { Button("Copy for Webflow") { model.copyForWebflow(item) } }
                if item.webURL != nil { Button("Open website") { model.openSource(item) } }
                Button("Move to Trash") { model.requestDelete(item) }
            }
    }

    private func click() {
        let flags = NSEvent.modifierFlags
        focused.wrappedValue = item.id
        switch SaveClick.action(command: flags.contains(.command), shift: flags.contains(.shift)) {
        case .open: model.open(item)
        case .toggle: model.select(item, in: items, toggle: true)
        case .extend: model.select(item, in: items, extend: true)
        }
    }
}

extension SavedItem {
    /// "Linear hero, Section from linear.app, saved 2 hours ago, starred". A prompt names its
    /// tool ("Prompt for Midjourney"), code its language, a board how many pictures it has.
    var spokenSummary: String {
        var kindText = kindName
        if let detail = kindDetail {
            switch kind {
            case .prompt: kindText += " for \(detail)"
            case .code: kindText += " in \(detail)"
            case .board: kindText += " of \(Formatting.plural(Int(detail) ?? 0, "picture"))"
            default: break
            }
        }
        let label: String
        switch kind {
        case .note: label = "\(title), Note, edited \(Formatting.spokenAge(lastChanged))"
        case .book:
            let info = save.book ?? Save.BookInfo()
            label = "\(title), Book\(info.authorLine.map { " by \($0)" } ?? ""), \(info.statusText)"
        default: label = "\(title), \(kindText) from \(domain), saved \(Formatting.spokenAge(createdAt))"
        }
        return save.starred ? label + ", starred" : label
    }
}

/// A save in the grid. The picture is the card: a tile (16:10, radius 16, the card surface,
/// a ring at its edge, no border and no shadow), then only the name and where it came from,
/// on the page under it. A note is a square tile of its own (`NoteSquare`). Hover or keyboard
/// focus lifts it a little and shows Star, Copy for AI, Open website and … on the tile;
/// selection and keyboard focus draw the focus ring a little outside the tile (`TileEdge`).
struct SaveCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let item: SavedItem
    /// The page's saves in order, for ⇧ click and ⌘A.
    var items: [SavedItem] = []
    var focused: FocusState<String?>.Binding
    var move: (MoveCommandDirection) -> Void = { _ in }
    /// Why it matched, on a results page: shown after where it came from.
    var reason: SearchReason? = nil
    @ViewState private var hovering = false
    @ViewState private var keyboardFocus = false
    @ViewState private var ring = 0.0
    /// Held down: the card sinks to 0.985, like the folder and website cards. A long press
    /// that never completes, so it only reports the press; it gives up once the pointer
    /// moves, which leaves dragging alone.
    @GestureState private var pressed = false

    private var selected: Bool { model.selection.contains(item.id) }
    private var active: Bool { hovering || keyboardFocus }

    /// The tile's corner radius.
    static let radius: CGFloat = Radius.tile

    var body: some View {
        // The whole card lifts and grows a little, never the picture inside it, so the
        // preview is not resampled and small text does not shimmer.
        card
            .scaleEffect(Motion.liftScale(active: active, reduceMotion) * (pressed && !reduceMotion ? 0.985 : 1))
            .offset(y: Motion.liftOffset(active: active, reduceMotion))
        .modifier(SaveInteraction(item: item, items: items, focused: focused, move: move, label: reason.map { "\(item.spokenSummary), found by \($0.label)" } ?? item.spokenSummary))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 60, maximumDistance: 4).updating($pressed) { value, state, _ in state = value }
        )
        .onHover { hovering = $0 }
        .onChange(of: focused.wrappedValue == item.id) { _, now in keyboardFocus = now && isKeyboardFocusChange() }
        .modifier(DesignExportWarm(item: item, active: active))
        .animation(Motion.animation(reduceMotion), value: active)
        .animation(Motion.animation(reduceMotion), value: pressed)
        .animation(Motion.animation(reduceMotion), value: selected)
    }

    /// Star, Copy for AI, Open website and …, on hover or keyboard focus. Not Tab stops:
    /// the same actions are in the menus and in VoiceOver's actions.
    private var hoverActions: some View {
        HStack(spacing: 8) {
            IconButton(icon: item.save.starred ? .starFill : .star, label: item.save.starred ? "Unstar" : "Star", size: 28, bordered: false, floating: true, tint: item.save.starred ? Theme.accentYellowText : Theme.textPrimary) {
                model.toggleStar(item)
            }
            .focusable(false)
            if item.kind == .motion {
                // An animation: Copy, then the video or the code.
                MotionShareCapsule(item: item)
                    .focusable(false)
            } else {
                // Copy prompt, Copy skill or Copy code on those kinds; Copy for AI stays in the menus.
                Button { model.copyPrimary(item) } label: {
                    CopyForAILabel(copied: model.copiedID == item.id, title: AppModel.primaryCopyTitle(item))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.surfacePage, in: Capsule())
                        .floatShadow()
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
            if item.webURL != nil {
                IconButton(icon: .arrowUpRight, label: "Open \(item.domain) in your browser", size: 28, bordered: false, floating: true) {
                    model.openSource(item)
                }
                .focusable(false)
            }
            MoreMenuButton(item: item, floating: true)
                .focusable(false)
        }
        .padding(12)
        .opacity(active ? 1 : 0)
        // The actions rise 4 pt into place as they fade in.
        .offset(y: active || reduceMotion ? 0 : 4)
        .allowsHitTesting(active)
        .accessibilityHidden(true)
    }

    private var card: some View {
        let tile = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        let edge = TileEdge(radius: Self.radius, focused: selected || keyboardFocus, arrival: ring)
        // Only the picture is clipped, to its tile, and the hero sits outside any clip of the
        // card, so the open and close flight is never cut off by it.
        return VStack(alignment: .leading, spacing: 0) {
            if CardShape.of(item.kind) == .square {
                // A note is a square of its own, on the note paper, its words inside.
                NoteSquare(item: item, lines: CardShape.noteExcerptLines(for: model.cardSize), reason: reason)
                    .aspectRatio(CardShape.square.aspectRatio, contentMode: .fit)
                    .clipShape(tile)
                    .overlay { edge }
                    .heroGeometry(item.id, isSource: model.openSaveID != item.id)
                    .overlay(alignment: .bottomTrailing) { hoverActions }
            } else {
                // A book's flight starts from its cover, not the whole picture, so it keeps
                // its 2 by 3 shape all the way to the book's page.
                SaveArtboard(item: item, playing: active && !reduceMotion, bookHero: item.kind == .book ? model.openSaveID != item.id : nil)
                    .aspectRatio(CardShape.picture.aspectRatio, contentMode: .fit)
                    .clipShape(tile)
                    .overlay { edge }
                    .heroGeometry(item.id, isSource: model.openSaveID != item.id, enabled: item.kind != .book)
                    .overlay(alignment: .topTrailing) { hoverActions }
                SaveCardMeta(item: item, reason: reason)
            }
        }
        .onChange(of: model.justArrived.contains(item.id), initial: true) { _, arrived in
            guard arrived else { return }
            ring = 1
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                withAnimation(.easeOut(duration: 1.6)) { ring = 0 }
            }
        }
    }
}

/// The edge of a save's tile: its ring, and the focus ring 2 to 4 pt outside it while the
/// save is selected or has keyboard focus. A save that just arrived draws the same focus ring
/// and fades it over 1.6 s (`arrival`); that is not travel, so it also plays under Reduce
/// motion. Never takes clicks.
struct TileEdge: View {
    let radius: CGFloat
    var focused = false
    /// 0 to 1, the arrival ring's opacity.
    var arrival = 0.0

    var body: some View {
        let outside = RoundedRectangle(cornerRadius: radius + 4, style: .continuous)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.lineRing)
            outside.strokeBorder(Theme.lineFocus, lineWidth: 2)
                .padding(-4)
                .opacity(max(focused ? 1 : 0, arrival))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What follows the pointer while a save is dragged: a small tilted thumbnail and the title,
/// not the whole card with its buttons. A selection shows how many go along.
struct SaveDragPreview: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    var count = 1

    var body: some View {
        VStack(spacing: 6) {
            SavePreview(item: item, iconSize: 18)
                .frame(width: 140, height: 105)
                .background(Theme.surfaceCard)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.lineHairline))
                .overlay(alignment: .topTrailing) {
                    if count > 1 {
                        Text(verbatim: "\(count)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textOnInverse)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.surfaceInverse, in: Capsule())
                            .offset(x: 6, y: -6)
                    }
                }
                .floatShadow()
                .rotationEffect(.degrees(Motion.reduceMotion ? 0 : 2))
            Text(count > 1 ? Formatting.saves(count) : item.title)
                .textStyle(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: 160)
        }
        .padding(8)
    }
}

/// "Copy for AI" (or Copy prompt, Copy skill, Copy code), or "Copied" with a check for a
/// moment after a click.
struct CopyForAILabel: View {
    let copied: Bool
    var title = "Copy for AI"

    var body: some View {
        Label {
            Text(copied ? "Copied" : title)
                .contentTransition(.opacity)
        } icon: {
            AppIconImage(copied ? .check : (title == "Copy for AI" ? .code : .copy), size: 15)
        }
    }
}

// MARK: List

struct SaveList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let items: [SavedItem]
    var pending: [PendingSave] = []
    /// The page, whose sort the headers show and change.
    let filter: LibraryFilter
    @FocusState private var focused: String?

    var body: some View {
        let sort = model.sort(for: filter)
        VStack(spacing: 4) {
            HStack(spacing: 16) {
                header("Name", .name, sort).frame(maxWidth: .infinity, alignment: .leading)
                header("Type", .kind, sort).frame(width: 130, alignment: .leading)
                header("Added", .date, sort).frame(width: 84, alignment: .trailing)
                Color.clear.frame(width: SaveRow.actionsWidth, height: 1)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            LazyVStack(spacing: 4) {
                ForEach(LibraryEntry.merge(items, pending, sort: sort)) { entry in
                    switch entry {
                    case .save(let item):
                        SaveRow(item: item, items: items, focused: $focused) { move(from: item, $0) }
                            .transition(Motion.arrival(reduceMotion))
                    case .pending(let save): DownloadingRow(save: save).transition(Motion.arrival(reduceMotion))
                    }
                }
            }
            .scrollTargetLayout()
        }
    }

    /// A column header: a click sorts by it, a second click flips the direction. The sorted
    /// column is darker, with a chevron for the direction.
    private func header(_ title: String, _ key: SortKey, _ sort: SaveSort) -> some View {
        let active = sort.key == key
        return Button {
            withCVAnimation { model.setSort(sort.clicked(key), for: filter) }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if active {
                    AppIconImage(sort.ascending ? .caretUp : .caretDown, size: 11)
                }
            }
            .textStyle(.label)
            .foregroundStyle(active ? Theme.textPrimary : Theme.textSecondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel(title)
        .accessibilityValue(active ? (sort.ascending ? "sorted ascending" : "sorted descending") : "")
        .accessibilityHint(active ? "Reverses the order" : "Sorts by \(title.lowercased())")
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
                SavePreview(item: item, iconSize: 14)
                    .frame(width: 64, height: 40)
                    .background(Theme.surfaceCard)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.lineHairline))
                    // Opening from the List grows from the thumbnail too.
                    .heroGeometry(item.id, isSource: model.openSaveID != item.id)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    HStack(spacing: 8) {
                        if item.kind == .book {
                            // A book says who wrote it and how far it is read, not where it is.
                            let info = item.save.book ?? Save.BookInfo()
                            AppIconImage(.bookOpen, size: 14).foregroundStyle(Theme.textTertiary).frame(width: 16, height: 16)
                            // The authors give way before the status does.
                            HStack(spacing: 0) {
                                Text(info.authorsText).lineLimit(1)
                                Text(verbatim: " \u{00B7} \(info.statusText)").lineLimit(1).fixedSize().layoutPriority(1)
                            }
                            .textStyle(.caption).monospacedDigit().foregroundStyle(Theme.textTertiary)
                            .accessibilityElement(children: .combine)
                        } else {
                            Favicon(url: item.faviconURL, domain: item.domain)
                            Text(item.domain).textStyle(.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                        }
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
                    IconButton(icon: .arrowUpRight, label: "Open \(item.domain) in your browser", size: 28, bordered: false, tint: active ? Theme.textPrimary : Theme.textTertiary) {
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
        .animation(Motion.fade, value: active)
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(selected ? Theme.lineFocus : .clear, lineWidth: 2))
        .modifier(SaveInteraction(item: item, items: items, focused: focused, move: move, label: item.spokenSummary))
        .onHover { hovering = $0 }
        .onChange(of: focused.wrappedValue == item.id) { _, now in keyboardFocus = now && isKeyboardFocusChange() }
        .modifier(DesignExportWarm(item: item, active: active))
    }
}

/// A card or row hovered or keyboard focused for 300 ms has its layers made, so a drag that
/// follows hands them over (`AppModel.warmDesignExport`). Leaving before then cancels it.
private struct DesignExportWarm: ViewModifier {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    let active: Bool

    func body(content: Content) -> some View {
        content.task(id: active) {
            guard active else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            model.warmDesignExport(item, reason: .hover)
        }
    }
}

// MARK: Stack

/// Stack folds the page's saves into one pile per website, the site saved from most
/// recently first, with files from this Mac in their own pile. It follows the page and the
/// kinds chip, so it shows the sites of one space, or the fonts by site. Opening a pile
/// shows its saves as a Grid on the same page.
struct SaveStacks: View {
    @Environment(AppModel.self) private var model
    let items: [SavedItem]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 32, alignment: .top)], alignment: .leading, spacing: 36) {
            ForEach(SitePile.group(items)) { pile in
                Pile(pile: pile) { model.openPile(pile) }
            }
        }
        .padding(.top, 8)
    }
}

private struct Pile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let pile: SitePile
    let action: () -> Void
    @ViewState private var hovering = false

    private var title: String { pile.title }
    private var caption: String { "\(Formatting.saves(pile.items.count)) · \(Formatting.age(pile.newest))" }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 16) {
                ZStack {
                    ForEach(Array(pile.items.prefix(4).enumerated().reversed()), id: \.element.id) { index, item in
                        Group {
                            // A book stands in the card like it does in the grid, not edge to edge.
                            if item.kind == .book { BookCardPreview(item: item, showsProgress: false) } else { SavePreview(item: item, iconSize: 22) }
                        }
                            .frame(width: 180, height: 113)
                            .background(Theme.surfaceCard)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.lineHairline))
                            .overlay(alignment: .bottomLeading) { if index == 0 { siteMark.padding(8) } }
                            .shadow(color: Shadows.hairlineColor, radius: 2, y: 1)
                            .rotationEffect(.degrees(rotation(index)))
                            .offset(x: Double(index) * (hovering && !reduceMotion ? 10 : 4), y: Double(index) * -4)
                    }
                }
                .frame(height: 150)
                VStack(spacing: 4) {
                    Text(title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Text(caption).textStyle(.caption).foregroundStyle(Theme.textTertiary)
                        .contentTransition(.numericText(value: Double(pile.items.count)))
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.animation(reduceMotion), value: hovering)
        .accessibilityLabel("\(title), \(caption)")
        .accessibilityHint("Shows these saves as a grid")
    }

    /// The site's favicon on the front cover, or a laptop for files from this Mac.
    @ViewBuilder
    private var siteMark: some View {
        Group {
            if pile.isNotes {
                AppIconImage(.note, size: 16).foregroundStyle(AccentTones.yellow.text)
            } else if pile.isBooks {
                AppIconImage(.bookOpen, size: 16).foregroundStyle(SaveKind.book.tones.text)
            } else {
                Favicon(url: pile.faviconURL, domain: pile.domain ?? LibraryStore.localDomain)
            }
        }
        .padding(3)
        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.lineHairline))
        .accessibilityHidden(true)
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
            switch item.kind {
            case .prompt:
                Button(item.isSkill ? "Copy Skill" : "Copy Prompt") { model.copyPrompt(item) }
                if !item.isSkill { Button("Copy as Written") { model.copyAsWritten(item) } }
                Button("Copy for AI") { model.copyForAI(item) }
                if item.webURL != nil { Button("Copy Link") { model.copyLink(item) } }
                Button("Open Text File") { model.openTextFile(item) }
                Button("Change to Code") { model.convert(item, to: .code) }
            case .code:
                Button("Copy Code") { model.copyCodeSave(item) }
                Button("Copy for AI") { model.copyForAI(item) }
                if item.webURL != nil { Button("Copy Link") { model.copyLink(item) } }
                Button("Open Text File") { model.openTextFile(item) }
                Button("Change to Prompt") { model.convert(item, to: .prompt) }
            case .board:
                Button("Copy for AI") { model.copyForAI(item) }
                Button("Copy Image") { model.copyBoardSheet(item) }
            case .note:
                Button("Copy Note") { model.copyNote(item) }
                Button("Copy for AI") { model.copyForAI(item) }
                Button("Open Text File") { model.openTextFile(item) }
            case .book:
                Button("Copy for AI") { model.copyForAI(item) }
                Button("Open Highlights File") { model.openTextFile(item) }
            default:
                // An animation shares its video or its code; with neither, its link.
                if MotionShare.options(for: item).isEmpty {
                    Button("Copy for AI") { model.copyForAI(item) }
                } else {
                    MotionShareMenuItems(item: item)
                }
                if AppModel.peekURL(item) != nil { Button("Copy Image") { model.copyImage(item) } }
                // Editable layers for design apps, never on a plain copy (`DesignExport`).
                let offer = DesignExport.offer(for: item)
                if offer.contains(.figma) { Button("Copy for Figma") { model.copyForFigma(item) } }
                if offer.contains(.webflow) { Button("Copy for Webflow") { model.copyForWebflow(item) } }
                if item.kind == .section, item.htmlURL != nil { Button("Copy Code") { model.copyCode(item) } }
                if item.webURL != nil { Button("Copy Link") { model.copyLink(item) } }
            }
        }
        if many, AppModel.boardPictures(targets).count >= 2 {
            Button("Make Board from \(AppModel.boardPictures(targets).count) Saves") { model.makeBoard(from: targets) }
        }
        // A note's title is its first line, and it has no picture to look alike.
        if !many, item.kind != .note, item.kind != .book { Button("Find Similar") { model.findSimilar(item) } }
        Divider()
        Button(targets.allSatisfy(\.save.starred) ? "Unstar" : "Star") { model.toggleStar(item) }
        // A note's title is its first line; a book's is changed on its page.
        if !many, item.kind != .note, item.kind != .book { Button("Rename\u{2026}") { withCVAnimation { model.dialog = .renameSave(item) } } }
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
    /// The whole circle is the button: 28 on a card, `LibraryToolbar.controlHeight` in a toolbar.
    var size: CGFloat = 28
    /// The control fill, as a toolbar's round buttons (Star) have.
    var bordered = false
    @ViewState private var hovering = false
    @FocusState private var focused: Bool
    @Environment(\.onCardSurface) private var onCard

    var body: some View {
        let lit = highlighted || ((bordered || floating) && LibraryToolbar.isHighlighted(hovering: hovering, focused: focused, enabled: true))
        Menu {
            ItemMenuItems(item: item)
        } label: {
            AppIconImage(.dotsThree, size: 16)
                .foregroundStyle(Theme.textPrimary)
                .frame(width: size, height: size)
                .background(fill(lit: lit), in: Circle())
                .overlay { if floating { Circle().strokeBorder(Theme.lineRing) } }
                .shadow(color: floating ? Shadows.floatColor : .clear, radius: 4, y: 2)
                .contentShape(Circle())
                .contentShape(.focusEffect, Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .focused($focused)
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: lit)
        .accessibilityLabel("More actions for \(item.title)")
    }

    /// The same fills as `IconButton`, so More matches Star beside it and the card's other floating buttons.
    private func fill(lit: Bool) -> Color {
        if floating { return lit ? Theme.surfaceControl : Theme.surfacePage }
        if bordered { return lit ? Theme.fillControlHover : (onCard ? Theme.fillControlOnCard : Theme.fillControl) }
        return lit ? Theme.surfaceControl : .clear
    }
}

// MARK: Downloading

/// A save whose folder came from iCloud Drive, Dropbox or another provider before its
/// save.json. Only the folder name is known, so it shows the title from it, until the save is
/// complete and takes its place.
struct DownloadingCard: View {
    let save: PendingSave

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SaveCard.radius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 12) {
                ProgressView().controlSize(.small)
                AppIconImage(.cloudArrowDown, size: 28)
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(16.0 / 10.0, contentMode: .fit)
            .overlay { Shimmer() }
            .background(Theme.surfaceCard)
            .clipShape(shape)
            .ring(shape)
            VStack(alignment: .leading, spacing: 4) {
                Text(save.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("Downloading from \(save.provider)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.top, 10)
            .padding(.horizontal, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(save.title), downloading from \(save.provider)")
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
                    Text("Downloading from \(save.provider)").textStyle(.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: 130 + 84 + SaveRow.actionsWidth + 32, height: 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(save.title), downloading from \(save.provider)")
    }
}

/// A quiet light band that passes over a card while its save is still downloading.
/// Status, not decoration; none with reduced motion.
struct Shimmer: View {
    @Environment(\.cvReduceMotion) private var reduceMotion
    /// Paused while the window is in the background, so a waiting card costs nothing then.
    @Environment(\.controlActiveState) private var activeState
    @ViewState private var phase: CGFloat = 0

    var body: some View {
        if !reduceMotion, activeState == .key {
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
