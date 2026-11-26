import CreativeVaultCore
import SwiftUI

/// The 60 px toolbar at the top of the content panel.
struct PanelToolbar<Trailing: View>: View {
    let title: String
    var onBack: (() -> Void)? = nil
    /// The detail's toolbar: the title names the page Back returns to ("‹ All saves") and
    /// is part of the Back button.
    var titleIsBack = false
    /// Shown only once the page's own big heading has scrolled under the toolbar, so a page
    /// never says its name twice.
    var titleVisible = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        // The buttons are laid out first, in the room the title cannot take from them; the
        // title gets what they leave. It is always laid out, shown or not, so scrolling the
        // page's heading under the toolbar never folds or moves a button.
        PanelToolbarLayout {
            if let onBack, !titleIsBack {
                IconButton(icon: .caretLeft, label: "Back", size: 28, bordered: false, tint: Theme.textSecondary, action: onBack)
                    .keyboardShortcut("[", modifiers: .command)
                    .padding(.trailing, 12)
            } else {
                Color.clear.frame(width: 0, height: 0)
            }
            if let onBack, titleIsBack {
                BackButton(title: title, action: onBack)
            } else {
                ToolbarTitle(title: title)
                    .opacity(titleVisible ? 1 : 0)
                    .accessibilityHidden(!titleVisible)
            }
            HStack(spacing: LibraryToolbar.itemGap) { trailing }
        }
        // The same left edge as the page's heading, chips and cards.
        .padding(.horizontal, 32)
        .frame(height: 60)
    }
}

/// The page's name in the toolbar: whole when it fits, cut short when only part of it does,
/// and not at all when less than `LibraryToolbar.minimumTitleWidth` is left (the rule
/// `LibraryToolbar.titleFit` states).
private struct ToolbarTitle: View {
    let title: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            text
            text.frame(idealWidth: LibraryToolbar.minimumTitleWidth, maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: 0, height: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var text: some View {
        Text(title)
            .textStyle(.callout)
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
    }
}

/// Places the toolbar's three parts: what sits before the title (Back, or nothing), the
/// title, and the buttons on the right. The buttons get `LibraryToolbar.controlsRoom`, which
/// leaves out the title, so their words fold only when the window itself is too narrow; the
/// title takes `LibraryToolbar.titleRoom`, what they leave.
private struct PanelToolbarLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = proposal.width ?? (sizes.map(\.width).reduce(0, +) + LibraryToolbar.groupGap)
        return CGSize(width: width, height: proposal.height ?? sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let (before, title, controls) = (subviews[0], subviews[1], subviews[2])
        let beforeWidth = before.sizeThatFits(.unspecified).width
        // The Back button with the page's name (a save's toolbar) cannot go, so its narrowest
        // is kept for it; a plain title can, so it keeps nothing.
        let titleMinimum = title.sizeThatFits(ProposedViewSize(width: 0, height: bounds.height)).width
        let room = LibraryToolbar.controlsRoom(row: bounds.width, leading: beforeWidth + titleMinimum)
        let controlsProposal = ProposedViewSize(width: room, height: bounds.height)
        let controlsWidth = controls.sizeThatFits(controlsProposal).width
        let titleRoom = LibraryToolbar.titleRoom(row: bounds.width, leading: beforeWidth, controls: controlsWidth)

        before.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        title.place(
            at: CGPoint(x: bounds.minX + beforeWidth, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(width: titleRoom, height: bounds.height)
        )
        controls.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: controlsProposal)
    }
}

extension PanelToolbar where Trailing == EmptyView {
    init(title: String, onBack: (() -> Void)? = nil, titleVisible: Bool = true) {
        self.init(title: title, onBack: onBack, titleVisible: titleVisible) { EmptyView() }
    }
}

/// "‹ All saves": back to the page a save was opened from.
private struct BackButton: View {
    let title: String
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                AppIconImage(.caretLeft, size: 16)
                Text(title)
                    .textStyle(.callout)
                    .lineLimit(1)
            }
            .foregroundStyle(hovering ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.surfaceControl.opacity(hovering ? 1 : 0), in: Capsule())
            .padding(.horizontal, -10)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("[", modifiers: .command)
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .help("Back to \(title) (⌘[)")
        .accessibilityLabel("Back to \(title)")
    }
}

