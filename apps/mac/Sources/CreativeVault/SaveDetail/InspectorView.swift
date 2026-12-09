import AppKit
import AVKit
import CreativeVaultCore
import SwiftUI

/// Right column of a save. On top the title, and under it one grey line with where it came
/// from and its kind. Then one soft card per group, each under a small grey title: what the
/// kind adds (a prompt's tool, a code save's language), Look (colours and fonts), the motion
/// recipe, Details (space, date, size) and the note. The copy and export buttons stay at the
/// bottom under a hairline, whatever the scroll.
struct InspectorView: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var title = ""
    @ViewState private var note = ""
    @ViewState private var titleHovering = false
    @ViewState private var sourceHovering = false
    /// A prompt with variables: Copy prompt opens the dialog that fills them.
    @ViewState private var hasVariables = false
    @FocusState private var focus: Field?

    enum Field { case title, note }

    /// A colours save shows its colours in the picture, a fonts save its fonts, so the card
    /// leaves those out.
    private var colours: [String] {
        _ = model.searchRevision
        return item.kind == .colours ? [] : model.searchIndex.colours(of: item.id, limit: 6)
    }

    private var fonts: [DerivedFont] {
        _ = model.searchRevision
        return item.kind == .font ? [] : Array(model.searchIndex.fonts(of: item.id).prefix(3))
    }

    /// "Section", "Skill", or "Board · 6 pictures".
    private var kindLine: String {
        item.kind == .board ? "Board \u{00B7} \(Formatting.plural(item.save.board?.items.count ?? 0, "picture"))" : item.kindName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: InspectorMetrics.groupGap) {
                    header
                    if item.kind == .prompt { PromptInspectorGroup(item: item) }
                    if item.kind == .code { CodeInspectorGroup(item: item) }
                    if !colours.isEmpty || !fonts.isEmpty { look }
                    if let motion = item.save.motion { RecipeGroup(motion: motion) }
                    details
                    noteGroup
                }
                .padding(.top, 4)
                .padding(.bottom, InspectorMetrics.groupGap)
                .padding(.horizontal, InspectorMetrics.gutter)
            }
            .scrollIndicators(.never)
            actions
        }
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

    // MARK: Header

    /// The title, renamed in place, and one grey line: the site, which opens the source, then
    /// the kind. A long site name gives way in the middle; the kind is always whole.
    private var header: some View {
        // 4 pt here plus the 4 pt of room around the title make the 8 pt of the design.
        VStack(alignment: .leading, spacing: 4) {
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

            HStack(spacing: 6) {
                Button { model.openSource(item) } label: {
                    HStack(spacing: 6) {
                        Favicon(url: item.faviconURL, domain: item.domain, size: 16)
                        Text(item.domain)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        AppIconImage(.arrowUpRight, size: 12)
                    }
                    .foregroundStyle(sourceHovering ? Theme.textPrimary : Theme.textSecondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { sourceHovering = $0 }
                .animation(Motion.fade, value: sourceHovering)
                .help(item.isLocal ? "Show in Finder" : "Open \(item.domain) in your browser")
                .accessibilityLabel("Open \(item.domain)")
                Text(verbatim: "\u{00B7} \(kindLine)")
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityLabel("Type: \(kindLine)")
            }
            .font(.system(size: 13))
        }
    }

    // MARK: Groups

    /// Colours first, then the fonts, in one card.
    private var look: some View {
        InspectorGroup("Look") {
            if !colours.isEmpty {
                HStack(spacing: 8) {
                    ForEach(colours, id: \.self) { hex in
                        FindableSwatch(hex: hex)
                    }
                }
                .padding(InspectorMetrics.inset)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Colours")
            }
            if !fonts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(fonts, id: \.key) { font in
                        FontRow(font: font)
                    }
                }
                .padding(InspectorMetrics.inset)
                .overlay(alignment: .top) { if !colours.isEmpty { InspectorDivider() } }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Fonts")
            }
        }
    }

    /// Where the save lives, when it was saved and how big it was on the page.
    private var details: some View {
        let space = model.space(item.spaceFolder)
        let spaceName = space?.name ?? item.spaceFolder
        let saved = item.createdAt.formatted(date: .abbreviated, time: .shortened)
        return InspectorGroup("Details") {
            InspectorRow("Space", divider: false) {
                moveMenu(named: spaceName) {
                    SpaceFolderIcon(colour: space?.colour ?? .neutral, size: 16)
                    Text(spaceName)
                }
                .accessibilityLabel("Space, \(spaceName). Moves the save")
            }
            if let folder = item.subfolder.map({ SpaceFolder(name: $0, saveCount: 0).displayName }) {
                InspectorRow("Folder") {
                    moveMenu(named: folder) { Text(folder) }
                        .accessibilityLabel("Folder, \(folder). Moves the save")
                }
            }
            // A 12 hour clock makes the date too long for one line ("Nov 18, 2026 at 2:04 PM"):
            // then the date and the time take a line each, never an ellipsis.
            InspectorRow("Saved") {
                ViewThatFits(in: .horizontal) {
                    Text(saved).inspectorValue()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(item.createdAt.formatted(date: .abbreviated, time: .omitted)).inspectorValue()
                        Text(item.createdAt.formatted(date: .omitted, time: .shortened)).inspectorValue()
                    }
                }
            }
            .help(saved)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Saved \(saved)")
            if let box = item.save.box, let width = box.width, let height = box.height {
                InspectorRow("Size") {
                    Text(verbatim: "\(Int(width)) × \(Int(height))")
                        .inspectorValue()
                        .monospacedDigit()
                }
                .help("Size on the page")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Size on the page, \(Int(width)) by \(Int(height))")
            }
        }
    }

    /// The menu that moves the save, to any space or one of its folders. Both the Space row
    /// and the Folder row open it. A long name takes a second line, and the tooltip starts
    /// with the name, whole.
    private func moveMenu<Label: View>(named name: String, @ViewBuilder label: () -> Label) -> some View {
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
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                label()
                AppIconImage(.caretUpDown, size: 11)
                    .foregroundStyle(Theme.textTertiary)
            }
            .inspectorValue(lines: 2)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("\(name). Move this save to another space or folder")
    }

    private var noteGroup: some View {
        InspectorGroup(item.kind == .board ? "Notes" : "Note") {
            TextField("Add a note", text: $note, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2...6)
                .padding(InspectorMetrics.inset)
                .overlay(
                    RoundedRectangle(cornerRadius: InspectorMetrics.radius, style: .continuous)
                        .strokeBorder(focus == .note ? Theme.lineFocus : .clear, lineWidth: 2)
                )
                .focused($focus, equals: .note)
                .onSubmit { model.setNote(item, note) }
                .accessibilityLabel("Note")
        }
    }

    // MARK: Buttons

    /// Export and copy, always in view: a hairline keeps the scrolling cards apart from them.
    private var actions: some View {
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
            let offer = DesignExport.offer(for: item)
            if offer.contains(.figma) {
                // Editable layers for design apps, the same as in the menus and the Edit menu.
                Menu {
                    Button("Copy for Figma") { model.copyForFigma(item) }
                    if offer.contains(.webflow) { Button("Copy for Webflow") { model.copyForWebflow(item) } }
                } label: {
                    AppLabel("Copy as layers", icon: .stack)
                        .frame(maxWidth: .infinity)
                }
                .menuStyle(.button)
                .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
                .menuIndicator(.hidden)
                .help("Editable layers to paste into Figma or Webflow (Copy for Figma ⌃⌘C). Dragging the card into Figma gives the same layers once they are made. Hold Option before you start dragging to get the save folder.")
            }
            if !MotionShare.options(for: item).isEmpty {
                // An animation shares its recording or its code, one button each.
                MotionShareButtons(item: item)
            } else if item.kind == .prompt || item.kind == .code {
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
        .padding(.horizontal, InspectorMetrics.gutter)
        .padding(.top, 16)
        .padding(.bottom, 24)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.lineHairline).frame(height: 1)
        }
    }

    private func load() {
        title = item.title
        note = item.save.note ?? ""
    }
}

