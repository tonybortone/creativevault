import AppKit
import AVKit
import CreativeVaultCore
import SwiftUI

/// Right column of a save: title, source, type, recipe, note, exports and Copy for AI.
struct InspectorView: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var title = ""
    @ViewState private var note = ""
    @ViewState private var titleHovering = false
    /// A prompt with variables: Copy prompt opens the dialog that fills them.
    @ViewState private var hasVariables = false
    @FocusState private var focus: Field?

    enum Field { case title, note }

    private var colours: [String] {
        _ = model.searchRevision
        return model.searchIndex.colours(of: item.id, limit: 6)
    }

    private var fonts: [DerivedFont] {
        _ = model.searchRevision
        return Array(model.searchIndex.fonts(of: item.id).prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // The title can be renamed in place: a soft card behind it on hover says so.
                    TextField("Title", text: $title, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 20, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(Theme.textPrimary)
                        .focused($focus, equals: .title)
                        .onSubmit { model.rename(item, to: title) }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                .fill(Theme.surfaceCard)
                                .opacity(titleHovering || focus == .title ? 1 : 0)
                        )
                        .padding(.horizontal, -6)
                        .onHover { titleHovering = $0 }
                        .animation(Motion.fade, value: titleHovering)
                        .help("Rename")
                        .accessibilityLabel("Title")

                    InspectorField(label: "Source") {
                        Button { model.openSource(item) } label: {
                            HStack(spacing: 8) {
                                Favicon(url: item.faviconURL, domain: item.domain, size: 20)
                                Text(item.domain).font(.system(size: 15, weight: .medium))
                                AppIconImage(.arrowUpRight, size: 14)
                            }
                            .foregroundStyle(Theme.accentBlueText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open \(item.domain)")
                    }

                    InspectorField(label: "Type") {
                        KindTag(kind: item.kind, title: item.kind == .board ? "Board \u{00B7} \(item.save.board?.items.count ?? 0)" : item.kindName)
                    }
                    if item.kind == .prompt { PromptInspectorRows(item: item) }
                    if item.kind == .code { CodeInspectorRows(item: item) }

                    if item.kind != .colours, !colours.isEmpty {
                        InspectorField(label: "Colours") {
                            HStack(spacing: 8) {
                                ForEach(colours, id: \.self) { hex in
                                    FindableSwatch(hex: hex)
                                }
                            }
                        }
                    }

                    if item.kind != .font, !fonts.isEmpty {
                        InspectorField(label: "Fonts") {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(fonts, id: \.key) { font in
                                    Button { model.showResults(.text(font.family)) } label: {
                                        HStack(spacing: 8) {
                                            Text(font.family).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
                                            if !font.weights.isEmpty {
                                                Text(font.weights.map(String.init).joined(separator: ", "))
                                                    .font(.system(size: 12, weight: .medium))
                                                    .monospacedDigit()
                                                    .foregroundStyle(Theme.textTertiary)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .help("Find saves set in \(font.family)")
                                }
                            }
                        }
                    }

                    if let motion = item.save.motion {
                        RecipeView(motion: motion)
                    }

                    InspectorField(label: "Space") {
                        // A menu that moves the save, to any space or one of its folders.
                        Menu {
                            ForEach(model.snapshot.spaces) { space in
                                if space.folders.isEmpty {
                                    Button(space.name) { model.move([item], to: space) }
                                        .disabled(space.folder == item.spaceFolder && item.subfolder == nil)
                                } else {
                                    Menu(space.name) {
                                        Button(space.name) { model.move([item], to: space) }
                                            .disabled(space.folder == item.spaceFolder && item.subfolder == nil)
                                        Divider()
                                        ForEach(space.folders) { folder in
                                            Button(folder.displayName) { model.move([item], to: space, folder: folder.name) }
                                                .disabled(space.folder == item.spaceFolder && item.subfolder == folder.name)
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                SpaceFolderIcon(colour: model.space(item.spaceFolder)?.colour ?? .neutral, size: 16)
                                Text([model.space(item.spaceFolder)?.name ?? item.spaceFolder, item.subfolder.map { SpaceFolder(name: $0, saveCount: 0).displayName }].compactMap { $0 }.joined(separator: " \u{203A} "))
                                    .textStyle(.labelRegular)
                                    .foregroundStyle(Theme.textPrimary)
                                AppIconImage(.caretUpDown, size: 11)
                                    .foregroundStyle(Theme.textTertiary)
                            }
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Move this save to another space or folder")
                        .accessibilityLabel("Space, \(model.space(item.spaceFolder)?.name ?? item.spaceFolder). Moves the save")
                    }

                    InspectorField(label: "Saved") {
                        Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .textStyle(.labelRegular)
                            .foregroundStyle(Theme.textPrimary)
                    }

                    if let box = item.save.box, let width = box.width, let height = box.height {
                        InspectorField(label: "Size on the page") {
                            Text(verbatim: "\(Int(width)) × \(Int(height))")
                                .font(CVFonts.mono(size: 13))
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }

                    InspectorField(label: item.kind == .board ? "Notes" : "Note") {
                        TextField("Add a note", text: $note, axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2...6)
                            .padding(12)
                            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(focus == .note ? Theme.lineFocus : .clear, lineWidth: 2))
                            .focused($focus, equals: .note)
                            .onSubmit { model.setNote(item, note) }
                            .accessibilityLabel("Note")
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)

            VStack(spacing: 8) {
                if item.kind == .colours, !(item.save.colours ?? []).isEmpty {
                    Menu {
                        Section("Export \(Formatting.plural(item.save.colours?.count ?? 0, "colour")) as") {
                            ForEach(ColourExport.allCases) { format in
                                Button("\(format.title)  \(format.fileExtension.map { ".\($0)" } ?? "Copy")") { model.export(format, item: item) }
                            }
                        }
                    } label: {
                        AppLabel("Export all colours", icon: .downloadSimple)
                            .frame(maxWidth: .infinity)
                    }
                    .menuStyle(.button)
                    .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
                    .menuIndicator(.hidden)
                }
                if item.imageURL != nil {
                    Button { model.exportImage(item) } label: { AppLabel("Export image", icon: .downloadSimple) }
                        .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
                        .help("Save the original image, as the page served it")
                }
                if item.kind == .font {
                    Button { model.exportFonts(item) } label: { AppLabel("Export all fonts", icon: .downloadSimple) }
                        .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
                }
                if !item.fontURLs.isEmpty {
                    Button { model.showFontFiles(item) } label: { AppLabel("Show font files in Finder", icon: .folderSimple) }
                        .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
                }
                if item.kind == .prompt || item.kind == .code {
                    // Copy prompt (with an ellipsis when a dialog asks for the variables) or Copy
                    // code first; Copy for AI second.
                    Button { model.copyPrimary(item) } label: {
                        AppLabel(AppModel.primaryCopyTitle(item) + (hasVariables ? "\u{2026}" : ""), icon: .copy)
                    }
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .large, fullWidth: true))
                    Button { model.copyForAI(item, inline: true) } label: {
                        CopyForAILabel(copied: model.copiedID == item.id)
                    }
                    .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .help("Copy for AI (⇧⌘C)")
                } else {
                    Button { model.copyForAI(item, inline: true) } label: {
                        CopyForAILabel(copied: model.copiedID == item.id)
                    }
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .large, fullWidth: true))
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .help("Copy for AI (⇧⌘C)")
                }
            }
            .padding(.bottom, 24)
        }
        .padding(.horizontal, 24)
        .onAppear(perform: load)
        .onChange(of: item) { load() }
        // A board just made opens with its title focused and selected, ready to type over.
        .task(id: item.id) {
            guard model.renameOnOpenID == item.id else { return }
            model.renameOnOpenID = nil
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            focus = .title
            try? await Task.sleep(for: .milliseconds(50))
            (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectAll(nil)
        }
        .task(id: "\(item.id)#\(model.searchRevision)") {
            guard item.kind == .prompt, !item.isSkill, let store = model.store else { hasVariables = false; return }
            let item = self.item
            hasVariables = await Task.detached(priority: .utility) { () -> Bool in
                guard let text = store.readSaveText(item) else { return false }
                return !PromptText.variables(in: text, format: item.save.prompt?.textFormat ?? .text).isEmpty
            }.value
        }
        .onChange(of: focus) { old, _ in
            if old == .title, title != item.title { model.rename(item, to: title) }
            if old == .note, note != (item.save.note ?? "") { model.setNote(item, note) }
        }
    }

    private func load() {
        title = item.title
        note = item.save.note ?? ""
    }
}

struct InspectorField<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).textStyle(.caption).foregroundStyle(Theme.textSecondary)
            content
        }
        .accessibilityElement(children: .contain)
    }
}