/// Big page title with a line under it.
struct PageHeading<Accessory: View>: View {
    let title: String
    let subtitle: String
    /// A space or folder page shows its folder before the title, so it keeps its identity.
    var glyph: SpaceColour? = nil
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .top) {
            if let glyph {
                SpaceFolderIcon(colour: glyph, size: 30)
                    .padding(.top, 6)
                    .padding(.trailing, 4)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .textStyle(.title)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    // Where the title ends in the page's scroll view (`tracksPageHeading`).
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: PageHeadingBottomKey.self, value: proxy.frame(in: .named(PageHeadingBottomKey.space)).maxY)
                    })
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .textStyle(.callout)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            Spacer()
            accessory
        }
    }
}

/// Where the page's big title ends in its scroll view, so the toolbar can name the page only
/// once the title has scrolled under it.
struct PageHeadingBottomKey: PreferenceKey {
    static let space = "page-scroll"
    static let defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}

extension View {
    /// On a page's ScrollView: `visible` stays true while its `PageHeading` title is in view.
    func tracksPageHeading(_ visible: Binding<Bool>) -> some View {
        modifier(TracksPageHeading(visible: visible))
    }
}

private struct TracksPageHeading: ViewModifier {
    @Environment(\.cvReduceMotion) private var reduceMotion
    @Binding var visible: Bool

    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: PageHeadingBottomKey.space)
            .onPreferenceChange(PageHeadingBottomKey.self) { bottom in
                let inView = bottom > 4
                MainActor.assumeIsolated {
                    if inView != visible { withAnimation(Motion.animation(reduceMotion)) { visible = inView } }
                }
            }
    }
}

extension PageHeading where Accessory == EmptyView {
    init(title: String, subtitle: String, glyph: SpaceColour? = nil) {
        self.init(title: title, subtitle: subtitle, glyph: glyph) { EmptyView() }
    }
}

/// Black "Open Chrome ⌃⇧C" button: it opens the capture browser, where the shortcut starts
/// capturing. It says what it does; the app itself cannot capture.
struct CaptureButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.startCapture()
        } label: {
            // The shortcut works inside Chrome, not here, so it lives in the tooltip only.
            HStack(spacing: 8) {
                AppIconImage(.arrowSquareOut, size: 16)
                Text("Open \(model.browserName)")
            }
        }
        .buttonStyle(PillButtonStyle(kind: .primary, height: LibraryToolbar.controlHeight))
        .fixedSize()
        .help("Open \(model.browserName), then press \(model.pickerShortcut) on any page to capture")
        .accessibilityLabel("Open \(model.browserName)")
        .accessibilityHint("Then press Control Shift C on any page to capture")
    }
}

/// A toolbar button that says what it does, its icon and its words, or its icon alone when
/// the window is narrow. The words stay in the tooltip and for VoiceOver either way.
struct ToolbarActionButton: View {
    let action: LibraryToolbar.Action
    var showsTitle = true
    var kind: PillButtonStyle.Kind = .secondary
    let perform: () -> Void

    var body: some View {
        Button(action: perform) {
            if showsTitle {
                AppLabel(action.title, icon: action.icon, iconSize: 16)
            } else {
                AppIconImage(action.icon, size: 16)
            }
        }
        .buttonStyle(PillButtonStyle(kind: kind, height: LibraryToolbar.controlHeight, square: !showsTitle))
        .fixedSize()
        .help(action.help)
        .accessibilityLabel(action.accessibilityLabel)
        .accessibilityHint(action.accessibilityHint ?? "")
    }
}

/// New note, in the space or folder on screen.
struct NewNoteButton: View {
    @Environment(AppModel.self) private var model
    var showsTitle = true

    var body: some View {
        ToolbarActionButton(action: LibraryToolbar.newNote, showsTitle: showsTitle) { model.newNote() }
    }
}

/// New book, in the space or folder on screen.
struct NewBookButton: View {
    @Environment(AppModel.self) private var model
    var showsTitle = true

    var body: some View {
        ToolbarActionButton(action: LibraryToolbar.newBook, showsTitle: showsTitle) { model.newBook() }
    }
}

