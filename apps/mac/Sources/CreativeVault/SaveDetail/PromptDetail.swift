import AppKit
import CreativeVaultCore
import SwiftUI
import UniformTypeIdentifiers

/// The text of a prompt or code save, read once off the main thread with what its views need:
/// the part they draw, whether anything was left out, and whether it holds a secret key.
struct LoadedText: Sendable {
    var text: String
    var shown: String
    var cut: Bool
    var totalLines: Int
    var shownLines: Int
    var hasSecret: Bool
    /// Markdown drawn as blocks, for Read.
    var readable: AttributedString?
    /// The text as VoiceOver reads it: each variable as "variable subject".
    var spoken: String

    init(_ text: String, format: TextFormat?) {
        self.text = text
        let prefix = TextFiles.displayPrefix(text)
        let part = String(prefix.shown)
        shown = part
        cut = prefix.cut
        totalLines = prefix.totalLines
        shownLines = TextFiles.lineCount(part)
        hasSecret = SecretText.containsSecret(text)
        readable = format == .markdown ? KindExcerpt.readable(part) : nil
        if let format { spoken = KindExcerpt.spoken(part, format: format) } else { spoken = part }
    }
}

/// A prompt or a skill in the detail (`save-kinds.md` 4.3 and 4.4): the text in a panel, its
/// settings, its results, and Edit.
struct PromptDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var loaded: LoadedText?
    @ViewState private var markdownMode: MarkdownMode = .read
    @ViewState private var draft = ""
    @ViewState private var draftSettings: [DraftSetting] = []
    @ViewState private var draftDefaults: [String: String] = [:]
    @ViewState private var editStarted: Date?
    /// True once the editor holds this save's text, so Done never writes an empty draft.
    @ViewState private var draftReady = false

    enum MarkdownMode { case read, markdown }

    /// One settings row of the editor, with an identity of its own so rows can be removed.
    struct DraftSetting: Identifiable {
        let id = UUID()
        var key: String
        var value: String
    }

    /// Edit is offered up to this much text.
    static let editLimit = 200 * 1024

    private var editing: Bool { model.editingPromptID == item.id }
    private var format: TextFormat { item.save.prompt?.textFormat ?? .text }
    private var isMarkdown: Bool { format == .markdown || item.isSkill }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if editing {
                    editor
                } else if let loaded {
                    panel(loaded)
                    notes(loaded)
                    settings
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 120)
                }
                ResultsRow(item: item)
            }
        }
        .scrollIndicators(.never)
        // ⌘C with no text selected copies the prompt, as Copy prompt does.
        .focusable()
        .focusEffectDisabled()
        .onCopyCommand { copyCommand() }
        .task(id: "\(item.id)#\(item.textURL?.path ?? "")#\(model.searchRevision)") { await load() }
        .onChange(of: editing, initial: true) { _, now in
            if now { startEditing() } else { draftReady = false }
        }
    }

    private func load() async {
        guard let store = model.store else { return }
        let item = self.item
        let format: TextFormat = isMarkdown ? .markdown : .text
        loaded = await Task.detached(priority: .userInitiated) { () -> LoadedText? in
            store.readSaveText(item).map { LoadedText($0, format: format) }
        }.value
        if editing, !draftReady { startEditing() }
    }

    private func copyCommand() -> [NSItemProvider] {
        guard !editing, let text = loaded?.text else { return [] }
        if !item.isSkill, !model.variables(of: item, text: text).isEmpty {
            model.copyPrompt(item)
            return []
        }
        model.show(Toast(style: .success, message: item.isSkill ? "Skill copied" : "Prompt copied"))
        return [NSItemProvider(object: text as NSString)]
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            if isMarkdown, !editing {
                Pill(title: "Read", isSelected: markdownMode == .read, size: .small) { withCVAnimation { markdownMode = .read } }
                Pill(title: "Markdown", isSelected: markdownMode == .markdown, size: .small) { withCVAnimation { markdownMode = .markdown } }
            }
            Spacer()
            if editing {
                Button("Cancel") { withCVAnimation { model.editingPromptID = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                Button("Done", action: done)
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .small))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!draftReady)
            } else if (loaded?.text.utf8.count ?? 0) <= Self.editLimit {
                Button { withCVAnimation { model.editingPromptID = item.id } } label: { AppLabel("Edit", icon: .note) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(loaded == nil)
            } else {
                Button { model.openTextFile(item) } label: { AppLabel("Open Text File", icon: .arrowSquareOut) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
            }
        }
    }

    // MARK: Reading

    @ViewBuilder
    private func panel(_ loaded: LoadedText) -> some View {
        let style: TextStyle = loaded.shown.count > 2000 ? .callout : .body
        VStack(alignment: .leading, spacing: 12) {
            if isMarkdown, markdownMode == .read {
                if let skill = item.save.prompt?.skill {
                    FrontMatterTable(skill: skill)
                }
                Text(loaded.readable ?? AttributedString(loaded.shown))
                    .textStyle(style)
                    .foregroundStyle(Theme.textPrimary)
            } else {
                Text(KindExcerpt.prompt(loaded.shown, format: format, size: style.size))
                    .textStyle(style)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loaded.spoken)
        if loaded.cut {
            HStack(spacing: 12) {
                Text("Showing the first 200 KB. Click Open Text File to see it all.")
                    .textStyle(.caption).foregroundStyle(Theme.textSecondary)
                Button("Open Text File") { model.openTextFile(item) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
            }
        }
    }

    @ViewBuilder
    private func notes(_ loaded: LoadedText) -> some View {
        if loaded.hasSecret {
            Text("This text looks like it holds a secret key. Copy for AI and dragging the card leave it out.")
                .textStyle(.caption).foregroundStyle(Theme.textSecondary)
        }
        if loaded.text.utf8.count > Self.editLimit {
            Text("This prompt is too long to edit here. Click Open Text File to edit it in another app.")
                .textStyle(.caption).foregroundStyle(Theme.textSecondary)
        }
    }

    @ViewBuilder
    private var settings: some View {
        let rows = item.save.prompt?.settings ?? []
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Settings").textStyle(.caption).foregroundStyle(Theme.textSecondary)
                ForEach(Array(rows.enumerated()), id: \.offset) { index, setting in
                    SettingRow(setting: setting, index: index)
                }
            }
        }
    }

    // MARK: Editing

    /// Fills the editor from the save, once its text is read.
    private func startEditing() {
        guard let loaded else { draftReady = false; return }
        draft = loaded.text
        draftSettings = (item.save.prompt?.settings ?? []).map { DraftSetting(key: $0.key, value: $0.value) }
        draftDefaults = Dictionary((item.save.prompt?.variables ?? []).map { (PromptText.key(for: $0.name), $0.defaultValue ?? "") }, uniquingKeysWith: { first, _ in first })
        editStarted = model.store?.textModificationDate(item)
        draftReady = true
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextEditor(text: $draft)
                .font(TextStyle.body.font)
                .scrollContentBackground(.hidden)
                .padding(18)
                .frame(minHeight: 220)
                .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
                .accessibilityLabel("Prompt text")
            VStack(alignment: .leading, spacing: 8) {
                Text("Settings").textStyle(.caption).foregroundStyle(Theme.textSecondary)
                ForEach($draftSettings) { $row in
                    HStack(spacing: 8) {
                        CVTextField(placeholder: "Setting, like seed", text: $row.key)
                        CVTextField(placeholder: "Value", text: $row.value)
                        IconButton(icon: .x, label: "Remove setting", size: 28, bordered: false) {
                            let id = row.id
                            draftSettings.removeAll { $0.id == id }
                        }
                    }
                }
                Button { draftSettings.append(DraftSetting(key: "", value: "")) } label: { AppLabel("Add setting", icon: .plus) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
            }
            let variables = PromptText.variables(in: draft, format: PromptText.formatAfterEdit(current: format, text: draft))
            if !variables.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Variables").textStyle(.caption).foregroundStyle(Theme.textSecondary)
                    ForEach(variables, id: \.key) { variable in
                        HStack(spacing: 8) {
                            Text(variable.name).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary).frame(width: 140, alignment: .leading)
                            CVTextField(placeholder: "Default", text: Binding(
                                get: { draftDefaults[variable.key] ?? "" },
                                set: { draftDefaults[variable.key] = $0 }
                            ))
                        }
                    }
                }
            }
        }
    }

    private func done() {
        guard draftReady else { return }
        let rows = draftSettings.map { Save.PromptInfo.Setting(key: $0.key, value: $0.value) }
        if model.savePromptEdit(item, text: draft, settings: rows, defaults: draftDefaults, expected: editStarted) {
            loaded = LoadedText(draft, format: isMarkdown ? .markdown : .text)
        }
    }
}