// MARK: Parts

/// The inspector's spacing: more room between groups than inside one.
enum InspectorMetrics {
    /// Room on each side of the panel's content.
    static let gutter: CGFloat = 24
    /// Between the header and a group, and between two groups.
    static let groupGap: CGFloat = 20
    /// From a group's title to its card.
    static let titleGap: CGFloat = 8
    /// Inside a card, on every side.
    static let inset: CGFloat = 12
    /// A card's corner radius.
    static let radius: CGFloat = 12
    /// The least height of a row in a card.
    static let rowHeight: CGFloat = 40
}

/// One group of the inspector: a small grey title, then a soft card that holds its rows. A
/// footnote, when there is one, sits under the card.
struct InspectorGroup<Content: View>: View {
    let title: String
    var footnote: String?
    @ViewBuilder var content: Content

    init(_ title: String, footnote: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footnote = footnote
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.titleGap) {
            Text(title)
                .textStyle(.micro)
                .foregroundStyle(Theme.textTertiary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: InspectorMetrics.radius, style: .continuous))
            if let footnote {
                Text(footnote)
                    .textStyle(.micro)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// A fact in a card: its name on the left in grey, its value on the right. Every row but a
/// card's first draws a hairline above itself.
struct InspectorRow<Value: View>: View {
    let label: String
    var divider = true
    @ViewBuilder var value: Value

    init(_ label: String, divider: Bool = true, @ViewBuilder value: () -> Value) {
        self.label = label
        self.divider = divider
        self.value = value()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize()
            value
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, InspectorMetrics.inset)
        .padding(.vertical, 10)
        .frame(minHeight: InspectorMetrics.rowHeight)
        .overlay(alignment: .top) { if divider { InspectorDivider() } }
        .accessibilityElement(children: .contain)
    }
}

/// The hairline between two rows of a card, inset like the rows.
struct InspectorDivider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.lineHairline)
            .frame(height: 1)
            .padding(.horizontal, InspectorMetrics.inset)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The look of a value in a card row: 14 pt, the primary text colour, one line. A name
    /// someone typed (a space, a folder, a tool) gets two lines, right aligned, so it is
    /// not cut where one line is too short.
    func inspectorValue(lines: Int = 1) -> some View {
        textStyle(.labelRegular)
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(lines)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: lines > 1)
    }
}

