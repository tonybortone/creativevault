import CreativeVaultCore
import SwiftUI

/// 17 to 22: Settings, with its own page list on the left.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    let page: SettingsPage

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar(title: "Settings")
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(SettingsPage.allCases) { item in
                        SettingsNavItem(page: item, selected: item == page)
                    }
                }
                .frame(width: 188)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Settings pages")
                ScrollView {
                    Group {
                        switch page {
                        case .general: GeneralSettings()
                        case .storage: StorageSettings()
                        case .capture: CaptureSettingsPage()
                        case .copyForAI: CopyForAISettingsPage()
                        case .ai: AIConnectionsPage()
                        case .licence: LicencePage()
                        }
                    }
                    .frame(maxWidth: 650, alignment: .leading)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.automatic)
            }
            .padding(.leading, 28)
            .padding(.trailing, 36)
            .padding(.top, 4)
        }
    }
}

private struct SettingsNavItem: View {
    @Environment(AppModel.self) private var model
    let page: SettingsPage
    let selected: Bool
    @ViewState private var hovering = false

    var body: some View {
        Button {
            withCVAnimation { model.route = .settings(page) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: page.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Text(page.title).textStyle(.labelRegular).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(selected ? Theme.surfaceCard : (hovering ? Theme.surfaceRaised : .clear), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A titled group of rows.
private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: title)
            SettingsCard { content }
        }
        .padding(.bottom, 24)
    }
}

// MARK: General

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup(title: "Appearance") {
                SettingsRow(title: "Theme", subtitle: "Follows macOS unless you pick one") {
                    PillPicker(options: AppConfig.Theme.allCases.map { ($0, $0.title) }, selection: Binding(
                        get: { model.config.theme },
                        set: { value in model.updateConfig { $0.theme = value } }
                    ), label: "Theme")
                }
                SettingsRow(title: "Colourful previews", subtitle: "Use soft colour while a capture loads") {
                    CVToggle(label: "Colourful previews", isOn: Binding(
                        get: { model.config.colourfulPreviews },
                        set: { value in model.updateConfig { $0.colourfulPreviews = value } }
                    ))
                }
                SettingsRow(title: "Open at login", subtitle: "Start CreativeVault when you log in to this Mac", showsDivider: false) {
                    CVToggle(label: "Open at login", isOn: Binding(
                        get: { model.opensAtLogin },
                        set: { model.setOpensAtLogin($0) }
                    ))
                }
            }
            SettingsGroup(title: "Library") {
                SettingsRow(title: "Location", subtitle: model.libraryDisplayName) {
                    Button("Change…") { changeLibrary(model) }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }
                StorageRow(showsDivider: false)
            }
            SettingsGroup(title: "Capture") {
                SettingsRow(title: "Start capturing", subtitle: "Works on any page in Chrome, or press the key you set in Chrome") { Kbd(keys: Kbd.chromePicker) }
                MotionFPSRow()
                SettingsRow(title: "Ask where to save", subtitle: "Otherwise they go straight to All saves", showsDivider: false) {
                    CVToggle(label: "Ask where to save", isOn: Binding(
                        get: { model.settings.capture.destination == .ask },
                        set: { value in model.updateSettings { $0.capture.destination = value ? .ask : .allSaves } }
                    ))
                }
            }
        }
    }
}

@MainActor
private func changeLibrary(_ model: AppModel) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = "Use this folder"
    panel.message = "Choose the folder for your library. Nothing is moved or deleted."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
        try LibraryStore(root: url).prepare()
        model.chooseLibrary(url)
    } catch {
        model.showError(error.localizedDescription)
    }
}

private struct StorageRow: View {
    @Environment(AppModel.self) private var model
    var showsDivider = true

    var body: some View {
        let limit = model.settings.storageLimitBytes
        SettingsRow(
            title: "Storage",
            subtitle: limit.map { "\(Formatting.bytes(model.diskUsage)) used of \(Formatting.bytes($0)) set aside" } ?? "\(Formatting.bytes(model.diskUsage)) used, no limit",
            showsDivider: showsDivider
        ) {
            TickBar(value: model.storageFraction, tones: model.storageFraction > 0.85 ? .orange : .blue)
        }
    }
}

private struct MotionFPSRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsRow(title: "Record motion at", subtitle: "Higher is smoother, files are bigger") {
            PillPicker(options: [(30, "30 fps"), (60, "60 fps")], selection: Binding(
                get: { model.settings.capture.motionFPS },
                set: { value in model.updateSettings { $0.capture.motionFPS = value } }
            ), label: "Record motion at")
        }
    }
}

// MARK: Library and storage

