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
                        case .capture:
                            VStack(alignment: .leading, spacing: 0) {
                                CaptureSettingsPage()
                                CopyForAISettingsPage()
                            }
                        case .about: AboutSettings()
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
                AppIconImage(page.icon, size: 16)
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
                SettingsRow(title: "Open at login", subtitle: "Start CreativeVault when you log in to this Mac", showsDivider: false) {
                    CVToggle(label: "Open at login", isOn: Binding(
                        get: { model.opensAtLogin },
                        set: { model.setOpensAtLogin($0) }
                    ))
                }
            }
            if !model.isDismissed("privacy") {
                Banner(style: .info, title: "Only you have your saves.", message: "They stay in your library folder. No account, no analytics.", onClose: { model.dismiss("privacy") })
            }
        }
    }
}

// MARK: About

/// The version, the licence, the copyright and where the code lives (`OpenSource`).
private struct AboutSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup(title: "CreativeVault") {
                SettingsRow(title: "Version", subtitle: AppVersion.current) { EmptyView() }
                SettingsRow(title: "Licence", subtitle: OpenSource.notice) {
                    Button("Read the licence") { openLicence() }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }
                SettingsRow(title: "Source code", subtitle: "Read it, change it and share it on GitHub") {
                    Button { NSWorkspace.shared.open(OpenSource.sourceURL) } label: { AppLabel("Open on GitHub", icon: .arrowSquareOut) }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }
                SettingsRow(title: OpenSource.copyright, subtitle: "Built by \(OpenSource.authorHandle)", showsDivider: false) {
                    Button(OpenSource.authorHandle) { NSWorkspace.shared.open(OpenSource.authorURL) }
                        .buttonStyle(LinkButtonStyle())
                        .help("Opens \(OpenSource.authorURL.absoluteString)")
                }
            }
        }
    }

    /// The copy inside the app when the build has one, else the licence on the web.
    private func openLicence() {
        NSWorkspace.shared.open(OpenSource.bundledLicence() ?? OpenSource.licenceURL)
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
        model.showError("Couldn\u{2019}t use that folder. Your library is unchanged. Pick a folder you can save to.")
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
                    HStack(spacing: 8) {
                        Button("Show in Finder") {
                            if let url = model.libraryURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                        Button("Change…") { changeLibrary(model) }
                            .buttonStyle(PillButtonStyle(kind: .secondary))
                    }
                }
                // Sync follows where the library lives, so it is a status, not a switch.
                SettingsRow(title: "Sync", subtitle: model.syncSubtitle, showsDivider: synced) {
                    EmptyView()
                }
                if synced {
                    SettingsRow(title: "On this Mac", subtitle: model.downloadedSummary, showsDivider: false) {
                        EmptyView()
                    }
                }
            }
            SettingsGroup(title: "Using more than one Mac") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(moreThanOneMac, id: \.self) { line in
                        Text(line)
                            .textStyle(.caption).fontWeight(.regular)
                            .foregroundStyle(line == moreThanOneMac.first ? Theme.textSecondary : Theme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.vertical, 12)
            }
            SettingsGroup(title: "Storage") {
                StorageRow(title: "Space used", showsDivider: model.libraryLocation.kind == .iCloudDrive)
                if model.libraryLocation.kind == .iCloudDrive {
                    SettingsRow(title: "iCloud storage", subtitle: "See how much room your iCloud plan has left in System Settings", showsDivider: false) {
                        Button("Open iCloud settings") { model.openICloudSettings() }
                            .buttonStyle(PillButtonStyle(kind: .secondary))
                    }
                }
            }
            SettingsGroup(title: "Backup") {
                SettingsRow(title: "Export the whole library", subtitle: "One .zip with every save, its code and files") {
                    Button { model.exportLibrary() } label: { AppLabel("Export", icon: .downloadSimple) }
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

    private var synced: Bool { model.libraryLocation.isSynced }

    /// How to use the library on another Mac, then, for a synced library, how to keep every save
    /// here and where search lives.
    private var moreThanOneMac: [String] {
        var lines = ["To use CreativeVault on another Mac, keep this library in iCloud Drive or Dropbox. Install CreativeVault there and choose the same folder in setup."]
        switch model.libraryLocation.kind {
        case .iCloudDrive:
            if ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)) {
                lines.append("To keep every save on this Mac, Control click the CreativeVault folder in the Finder and choose Keep Downloaded.")
            } else {
                lines.append("To download every save now, Control click the CreativeVault folder in the Finder and choose Download Now.")
            }
        case .dropbox:
            lines.append("To keep every save on this Mac, Control click the CreativeVault folder in the Finder and choose Make available offline.")
        default: break
        }
        if synced { lines.append("Each Mac keeps its own search index, so nothing extra syncs.") }
        return lines
    }
}