/// A font the save uses: the family on the left, its weights on the right. A click finds the
/// saves set in it. When the two do not fit on one line, the family takes the whole row, on
/// as many lines as it needs, and the weights go under it. More than four weights are counted
/// ("9 weights"), with the full list in the tooltip and for VoiceOver.
private struct FontRow: View {
    @Environment(AppModel.self) private var model
    let font: DerivedFont

    private var allWeights: String { font.weights.map(String.init).joined(separator: ", ") }
    private var shownWeights: String { font.weights.count > 4 ? Formatting.plural(font.weights.count, "weight") : allWeights }

    private var family: some View {
        Text(font.family)
            .textStyle(.labelRegular)
            .foregroundStyle(Theme.textPrimary)
    }

    @ViewBuilder
    private var weights: some View {
        if !font.weights.isEmpty {
            Text(shownWeights)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
                .fixedSize()
        }
    }

    var body: some View {
        Button { model.showResults(.text(font.family)) } label: {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    family.lineLimit(1).fixedSize()
                    Spacer(minLength: 0)
                    weights
                }
                VStack(alignment: .leading, spacing: 2) {
                    family
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    weights
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(font.weights.count > 4 ? "\(font.family) in \(allWeights). Click to find saves set in it" : "Find saves set in \(font.family)")
        .accessibilityLabel(font.weights.isEmpty ? font.family : "\(font.family), \(allWeights)")
        .accessibilityHint("Finds saves set in \(font.family)")
    }
}

/// Duration, easing and delays read from a CSS transition or animation (`MotionTiming`). A
/// short value sits beside its label; a list or a long value goes under it, one item per line,
/// so nothing breaks in the middle of a word or runs out of the card.
private struct RecipeGroup: View {
    let motion: Save.Motion

