import CreativeVaultCore
import SwiftUI

// MARK: Grid

struct SaveGrid: View {
    let items: [SavedItem]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 420), spacing: 30, alignment: .top)], alignment: .leading, spacing: 28) {
            ForEach(items) { item in
                SaveCard(item: item)
            }
        }
    }
}

/// A save in the grid. Hover (or keyboard focus) lifts it and shows Copy for AI and ….
struct SaveCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let item: SavedItem
    @ViewState private var hovering = false
    @FocusState private var focus: Part?

    enum Part { case card, copy, more }

    private var active: Bool { hovering || focus != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                Button { model.open(item) } label: {
                    preview
                }
                .buttonStyle(.plain)
                .focused($focus, equals: .card)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityHint("Opens the save")

                // Always in the keyboard order, shown on hover or focus.
                HStack(spacing: 6) {
                        Button { model.copyForAI(item) } label: {
                            Label("Copy for AI", systemImage: "chevron.left.forwardslash.chevron.right")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                                .padding(.leading, 10)
                                .padding(.trailing, 12)
                                .padding(.vertical, 6)
                                .background(Theme.surfacePage, in: Capsule())
                                .floatShadow()
                        }
                        .buttonStyle(.plain)
                        .focused($focus, equals: .copy)
                        MoreMenuButton(item: item, floating: true)
                            .focused($focus, equals: .more)
                    }
                    .padding(10)
                    .opacity(active ? 1 : 0)
                    .allowsHitTesting(active)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .textStyle(.label)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 7) {
                    Favicon(url: item.faviconURL, domain: item.domain)
                    Text("\(item.domain) · \(Formatting.age(item.createdAt))")
                        .textStyle(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                    if item.save.starred {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.accentYellowText)
                            .accessibilityLabel("Starred")
                    }
                }
            }
            .padding(.horizontal, 2)
            .accessibilityHidden(true)
        }
        .onHover { hovering = $0 }
        .animation(Motion.animation(reduceMotion), value: active)
        .contextMenu { ItemMenuItems(item: item) }
        .onDeleteCommand { model.requestDelete(item) }
        .draggable(item.folderURL)
    }

    private var preview: some View {
        Color.clear
            .aspectRatio(300.0 / 188.0, contentMode: .fit)
            .overlay { SavePreview(item: item, colourful: model.config.colourfulPreviews, iconSize: 30) }
            .background(Theme.surfaceCard)
            .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(active ? Theme.lineStrong : Theme.lineHairline))
            .shadow(color: active ? Shadows.floatColor : .clear, radius: 10, y: 6)
            .offset(y: active && !reduceMotion ? -2 : 0)
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.panel))
    }

    private var accessibilityLabel: String {
        let label = "\(item.title), \(item.kind.displayName) from \(item.domain), saved \(Formatting.spokenAge(item.createdAt))"
        return item.save.starred ? label + ", starred" : label
    }
}

// MARK: List

struct SaveList: View {
    let items: [SavedItem]

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 16) {
                Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                Text("Type").frame(width: 130, alignment: .leading)
                Text("Added").frame(width: 84, alignment: .trailing)
                Color.clear.frame(width: 28, height: 1)
            }
            .textStyle(.label)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .accessibilityHidden(true)
            LazyVStack(spacing: 2) {
                ForEach(items) { item in
                    SaveRow(item: item)
                }
            }
        }
    }
}

struct SaveRow: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 16) {
            Button { model.open(item) } label: {
                HStack(spacing: 16) {
                    HStack(spacing: 14) {
                        SavePreview(item: item, colourful: model.config.colourfulPreviews, iconSize: 14)
                            .frame(width: 64, height: 40)
                            .background(Theme.surfaceCard)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.lineHairline))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                            HStack(spacing: 6) {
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
            MoreMenuButton(item: item, floating: false, highlighted: hovering || focused)
                .frame(width: 28)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(hovering || focused ? Theme.surfaceRaised : .clear, in: RoundedRectangle(cornerRadius: Radius.control))
        .onHover { hovering = $0 }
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
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 30, alignment: .top)], alignment: .leading, spacing: 36) {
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let items: [SavedItem]
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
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
                VStack(spacing: 2) {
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
        Button("Copy for AI") { model.copyForAI(item) }
        Button("Copy link") { model.copyLink(item) }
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

/// Saves whose folder came from iCloud before their save.json: a plain card each, until the
/// save is complete and takes its place.
struct DownloadingGrid: View {
    let pending: [PendingSave]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 420), spacing: 30, alignment: .top)], alignment: .leading, spacing: 28) {
            ForEach(pending) { save in
                DownloadingCard(save: save)
            }
        }
    }
}

struct DownloadingCard: View {
    let save: PendingSave

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear
                .aspectRatio(300.0 / 188.0, contentMode: .fit)
                .overlay {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Image(systemName: "icloud.and.arrow.down")
                            .font(.system(size: 22))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .background(Theme.surfaceCard)
                .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
            VStack(alignment: .leading, spacing: 4) {
                Text("Downloading from iCloud")
                    .textStyle(.label)
                    .foregroundStyle(Theme.textPrimary)
                Text(save.folderURL.lastPathComponent)
                    .textStyle(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A save is downloading from iCloud")
    }
}
