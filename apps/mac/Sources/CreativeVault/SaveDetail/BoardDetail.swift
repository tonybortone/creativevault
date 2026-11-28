import AppKit
import CreativeVaultCore
import SwiftUI
import UniformTypeIdentifiers

/// A board in the detail: its pictures in the order they were added, each with a caption.
/// Images dropped anywhere on it are added; a tile's remove button, its menu or Delete takes a
/// picture off the board, with Undo. Space opens Quick Look over all of them.
struct BoardDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @FocusState private var focus: String?
    @ViewState private var targeted = false

    private var entries: [Save.BoardInfo.Item] { item.save.board?.items ?? [] }
    private var urls: [URL] { entries.compactMap { item.fileURL($0.file) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(Formatting.plural(entries.count, "picture")).textStyle(.caption).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button { add() } label: { AppLabel("Add images\u{2026}", icon: .plus) }
                        .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                        .disabled(entries.count >= Save.Limits.boardItems)
                }
                if entries.isEmpty {
                    Text("Drop images to add them to this board")
                        .textStyle(.labelRegular).foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, minHeight: 220)
                        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], alignment: .leading, spacing: 16) {
                        ForEach(Array(entries.enumerated()), id: \.element.file) { index, entry in
                            BoardTile(item: item, entry: entry, index: index, count: entries.count, urls: urls, focus: $focus)
                        }
                    }
                }
            }
            .padding(2)
        }
        .scrollIndicators(.never)
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Theme.lineFocus, lineWidth: 2).opacity(targeted ? 1 : 0).allowsHitTesting(false))
        // Files from the Finder only: a card dragged from the grid carries the save type and
        // its layers file, which is never added here as a picture.
        .onDrop(of: [.fileURL], delegate: FileDropDelegate(targeted: $targeted, count: .constant(0)) { urls in
            model.addBoardImages(item, from: urls)
        })
        .onKeyPress(.space) {
            guard focus != nil || model.detailFocus == .none else { return .ignored }
            model.quickLook(urls, from: focus.flatMap { item.fileURL($0) })
            return .handled
        }
        .onChange(of: focus) { _, path in
            if let path { model.detailFocus = .boardTile(path) } else if case .boardTile = model.detailFocus { model.detailFocus = .none }
        }
        .onChange(of: model.detailFocusMove) { _, move in
            guard let current = focus, let index = entries.firstIndex(where: { $0.file == current }) else { return }
            let next = index + (move.forward ? 1 : -1)
            if entries.indices.contains(next) { focus = entries[next].file }
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        model.addBoardImages(item, from: panel.urls)
    }
}

/// One picture of a board with its caption field. Hover or keyboard focus shows its remove
/// button.
private struct BoardTile: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    let entry: Save.BoardInfo.Item
    let index: Int
    let count: Int
    let urls: [URL]
    var focus: FocusState<String?>.Binding
    @ViewState private var caption = ""
    @ViewState private var hovering = false
    @FocusState private var editingCaption: Bool

    private var url: URL? { item.fileURL(entry.file) }
    private var focused: Bool { focus.wrappedValue == entry.file }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EdgeToEdgeImage(url: url, kind: .image)
                .aspectRatio(aspect, contentMode: .fit)
                .background(Theme.surfaceCard)
                .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                    .strokeBorder(focused ? Theme.lineFocus : Theme.lineHairline, lineWidth: focused ? 2 : 1))
                .overlay(alignment: .topTrailing) {
                    IconButton(icon: .x, label: "Remove from board", size: 28, bordered: false, floating: true) {
                        model.removeBoardImage(item, path: entry.file)
                    }
                    .focusable(false)
                    .padding(8)
                    .opacity(hovering || focused ? 1 : 0)
                    .allowsHitTesting(hovering || focused)
                }
                .contentShape(Rectangle())
                .focusable()
                .focusEffectDisabled()
                .focused(focus, equals: entry.file)
                .onTapGesture { focus.wrappedValue = entry.file }
                .simultaneousGesture(TapGesture(count: 2).onEnded { model.quickLook(urls, from: url) })
                .onHover { hovering = $0 }
                .contextMenu {
                    Button("Quick Look") { model.quickLook(urls, from: url) }
                    if let url { Button("Copy Image") { model.copyPicture(url) } }
                    if let source = entry.sourceURL, let address = URL(string: source) {
                        Button("Open Source Website") { NSWorkspace.shared.open(address) }
                    }
                    Divider()
                    Button("Remove from Board", role: .destructive) { model.removeBoardImage(item, path: entry.file) }
                }
                .accessibilityLabel(entry.caption ?? "Picture \(index + 1) of \(count)")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "Remove from board") { model.removeBoardImage(item, path: entry.file) }
            TextField("Add a caption", text: $caption)
                .textFieldStyle(.plain)
                .textStyle(.caption)
                .foregroundStyle(Theme.textPrimary)
                .focused($editingCaption)
                .onSubmit { model.setCaption(item, path: entry.file, caption: caption) }
                .onChange(of: editingCaption) { _, now in if !now { model.setCaption(item, path: entry.file, caption: caption) } }
                .accessibilityLabel("Caption of picture \(index + 1)")
        }
        .onAppear { caption = entry.caption ?? "" }
        .onChange(of: entry.caption) { _, value in if !editingCaption { caption = value ?? "" } }
    }

    private var aspect: CGFloat {
        guard let width = entry.width, let height = entry.height, width > 0, height > 0 else { return 4.0 / 3.0 }
        return CGFloat(width / height)
    }
}