/// Duration, easing and delays read from a CSS transition or animation.
private struct RecipeView: View {
    let motion: Save.Motion

    private var rows: [(String, String)] {
        var rows: [(String, String)] = []
        if let duration = motion.duration { rows.append(("Duration", "\(Int(duration)) ms")) }
        if let easing = motion.easing { rows.append(("Easing", easing)) }
        if let delay = motion.delay { rows.append(("Delay", delay)) }
        if let trigger = motion.trigger { rows.append(("Trigger", trigger)) }
        if let properties = motion.properties, !properties.isEmpty { rows.append(("Properties", properties.joined(separator: ", "))) }
        return rows
    }

    var body: some View {
        if !rows.isEmpty {
            InspectorField(label: "Motion recipe") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rows, id: \.0) { name, value in
                        HStack(alignment: .firstTextBaseline) {
                            Text(name).textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                                .frame(width: 70, alignment: .leading)
                            Text(value).font(CVFonts.mono(size: 12)).foregroundStyle(Theme.textPrimary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}

// MARK: Motion player

/// 13 Save / Animation: the recorded motion with a pause button, a purple scrubber and the time.
struct MotionPlayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let url: URL
    let item: SavedItem
    @ViewState private var player = AVPlayer()
    @ViewState private var playing = false
    @ViewState private var current: Double = 0
    @ViewState private var duration: Double = 0
    @ViewState private var observer: Any?
    @ViewState private var loopObserver: NSObjectProtocol?

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Theme.surfaceCard
                PlayerLayerView(player: player)
                    .aspectRatio(16.0 / 10.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                    .shadow(color: Shadows.floatColor, radius: 18, y: 10)
                    .padding(36)
                    .accessibilityLabel("Recording of \(item.title)")
                if !playing {
                    Button(action: toggle) {
                        AppIconImage(.playFill, size: 35)
                            .foregroundStyle(Theme.markBlack)
                            .frame(width: 76, height: 76)
                            .background(Theme.markWhite.opacity(0.92), in: Circle())
                            .floatShadow()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(alignment: .topTrailing) {
                IconButton(icon: .arrowSquareOut, label: "Open on \(item.domain)", floating: true) { model.openSource(item) }
                    .padding(16)
            }

            HStack(spacing: 16) {
                Button(action: toggle) {
                    AppIconImage(playing ? .pauseFill : .playFill, size: 15)
                        .foregroundStyle(Theme.textOnInverse)
                        .frame(width: 32, height: 32)
                        .background(Theme.surfaceInverse, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityLabel(playing ? "Pause" : "Play")
                Slider(value: Binding(get: { current }, set: { seek($0) }), in: 0...max(duration, 0.1))
                    .tint(Theme.accentPurpleSolid)
                    .controlSize(.small)
                    .accessibilityLabel("Position")
                    .accessibilityValue("\(Formatting.seconds(current)) of \(Formatting.seconds(duration)) seconds")
                Text("\(Formatting.seconds(current)) / \(Formatting.seconds(duration)) s")
                    .font(CVFonts.mono(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 92, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
        .task(id: url) { await load() }
        .onDisappear(perform: tearDown)
    }

    private func load() async {
        tearDown()
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: item)
        player.isMuted = true
        if let time = try? await asset.load(.duration) { duration = time.seconds.isFinite ? time.seconds : 0 }
        guard !Task.isCancelled else { return }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { time in
            MainActor.assumeIsolated { current = time.seconds }
        }
        loopObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { _ in
            MainActor.assumeIsolated {
                player.seek(to: .zero)
                if playing { player.play() }
            }
        }
        // Reduce motion: never start a recording on its own.
        if !reduceMotion {
            player.play()
            playing = true
        }
    }

    private func toggle() {
        if playing { player.pause() } else { player.play() }
        playing.toggle()
    }

    private func seek(_ seconds: Double) {
        current = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func tearDown() {
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        observer = nil
        loopObserver = nil
        playing = false
    }
}

private struct PlayerLayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        nsView.player = player
    }
}

/// A prompt's Tool and Format rows, and a skill's name and description (read only: they
/// come from the text).
private struct PromptInspectorRows: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    var body: some View {
        InspectorField(label: "Tool") {
            Menu {
                ForEach(PromptTool.allCases.filter { $0 != .other }, id: \.self) { tool in
                    Button(tool.displayName) { model.setPromptTool(item, tool: tool) }
                }
                Button("Other\u{2026}") { withCVAnimation { model.dialog = .otherTool(item) } }
                Divider()
                Button("None") { model.setPromptTool(item, tool: nil) }
            } label: {
                InspectorMenuLabel(text: PromptTool.name(of: item.save.prompt) ?? "None")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Tool, \(PromptTool.name(of: item.save.prompt) ?? "none")")
        }
        InspectorField(label: "Format") {
            Menu {
                Button("Plain text") { model.setPromptFormat(item, to: .text) }
                Button("Markdown") { model.setPromptFormat(item, to: .markdown) }
            } label: {
                InspectorMenuLabel(text: item.save.prompt?.textFormat == .markdown ? "Markdown" : "Plain text")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Format, \(item.save.prompt?.textFormat == .markdown ? "Markdown" : "Plain text")")
        }
        if let skill = item.save.prompt?.skill {
            if let name = skill.name {
                InspectorField(label: "Name") { Text(name).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary) }
            }
            if let description = skill.description {
                InspectorField(label: "Description") {
                    Text(description).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// A code save's Language row, and where the language came from.
private struct CodeInspectorRows: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    private var language: String { item.save.code?.language ?? CodeLanguage.plainText }

    private var origin: String? {
        switch item.save.code?.languageFrom {
        case "detected": "Detected from the code"
        case "page": "From the page"
        case "file": "From the file name"
        default: nil
        }
    }

    var body: some View {
        InspectorField(label: "Language") {
            VStack(alignment: .leading, spacing: 4) {
                Menu {
                    ForEach(CodeLanguage.all, id: \.id) { entry in
                        Button(entry.name) { model.setCodeLanguage(item, to: entry.id) }
                    }
                } label: {
                    InspectorMenuLabel(text: CodeLanguage.languageName(language))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Language, \(CodeLanguage.languageName(language))")
                if let origin {
                    Text(origin).textStyle(.caption).foregroundStyle(Theme.textTertiary)
                }
            }
        }
    }
}

/// The label of a menu row in the inspector: the value and an up and down caret.
private struct InspectorMenuLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Text(text).textStyle(.labelRegular).foregroundStyle(Theme.textPrimary)
            AppIconImage(.caretUpDown, size: 11).foregroundStyle(Theme.textTertiary)
        }
    }
}
