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
                SettingsRow(title: "Start capturing", subtitle: "On any page in \(model.browserName), or press the key you set there", showsDivider: false) { Kbd(keys: Kbd.chromePicker) }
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

/// The library's size and the free space on its disk. The library has no limit of its own.
private struct StorageRow: View {
    @Environment(AppModel.self) private var model
    var title = "Storage"
    var showsDivider = true

    var body: some View {
        SettingsRow(title: title, subtitle: model.storageSummary, showsDivider: showsDivider) {
            if let space = model.librarySpace {
                DiskBar(space: space, libraryBytes: model.diskUsage)
            }
        }
    }
}

// MARK: Library and storage

private struct StorageSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let space = model.librarySpace, model.diskAlmostFull, !model.isDismissed("disk-almost-full") {
                Banner(
                    style: .info,
                    title: "\(space.isInternal ? "Your Mac" : space.volumeName) is almost out of space",
                    message: "\(Formatting.bytes(space.free)) free. Saves stop when the disk is full.",
                    actionTitle: "Open Storage settings",
                    action: { model.openStorageSettings() },
                    onClose: { model.dismiss("disk-almost-full") }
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
                StorageRow(title: "Space used", showsDivider: false)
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
                        Button("Open \(model.browserName)") { model.openChrome() }
                            .buttonStyle(PillButtonStyle(kind: .secondary))
                    }
                }
            }
            SettingsGroup(title: "Capture") {
                SettingsRow(title: "Start capturing", subtitle: "On any page in \(model.browserName), or press the key you set there", showsDivider: false) { Kbd(keys: Kbd.chromePicker) }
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
                toggleRow("Code", "The HTML and CSS of the saved part", \.code)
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

/// Nothing to set yet: one quiet line about 1.1, and no buttons that do nothing.
private struct AIConnectionsPage: View {
    var body: some View {
        Text("Connections to Claude, ChatGPT, Gemini and Cursor are coming in 1.1. Until then, Copy for AI gives any AI a save with its code, fonts, colours and screenshot.")
            .textStyle(.callout).fontWeight(.regular)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.top, 4)
    }
}