/// List, Grid and Stack.
struct ViewModeSwitch: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SegmentedSwitch(
            segments: [
                .init(value: ViewMode.list, title: "List", icon: .list),
                .init(value: ViewMode.grid, title: "Grid", icon: .squaresFour),
                .init(value: ViewMode.stack, title: "Stack", icon: .stack),
            ],
            selection: $model.viewMode,
            label: "View",
            height: LibraryToolbar.controlHeight
        )
        .fixedSize()
    }
}

/// The library page's toolbar: how the page is shown (Sort, then List, Grid and Stack), a
/// wider gap, then what can be made here (New note, New book, then Open Chrome). On a narrow
/// window the Sort word folds first, then the words of New note and New book.
struct LibraryToolbarControls: View {
    let filter: LibraryFilter

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(.full)
            row(.sortIcon)
            row(.icons)
        }
    }

    private func row(_ fold: ToolbarFold) -> some View {
        HStack(spacing: LibraryToolbar.groupGap) {
            HStack(spacing: LibraryToolbar.itemGap) {
                SortMenu(filter: filter, showsTitle: fold.showsSortWord)
                ViewModeSwitch()
            }
            HStack(spacing: LibraryToolbar.itemGap) {
                NewNoteButton(showsTitle: fold.showsMakeWords)
                NewBookButton(showsTitle: fold.showsMakeWords)
                CaptureButton()
            }
        }
        .fixedSize()
    }
}

/// The toolbar's Sort menu: Newest, Oldest, Name, Website, Kind. One sort per page, shared by
/// Grid and List and remembered. It says the current order; in Stack, which is grouped by
/// website, it stays in its place, disabled, so the row never moves.
struct SortMenu: View {
    @Environment(AppModel.self) private var model
    let filter: LibraryFilter
    var showsTitle = true
    @ViewState private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        let sort = LibraryToolbar.sort(model.sort(for: filter), viewMode: model.viewMode)
        let lit = LibraryToolbar.isHighlighted(hovering: hovering, focused: focused, enabled: sort.isEnabled)
        Menu {
            SortMenuItems(filter: filter)
        } label: {
            HStack(spacing: 6) {
                AppIconImage(sort.icon, size: 16)
                if showsTitle {
                    // As wide as the longest order, so a new sort never shifts the row.
                    ZStack(alignment: .leading) {
                        ForEach(LibraryToolbar.sortWords, id: \.self) { Text($0).hidden() }
                        Text(sort.title)
                    }
                    .accessibilityHidden(true)
                    AppIconImage(.caretDown, size: 12)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .font(.system(size: 14, weight: .medium))
            .tracking(-0.28)
            .lineLimit(1)
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, showsTitle ? 14 : 0)
            .frame(width: showsTitle ? nil : LibraryToolbar.controlHeight, height: LibraryToolbar.controlHeight)
            .background(lit ? Theme.surfaceRaised : Theme.surfacePage, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.lineHairline))
            .shadow(color: Shadows.hairlineColor, radius: 1, y: 1)
            .opacity(sort.isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
            .contentShape(.focusEffect, Capsule())
            // One element for the icon, the word and the caret, so VoiceOver stops on Sort once.
            .accessibilityElement(children: .ignore)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!sort.isEnabled)
        .focused($focused)
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: lit)
        .help(sort.help)
        .accessibilityLabel(sort.accessibilityLabel)
        .accessibilityHint(sort.accessibilityHint)
    }
}

/// The sort options, for the toolbar menu, View › Sort By and the page's right click menu.
struct SortMenuItems: View {
    @Environment(AppModel.self) private var model
    let filter: LibraryFilter

    var body: some View {
        ForEach(SaveSort.menu, id: \.self) { option in
            Toggle(option.title, isOn: Binding(
                get: { model.sort(for: filter).matches(option) },
                set: { _ in withCVAnimation { model.setSort(option, for: filter) } }
            ))
        }
    }
}

/// List, Grid and Stack, for View As in the page's right click menu.
struct ViewAsMenuItems: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach([(ViewMode.list, "List"), (.grid, "Grid"), (.stack, "Stack")], id: \.0) { mode, title in
            Toggle(title, isOn: Binding(
                get: { model.viewMode == mode },
                set: { _ in withCVAnimation { model.viewMode = mode } }
            ))
        }
    }
}
