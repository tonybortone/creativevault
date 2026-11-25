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
        HStack(spacing: 12) {
            if let onBack, titleIsBack {
                BackButton(title: title, action: onBack)
            } else {
                if let onBack {
                    IconButton(icon: .caretLeft, label: "Back", size: 28, bordered: false, tint: Theme.textSecondary, action: onBack)
                        .keyboardShortcut("[", modifiers: .command)
                }
                Text(title)
                    .textStyle(.callout)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .opacity(titleVisible ? 1 : 0)
                    .accessibilityHidden(!titleVisible)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 12)
            HStack(spacing: 12) { trailing }
        }
        // The same left edge as the page's heading, chips and cards.
        .padding(.horizontal, 32)
        .frame(height: 60)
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
        .buttonStyle(PillButtonStyle(kind: .primary))
        .help("Open \(model.browserName), then press \(model.pickerShortcut) on any page to capture")
        .accessibilityLabel("Open \(model.browserName)")
        .accessibilityHint("Then press Control Shift C on any page to capture")
    }
}

/// New note, in the space or folder on screen.
struct NewNoteButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        IconButton(icon: .note, label: "New note \u{2325}\u{2318}N") { model.newNote() }
            .accessibilityLabel("New note")
    }
}

/// New book, in the space or folder on screen.
struct NewBookButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        IconButton(icon: .bookOpen, label: "New book \u{2303}\u{2318}N") { model.newBook() }
            .accessibilityLabel("New book")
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
            label: "View"
        )
    }
}

/// The toolbar's Sort menu: Newest, Oldest, Name, Website, Kind. One sort per page, shared by
/// Grid and List and remembered.
struct SortMenu: View {
    @Environment(AppModel.self) private var model
    let filter: LibraryFilter
    @ViewState private var hovering = false

    var body: some View {
        let sort = model.sort(for: filter)
        Menu {
            SortMenuItems(filter: filter)
        } label: {
            AppIconImage(.arrowsDownUp, size: 16)
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 32, height: 32)
                .background(hovering ? Theme.surfaceControl : Theme.surfacePage, in: Circle())
                .overlay(Circle().strokeBorder(Theme.lineHairline))
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .help("Sort: \(sort.title)")
        .accessibilityLabel("Sort")
        .accessibilityValue(sort.title)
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
