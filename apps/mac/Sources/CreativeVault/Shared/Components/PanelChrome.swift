import CreativeVaultCore
import SwiftUI

/// The 60 px toolbar at the top of the content panel.
struct PanelToolbar<Trailing: View>: View {
    let title: String
    var onBack: (() -> Void)? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let onBack {
                IconButton(symbol: "chevron.left", label: "Back", size: 28, bordered: false, tint: Theme.textSecondary, action: onBack)
                    .keyboardShortcut("[", modifiers: .command)
            }
            Text(title)
                .textStyle(.callout)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            HStack(spacing: 12) { trailing }
        }
        .padding(.horizontal, 20)
        .frame(height: 60)
    }
}

extension PanelToolbar where Trailing == EmptyView {
    init(title: String, onBack: (() -> Void)? = nil) {
        self.init(title: title, onBack: onBack) { EmptyView() }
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
                FolderGlyph(colour: glyph, size: 28)
                    .padding(.top, 6)
                    .padding(.trailing, 4)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .textStyle(.title)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .textStyle(.callout)
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            accessory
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
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.right.square")
                Text("Open \(model.browserName)")
                Text(Kbd.chromePicker.replacingOccurrences(of: " ", with: ""))
                    .font(CVFonts.mono(size: 12, weight: .medium))
                    .opacity(0.6)
            }
        }
        .buttonStyle(PillButtonStyle(kind: .primary))
        .help("Open \(model.browserName), then press \(Kbd.chromePicker) on any page to capture")
        .accessibilityLabel("Open \(model.browserName)")
        .accessibilityHint("Then press Control Shift C on any page to capture")
    }
}

/// List, Grid and Stack.
struct ViewModeSwitch: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SegmentedSwitch(
            segments: [
                .init(value: ViewMode.list, title: "List", symbol: "list.bullet"),
                .init(value: ViewMode.grid, title: "Grid", symbol: "square.grid.2x2"),
                .init(value: ViewMode.stack, title: "Stack", symbol: "square.stack.3d.up"),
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
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 14, weight: .semibold))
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