// MARK: Capture

private struct CaptureSettingsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup(title: "Chrome extension") {
                let connection = model.extensionConnection
                SettingsRow(title: "CreativeVault for Chrome", subtitle: extensionSubtitle(connection), showsDivider: false) {
                    HStack(spacing: 8) {
                        // Green only when Chrome talked to the app in the last 24 hours.
                        if let badge = connection.badge(now: Date()) {
                            StatusBadge(title: badge, tones: connection.isConnected ? .green : .neutral)
                                .fixedSize()
                        }
                        // Always there: the way back to setup's Chrome step, the extension
                        // folder, then the extensions page.
                        Button(connection.setUpTitle(browser: model.browserName)) {
                            if model.setUpChrome() {
                                model.show(Toast(style: .info, message: "Paste the copied address in \(model.browserName), then drag the \(BundledExtension.folderName) folder onto that page."))
                            }
                        }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                        .fixedSize()
                    }
                }
                if let help = connection.help(browser: model.browserName, extensionsPage: model.extensionsPage) {
                    Text(help)
                        .textStyle(.caption).fontWeight(.regular)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 12)
                }
            }
            SettingsGroup(title: "Capture") {
                SettingsRow(title: "Start capturing", subtitle: "Press \(model.pickerShortcut) on any page in \(model.browserName). You can change it in \(model.browserName)\u{2019}s shortcut settings.", showsDivider: false) { Kbd(keys: model.pickerShortcut) }
            }
        }
        .onAppear { model.refreshExtensionStatus() }
    }

    private func extensionSubtitle(_ connection: ExtensionConnection) -> String {
        switch connection {
        case .notSeen: "Not connected yet. Open \(model.browserName) once."
        case .connected(let lastSeen): "Last seen \(Formatting.spokenAge(lastSeen))"
        case .quiet: "Hasn\u{2019}t reached the app in the last day"
        }
    }
}

// MARK: Copy for AI

private struct CopyForAISettingsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Motion recipe is gone: only animations carry their timing, and an animation's code
            // always includes it. `CopyForAISettings.motion` stays so older settings still read.
            SettingsGroup(title: "Include by default") {
                toggleRow("Code", "The HTML and CSS of sections, pages and icons. Code saves always include their code", \.code)
                toggleRow("Screenshot", "Pictures of parts, pages, posts and links, prompt results, board sheets and an animation's code. Images and animation videos always attach their own file", \.screenshot)
                toggleRow("Fonts and colours", "Names, weights and hex values", \.fontsAndColours)
                toggleRow("Source link", "Where it came from. Links, posts, videos, images and animation videos always include theirs", \.sourceLink, divider: false)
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
                Text("Animations copy what you pick: their video and its link, or their code and timing. Links, posts, videos and images copy their title, link and picture. A space or a folder copies as one PDF with all its saves.")
                    .textStyle(.caption).fontWeight(.regular)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Connections to Claude, ChatGPT, Gemini and Cursor come in a later version.")
                    .textStyle(.caption).fontWeight(.regular)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.top, 4)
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

    /// The real output for the newest section or page, or the format with blanks when there is
    /// none. Animations and links copy their content instead, which the line under it says.
    private var previewText: String {
        if let sample = model.snapshot.items.first(where: { $0.kind == .section || $0.kind == .page }) {
            let text = model.copyForAIText(sample)
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            return lines.count > 14 ? lines.prefix(14).joined(separator: "\n") + "\n…" : text
        }
        let save = Save(id: "format", kind: .section, title: "Title of the save", source: .init(url: "https://…", domain: "…"), space: "…", createdAt: Date(), colours: [.init(hex: "#RRGGBB")], fonts: [.init(family: "Font", weights: [400])])
        return CopyForAI.build(.init(save: save, html: "<section>…</section>", hasScreenshot: true), settings: model.settings.copyForAI)
    }
}