/// A skill's name and description, read only: they come from the text.
private struct FrontMatterTable: View {
    let skill: Save.PromptInfo.Skill

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            if let name = skill.name {
                GridRow {
                    Text("Name").textStyle(.caption).foregroundStyle(Theme.textSecondary)
                    Text(name).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                }
            }
            if let description = skill.description {
                GridRow {
                    Text("Description").textStyle(.caption).foregroundStyle(Theme.textSecondary)
                    Text(description).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                }
            }
        }
        .padding(12)
        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.control))
    }
}

/// One setting: the key, then the value, which copies on a click.
private struct SettingRow: View {
    @Environment(AppModel.self) private var model
    let setting: Save.PromptInfo.Setting
    let index: Int
    @FocusState private var focused: Bool

    var body: some View {
        Button { model.copySetting(setting) } label: {
            HStack(spacing: 12) {
                Text(setting.key).textStyle(.caption).foregroundStyle(Theme.textSecondary).frame(minWidth: 100, alignment: .leading)
                Text(setting.value).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                Spacer()
            }
        }
        .buttonStyle(.plain)
        .focused($focused)
        .onChange(of: focused) { _, now in
            if now { model.detailFocus = .setting(index) } else if model.detailFocus == .setting(index) { model.detailFocus = .none }
        }
        .help("Copy the value")
        .accessibilityLabel("\(setting.key), \(setting.value)")
        .accessibilityHint("Copies the value")
    }
}