private struct StorageSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.storageFraction > 0.85, !model.isDismissed("storage-full") {
                Banner(
                    style: .warning,
                    title: "Storage almost full",
                    message: "Your library uses \(Formatting.bytes(model.diskUsage)) of the \(Formatting.bytes(model.settings.storageLimitBytes ?? 0)) you set aside. Raise the limit or clear old saves.",
                    actionTitle: "Raise limit",
                    action: { model.updateSettings { $0.storageLimitGB = nextLimit($0.storageLimitGB) } },
                    onClose: { model.dismiss("storage-full") }
                )
                .padding(.bottom, 24)
            }
            SettingsGroup(title: "Library") {
                SettingsRow(title: "Location", subtitle: model.libraryDisplayName) {
                    Button("Show in Finder") {
                        if let url = model.libraryURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                }
                SettingsRow(
                    title: "Sync with iCloud",
                    subtitle: syncSubtitle,
                    showsDivider: false
                ) {
                    CVToggle(label: "Sync with iCloud", isOn: .constant(isInICloud))
                        .disabled(true)
                        .help("Sync follows where the library lives. Move the folder into iCloud Drive to sync it.")
                }
            }
            SettingsGroup(title: "Storage") {
                SettingsRow(title: "Space used", subtitle: model.settings.storageLimitBytes.map { "\(Formatting.bytes(model.diskUsage)) of \(Formatting.bytes($0))" } ?? Formatting.bytes(model.diskUsage)) {
                    TickBar(value: model.storageFraction, tones: model.storageFraction > 0.85 ? .orange : .green)
                }
                SettingsRow(title: "Limit", subtitle: "Old saves are never deleted for you", showsDivider: false) {
                    PillPicker(options: [(1, "1 GB"), (2, "2 GB"), (5, "5 GB"), (0, "No limit")], selection: Binding(
                        get: { model.settings.storageLimitGB },
                        set: { value in model.updateSettings { $0.storageLimitGB = value } }
                    ), label: "Storage limit")
                }
            }
            SettingsGroup(title: "Backup") {
                SettingsRow(title: "Export the whole library", subtitle: "One .zip with every save, its code and files") {
                    Button { model.exportLibrary() } label: { Label("Export", systemImage: "square.and.arrow.down") }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }
                SettingsRow(title: "Delete all saves", subtitle: "Moves everything to the Trash. You can bring it back from there.", titleColor: Theme.accentRedText, showsDivider: false) {
                    Button("Delete all") { model.dialog = .deleteAll }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                        .disabled(model.snapshot.items.isEmpty)
                }
            }
        }
    }

    private var isInICloud: Bool { model.libraryURL.map(AppPaths.isInICloudDrive) ?? false }

    private var syncSubtitle: String {
        guard isInICloud else { return "Off · the library is not in iCloud Drive" }
        return model.iCloudSyncPaused ? "Paused · sign in to iCloud to sync" : "On · the library is in iCloud Drive"
    }

    private func nextLimit(_ current: Int) -> Int {
        switch current {
        case 1: 2
        case 2: 5
        default: 0
        }
    }
}

// MARK: Capture

private struct CaptureSettingsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup(title: "Chrome extension") {
                SettingsRow(title: "CreativeVault for Chrome", subtitle: extensionSubtitle, showsDivider: false) {
                    if model.extensionConnected {
                        StatusBadge(title: "Connected")
                    } else {
                        Button("Open Chrome") { model.openChrome() }
                            .buttonStyle(PillButtonStyle(kind: .secondary))
                    }
                }
            }
            SettingsGroup(title: "Capture") {
                SettingsRow(title: "Start capturing", subtitle: "On any page in Chrome, or press the key you set in Chrome") { Kbd(keys: Kbd.chromePicker) }
                SettingsRow(title: "Where new saves go", subtitle: "You can always move them later") {
                    PillPicker(options: [(CaptureSettings.Destination.ask, "Ask every time"), (.allSaves, "All saves")], selection: Binding(
                        get: { model.settings.capture.destination },
                        set: { value in model.updateSettings { $0.capture.destination = value } }
                    ), label: "Where new saves go")
                }
                SettingsRow(title: "Hide cookie banners first", subtitle: "Keeps pop ups out of your screenshots", showsDivider: false) {
                    CVToggle(label: "Hide cookie banners first", isOn: Binding(
                        get: { model.settings.capture.hideCookieBanners },
                        set: { value in model.updateSettings { $0.capture.hideCookieBanners = value } }
                    ))
                }
            }
            SettingsGroup(title: "Motion and images") {
                MotionFPSRow()
                SettingsRow(title: "Image format", subtitle: "WebP files are about 30% smaller", showsDivider: false) {
                    PillPicker(options: [(CaptureSettings.ImageFormat.png, "PNG"), (.webp, "WebP")], selection: Binding(
                        get: { model.settings.capture.imageFormat },
                        set: { value in model.updateSettings { $0.capture.imageFormat = value } }
                    ), label: "Image format")
                }
            }
        }
        .onAppear { model.refreshExtensionStatus() }
    }

    private var extensionSubtitle: String {
        guard let status = model.extensionStatus, model.extensionConnected else {
            return "Not connected yet. Add it to Chrome and pin it."
        }
        return "Connected · last seen \(Formatting.spokenAge(status.lastSeen))"
    }
}

// MARK: Copy for AI