    var body: some View {
        let rows = MotionTiming.rows(motion)
        if !rows.isEmpty {
            InspectorGroup("Motion recipe") {
                ForEach(Array(rows.enumerated()), id: \.element.label) { index, row in
                    if row.isInline {
                        InspectorRow(row.label, divider: index > 0) {
                            value(row.inlineText)
                                .multilineTextAlignment(.trailing)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(row.label)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textTertiary)
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(row.values.enumerated()), id: \.offset) { _, item in
                                    value(item)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, InspectorMetrics.inset)
                        .padding(.vertical, 10)
                        .overlay(alignment: .top) { if index > 0 { InspectorDivider() } }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .font(CVFonts.mono(size: 12))
            .foregroundStyle(Theme.textPrimary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Motion player

/// 13 Save / Animation: the recording, whole and at its own shape in the middle of the stage
/// (`MotionStage`), never boxed in black bars, then a pause button, a purple scrubber and the
/// time. The stage takes the room the detail leaves, so the recording and its controls fit the
/// window at any size.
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
    /// A frame of the recording (`MotionPosters`), shown until it first plays: the video's
    /// very first frame may be blank.
    @ViewState private var poster: NSImage?
    @ViewState private var started = false
    /// The video's own size in pixels, once its track is read.
    @ViewState private var videoPixels: CGSize?

    var body: some View {
        VStack(spacing: 16) {
            stage
            controls
        }
        .task(id: url) { await load() }
        .onDisappear(perform: tearDown)
    }

    private var stage: some View {
        GeometryReader { proxy in
            let size = MotionStage.videoSize(pixels: videoPixels ?? MotionStage.expectedPixels(box: item.save.box), in: proxy.size)
            ZStack {
                Theme.surfaceCard
                PlayerLayerView(player: player)
                    .overlay {
                        if !started, let poster {
                            Image(nsImage: poster).resizable().aspectRatio(contentMode: .fill)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                    .shadow(color: Shadows.floatColor, radius: 18, y: 10)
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
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(maxWidth: .infinity, minHeight: MotionStage.minHeight, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(alignment: .topTrailing) {
            IconButton(icon: .arrowSquareOut, label: "Open on \(item.domain)", floating: true) { model.openSource(item) }
                .padding(16)
        }
    }

    private var controls: some View {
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
            // As wide as the longest time it will show, so a long recording never cuts it
            // short and the slider never jumps while it plays.
            ZStack(alignment: .trailing) {
                Text(time(duration)).hidden()
                Text(time(current))
            }
            .font(CVFonts.mono(size: 13))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize()
            .accessibilityHidden(true)
        }
    }

    /// "1.3 / 3.0 s".
    private func time(_ seconds: Double) -> String {
        "\(Formatting.seconds(seconds)) / \(Formatting.seconds(duration)) s"
    }

    private func load() async {
        tearDown()
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: item)
        player.isMuted = true
        if let time = try? await asset.load(.duration) { duration = time.seconds.isFinite ? time.seconds : 0 }
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let (natural, transform) = try? await track.load(.naturalSize, .preferredTransform) {
            let turned = CGRect(origin: .zero, size: natural).applying(transform)
            if turned.width != 0, turned.height != 0 { videoPixels = CGSize(width: abs(turned.width), height: abs(turned.height)) }
        }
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
            started = true
        }
        if let file = await MotionPosters.shared.make(for: self.item), !Task.isCancelled {
            poster = await ImageCache.shared.load(file).value
        }
    }

    private func toggle() {
        if playing { player.pause() } else { player.play() }
        playing.toggle()
        started = true
    }

    private func seek(_ seconds: Double) {
        started = true
        current = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func tearDown() {
        started = false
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
        // The frame has the video's own shape, so filling it crops nothing but a rounding
        // pixel, and no black edge shows.
        view.videoGravity = .resizeAspectFill
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        nsView.player = player
    }
}

/// A prompt's Tool and Format rows, and a skill's name and description (read only: they
/// come from the text).
private struct PromptInspectorGroup: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    var body: some View {
        InspectorGroup(item.isSkill ? "Skill" : "Prompt") {
            InspectorRow("Tool", divider: false) {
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
                .help(PromptTool.name(of: item.save.prompt) ?? "No tool")
                .accessibilityLabel("Tool, \(PromptTool.name(of: item.save.prompt) ?? "none")")
            }
            InspectorRow("Format") {
                Menu {
                    Button("Plain text") { model.setPromptFormat(item, to: .text) }
                    Button("Markdown") { model.setPromptFormat(item, to: .markdown) }
                } label: {
                    InspectorMenuLabel(text: item.save.prompt?.textFormat == .markdown ? "Markdown" : "Plain text")
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityLabel("Format, \(item.save.prompt?.textFormat == .markdown ? "Markdown" : "Plain text")")
            }
            if let skill = item.save.prompt?.skill {
                if let name = skill.name {
                    InspectorRow("Name") {
                        Text(name)
                            .inspectorValue(lines: 2)
                            .truncationMode(.middle)
                            .help(name)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let description = skill.description {
                    // Prose, so it takes the card's whole width under its own name.
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Description")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textTertiary)
                        Text(description)
                            .textStyle(.labelRegular)
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(InspectorMetrics.inset)
                    .overlay(alignment: .top) { InspectorDivider() }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// A code save's Language row, and under the card where the language came from.
private struct CodeInspectorGroup: View {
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
        InspectorGroup("Code", footnote: origin) {
            InspectorRow("Language", divider: false) {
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
                .accessibilityLabel("Language, \(CodeLanguage.languageName(language))")
            }
        }
    }
}

/// The label of a menu row in the inspector: the value and an up and down caret. A long value
/// (a tool someone named) takes a second line.
private struct InspectorMenuLabel: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(text)
            AppIconImage(.caretUpDown, size: 11).foregroundStyle(Theme.textTertiary)
        }
        .inspectorValue(lines: 2)
        .contentShape(Rectangle())
    }
}