/// A prompt's results: thumbnails 120 pt high in a row that scrolls sideways. Each takes
/// focus; a click or Space opens Quick Look over them all; images dropped on the row are
/// added; Delete or the menu removes one, with Undo.
struct ResultsRow: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @FocusState private var focus: String?
    @ViewState private var targeted = false

    private var paths: [String] { (item.save.files?.results ?? []).filter(TextFiles.isPicture) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Results").textStyle(.caption).foregroundStyle(Theme.textSecondary)
                Spacer()
                Button { add() } label: { AppLabel("Add results\u{2026}", icon: .plus) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    .disabled(paths.count >= Save.Limits.results)
            }
            if paths.isEmpty {
                Text("No results yet. Drop the images this prompt made here.")
                    .textStyle(.caption).foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 80)
                    .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.control))
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(Array(paths.enumerated()), id: \.element) { index, path in
                            thumbnail(path, index: index)
                        }
                    }
                    .padding(2)
                }
                .scrollIndicators(.never)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.lineFocus, lineWidth: 2).opacity(targeted ? 1 : 0))
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            Task { @MainActor in model.addResults(item, from: await providers.fileURLs()) }
            return true
        }
        .onChange(of: focus) { _, path in
            if let path { model.detailFocus = .result(path) } else if case .result = model.detailFocus { model.detailFocus = .none }
        }
        .onChange(of: model.detailFocusMove) { _, move in
            guard let current = focus, let index = paths.firstIndex(of: current) else { return }
            let next = index + (move.forward ? 1 : -1)
            if paths.indices.contains(next) { focus = paths[next] }
        }
    }

    private func thumbnail(_ path: String, index: Int) -> some View {
        let url = item.fileURL(path)
        let urls = paths.compactMap { item.fileURL($0) }
        return EdgeToEdgeImage(url: url, kind: .image, fills: true)
            .frame(width: 192, height: 120)
            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(focus == path ? Theme.lineFocus : Theme.lineHairline, lineWidth: focus == path ? 2 : 1))
            .contentShape(Rectangle())
            .focusable()
            .focusEffectDisabled()
            .focused($focus, equals: path)
            .onTapGesture { focus = path; model.quickLook(urls, from: url) }
            .onKeyPress(.space) { model.quickLook(urls, from: url); return .handled }
            .contextMenu {
                Button("Quick Look") { model.quickLook(urls, from: url) }
                if let url { Button("Copy Image") { model.copyPicture(url) } }
                Button("Remove Result", role: .destructive) { model.removeResult(item, path: path) }
            }
            .accessibilityLabel("Result \(index + 1) of \(paths.count)")
            .accessibilityAddTraits(.isButton)
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        model.addResults(item, from: panel.urls)
    }
}

extension Array where Element == NSItemProvider {
    /// The file URLs a drop carries.
    func fileURLs() async -> [URL] {
        var urls: [URL] = []
        for provider in self where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
            }
            if let url { urls.append(url) }
        }
        return urls
    }
}