private struct CopyForAISettingsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup(title: "Include by default") {
                toggleRow("Code", "HTML, CSS and React when we can read it", \.code)
                toggleRow("Screenshot", "Attached as an image. Image saves attach their original file", \.screenshot)
                toggleRow("Fonts and colours", "Names, weights and hex values", \.fontsAndColours)
                toggleRow("Motion recipe", "Duration, easing and delays", \.motion)
                toggleRow("Source link", "Where it came from", \.sourceLink, divider: false)
            }
            SettingsGroup(title: "Format") {
                SettingsRow(title: "Copy as", subtitle: "Markdown works in every AI chat", showsDivider: false) {
                    PillPicker(options: [(CopyForAISettings.Format.markdown, "Markdown"), (.json, "JSON")], selection: Binding(
                        get: { model.settings.copyForAI.format },
                        set: { value in model.updateSettings { $0.copyForAI.format = value } }
                    ), label: "Copy as")
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "What gets copied")
                Text(previewText)
                    .font(CVFonts.mono(size: 13, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(5)
                    .textSelection(.enabled)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
                    .accessibilityLabel("Example of what gets copied")
            }
        }
    }

    private func toggleRow(_ title: String, _ subtitle: String, _ keyPath: WritableKeyPath<CopyForAISettings, Bool>, divider: Bool = true) -> some View {
        SettingsRow(title: title, subtitle: subtitle, showsDivider: divider) {
            CVToggle(label: title, isOn: Binding(
                get: { model.settings.copyForAI[keyPath: keyPath] },
                set: { value in model.updateSettings { $0.copyForAI[keyPath: keyPath] = value } }
            ))
        }
    }

    /// The real output for the newest section, or the format with blanks while the library is empty.
    private var previewText: String {
        let sample = model.snapshot.items.first { $0.kind == .section } ?? model.snapshot.items.first
        if let sample {
            let text = model.copyForAIText(sample)
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            return lines.count > 14 ? lines.prefix(14).joined(separator: "\n") + "\n…" : text
        }
        let save = Save(id: "format", kind: .section, title: "Title of the save", source: .init(url: "https://…", domain: "…"), space: "…", createdAt: Date(), colours: [.init(hex: "#RRGGBB")], fonts: [.init(family: "Font", weights: [400])])
        return CopyForAI.build(.init(save: save, html: "<section>…</section>", hasScreenshot: true), settings: model.settings.copyForAI)
    }
}

// MARK: AI connections

private struct AIConnectionsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup(title: "Connected apps") {
                ForEach(Array(AIApp.allCases.enumerated()), id: \.element) { index, app in
                    AIAppRow(app: app, showsDivider: index < AIApp.allCases.count - 1)
                }
            }
            SettingsGroup(title: "Permissions") {
                SettingsRow(title: "Let AI add saves", subtitle: "Off means your AI can only read", showsDivider: false) {
                    CVToggle(label: "Let AI add saves", isOn: .constant(false)).disabled(true)
                }
            }
            Banner(style: .info, title: "MCP connections arrive in version 1.1", message: "Until then, Copy for AI gives any AI a save with its code, fonts, colours and screenshot.")
        }
    }
}

struct AIAppRow: View {
    @Environment(AppModel.self) private var model
    let app: AIApp
    var showsDivider = true

    var body: some View {
        SettingsRow(title: app.name, subtitle: app.domain, showsDivider: showsDivider) {
            if app.supportsMCP {
                Button("Connect") { model.dialog = .connectAI(app) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .accessibilityLabel("Connect \(app.name)")
            } else {
                Text("Copy and paste").textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

/// 21 Connect your AI. The MCP server ships in 1.1, so this explains the plan and points to Copy for AI.
struct ConnectAIDialog: View {
    @Environment(AppModel.self) private var model
    let highlighted: AIApp?
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 504) {
            Text("Connect your AI").textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 8)
            Text("Use your library with the AI you already have. Connected apps can search your saves on their own. Any other AI gets a save with Copy for AI.")
                .textStyle(.labelRegular)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            VStack(spacing: 0) {
                ForEach(Array(AIApp.allCases.enumerated()), id: \.element) { index, app in
                    HStack(spacing: 12) {
                        Text(String(app.name.prefix(1)))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.textOnInverse)
                            .frame(width: 32, height: 32)
                            .background(Theme.surfaceInverse, in: RoundedRectangle(cornerRadius: 8))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.name).textStyle(.label).foregroundStyle(Theme.textPrimary)
                            Text(app.domain).textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                        }
                        Spacer()
                        Text(app.supportsMCP ? "In version 1.1" : "Copy and paste")
                            .textStyle(.caption)
                            .fontWeight(.regular)
                            .foregroundStyle(app == highlighted ? Theme.accentBlueText : Theme.textTertiary)
                    }
                    .padding(.vertical, 12)
                    if index < AIApp.allCases.count - 1 { Rectangle().fill(Theme.lineHairline).frame(height: 1) }
                }
            }
            .padding(.horizontal, 16)
            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
            .padding(.bottom, 16)
            Text("The CreativeVault MCP server is read only by default and runs on this Mac. It is not built yet.")
                .textStyle(.caption)
                .fontWeight(.regular)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            HStack {
                Spacer()
                Button("Done") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .focused($focus)
            }
        }
        .onAppear { focus = true }
    }
}
