import CreativeVaultCore
import SwiftUI

// MARK: Grid

struct SaveGrid: View {
    @Environment(\.cvReduceMotion) private var reduceMotion
    let items: [SavedItem]
    /// Saves still arriving from iCloud, placed by date among the others.
    var pending: [PendingSave] = []

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 420), spacing: 32, alignment: .top)], alignment: .leading, spacing: 28) {
            ForEach(LibraryEntry.merge(items, pending)) { entry in
                switch entry {
                case .save(let item): SaveCard(item: item).transition(Motion.arrival(reduceMotion))
                case .pending(let save): DownloadingCard(save: save).transition(Motion.arrival(reduceMotion))
                }
            }
        }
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

/// A save in the grid, like a gallery card: a soft panel with the saved preview as an
/// artboard, the kind and the source inside at the bottom, the title underneath. Hover or
/// keyboard focus lifts it and shows Star, Copy for AI and ….
struct SaveCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let item: SavedItem
    /// Why it matched, on a results page: shown instead of the age.
    var reason: SearchReason? = nil
    @ViewState private var hovering = false
    @ViewState private var keyboardFocus = false
    @FocusState private var focus: Part?

    enum Part { case card, star, copy, open, more }

    private var active: Bool { hovering || keyboardFocus }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topTrailing) {
                Button { model.open(item) } label: {
                    card
                }
                .buttonStyle(.plain)
                .focused($focus, equals: .card)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityHint("Opens the save")

                // Always in the keyboard order, shown on hover or keyboard focus.
                HStack(spacing: 8) {
                    IconButton(symbol: item.save.starred ? "star.fill" : "star", label: item.save.starred ? "Unstar" : "Star", size: 28, bordered: false, floating: true, tint: item.save.starred ? Theme.accentYellowText : Theme.textPrimary) {
                        model.toggleStar(item)
                    }
                    .focused($focus, equals: .star)
                    Button { model.copyForAI(item) } label: {
                        Label("Copy for AI", systemImage: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.leading, 12)
                            .padding(.trailing, 12)
                            .padding(.vertical, 8)
                            .background(Theme.surfacePage, in: Capsule())
                            .floatShadow()
                    }
                    .buttonStyle(.plain)
                    .focused($focus, equals: .copy)
                    if item.webURL != nil {
                        IconButton(symbol: "arrow.up.right", label: "Open \(item.domain) in your browser", size: 28, bordered: false, floating: true) {
                            model.openSource(item)
                        }
                        .focused($focus, equals: .open)
                    }
                    MoreMenuButton(item: item, floating: true)
                        .focused($focus, equals: .more)
                }
                .padding(12)
                .opacity(active ? 1 : 0)
                .allowsHitTesting(active)
            }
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
                if let reason {
                    ReasonChip(reason: reason)
                } else {
                    Text(Formatting.age(item.createdAt))
                        .font(CVFonts.mono(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 4)
            .accessibilityHidden(true)
        }
        .onHover { hovering = $0 }
        .onChange(of: focus) { _, part in keyboardFocus = part != nil && (keyboardFocus || isKeyboardFocusChange()) }
        .animation(Motion.animation(reduceMotion), value: active)
        .contextMenu { ItemMenuItems(item: item) }
        .onDeleteCommand { model.requestDelete(item) }
        .draggable(item.folderURL)
    }

    private var card: some View {
        SaveArtboard(item: item, playing: active && !reduceMotion)
            .scaleEffect(active && !reduceMotion ? 1.02 : 1)
            .overlay(alignment: .bottom) { CardBottomRow(item: item) }
        .aspectRatio(4.0 / 3.0, contentMode: .fit)
        .background(Theme.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(active ? Theme.lineStrong : Theme.lineHairline))
        .shadow(color: active ? Shadows.floatColor : .clear, radius: 10, y: 6)
        .offset(y: active && !reduceMotion ? -2 : 0)
        .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.panel))
        .heroGeometry(item.id)
    }

    private var accessibilityLabel: String {
        var label = "\(item.title), \(item.kind.displayName) from \(item.domain), saved \(Formatting.spokenAge(item.createdAt))"
        if item.save.starred { label += ", starred" }
        if let reason { label += ", found by \(reason.label)" }
        return label
    }
}

// MARK: List

struct SaveList: View {
    let items: [SavedItem]
    var pending: [PendingSave] = []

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
                    case .save(let item): SaveRow(item: item)
                    case .pending(let save): DownloadingRow(save: save)
                    }
                }
            }
        }
    }
}

struct SaveRow: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    /// Open website and the … menu at the end of the row.
    static let actionsWidth: CGFloat = 28 + 4 + 28
    @ViewState private var hovering = false
    @ViewState private var keyboardFocus = false
    @FocusState private var focused: Bool

    private var active: Bool { hovering || keyboardFocus }

    var body: some View {
        HStack(spacing: 16) {
            Button { model.open(item) } label: {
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
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($focused)
            .accessibilityLabel("\(item.title), \(item.kind.displayName) from \(item.domain), saved \(Formatting.spokenAge(item.createdAt))\(item.save.starred ? ", starred" : "")")
            HStack(spacing: 4) {
                if item.webURL != nil {
                    IconButton(symbol: "arrow.up.right", label: "Open \(item.domain) in your browser", size: 28, bordered: false, tint: active ? Theme.textPrimary : Theme.textTertiary) {
                        model.openSource(item)
                    }
                } else {
                    Color.clear.frame(width: 28, height: 28)
                }
                MoreMenuButton(item: item, floating: false, highlighted: active)
                    .frame(width: 28)
            }
            .frame(width: Self.actionsWidth)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(active ? Theme.surfaceRaised : .clear, in: RoundedRectangle(cornerRadius: Radius.control))
        .onHover { hovering = $0 }
        .onChange(of: focused) { _, isFocused in keyboardFocus = isFocused && isKeyboardFocusChange() }
        .contextMenu { ItemMenuItems(item: item) }
        .onDeleteCommand { model.requestDelete(item) }
        .draggable(item.folderURL)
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

/// The … menu on every save: Open, Copy for AI, Copy link, Move to space, Duplicate, Delete.
struct ItemMenuItems: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    var body: some View {
        Button("Open") { model.open(item) }
        if item.webURL != nil {
            Button("Open website") { model.openSource(item) }
        }
        Button("Copy for AI") { model.copyForAI(item) }
        Button("Copy link") { model.copyLink(item) }
        Button("Find similar") { model.findSimilar(item) }
        Button(item.save.starred ? "Unstar" : "Star") { model.toggleStar(item) }
        Menu("Move to space") {
            ForEach(model.snapshot.spaces) { space in
                Button(space.name) { model.move(item, to: space) }
                    .disabled(space.folder == item.spaceFolder && item.subfolder == nil)
            }
        }
        Button("Duplicate") { model.duplicate(item) }
        Button("Show in Finder") { model.showInFinder(item) }
        Divider()
        Button("Delete…", role: .destructive) { model.requestDelete(item) }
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
