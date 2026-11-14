import CreativeVaultCore
import SwiftUI

/// 13 to 16: one save, its preview on the left and its inspector on the right.
struct SaveDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    let item: SavedItem
    /// The toolbar, the source strip and the inspector come in just after the picture, so
    /// the eye follows the picture first.
    @ViewState private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar(title: model.pageTitle, onBack: { model.closeDetail() }, titleIsBack: true) {
                // Previous and next save on the page, like Mail.
                HStack(spacing: 4) {
                    IconButton(symbol: "chevron.up", label: "Previous save", size: 28, bordered: false, tint: Theme.textSecondary) {
                        model.showNeighbour(forward: false)
                    }
                    .disabled(model.neighbour(forward: false) == nil)
                    IconButton(symbol: "chevron.down", label: "Next save", size: 28, bordered: false, tint: Theme.textSecondary) {
                        model.showNeighbour(forward: true)
                    }
                    .disabled(model.neighbour(forward: true) == nil)
                }
                if item.isLocal || item.webURL != nil {
                    IconButton(
                        symbol: item.isLocal ? "folder" : "arrow.up.right",
                        label: item.isLocal ? "Reveal in Finder" : "Open \(item.domain) in your browser"
                    ) { model.openSource(item) }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                }
                // Yellow only when starred, so an unstarred save never looks starred.
                IconButton(
                    symbol: item.save.starred ? "star.fill" : "star",
                    label: item.save.starred ? "Unstar" : "Star",
                    tint: item.save.starred ? Theme.accentYellowSolid : Theme.textPrimary
                ) { model.toggleStar(item) }
                .symbolEffect(.bounce, value: reduceMotion ? false : item.save.starred)
                .keyboardShortcut("d", modifiers: .command)
                MoreMenuButton(item: item, floating: false, highlighted: false)
                    .overlay(Circle().strokeBorder(Theme.lineHairline).frame(width: 32, height: 32))
                    .frame(width: 32, height: 32)
            }
            .modifier(Chrome(appeared: appeared))
            HStack(alignment: .top, spacing: 0) {
                main
                    .padding(.leading, 28)
                    .padding(.trailing, 28)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Rectangle()
                    .fill(Theme.lineHairline)
                    .frame(width: 1)
                    .padding(.bottom, 24)
                    .modifier(Chrome(appeared: appeared))
                // The inspector crossfades when moving between saves.
                InspectorView(item: item)
                    .id(item.id)
                    .transition(.opacity)
                    .frame(width: 276)
                    .modifier(Chrome(appeared: appeared))
            }
        }
        .onExitCommand { model.closeDetail() }
        .onDeleteCommand { model.delete(item) }
        .background {
            // Escape closes even when nothing has keyboard focus; dialogs and search keep theirs.
            Button("Close") { model.closeDetail() }
                .keyboardShortcut(.cancelAction)
                .disabled(model.dialog != nil || model.isSearchOpen)
                .opacity(0)
                .accessibilityHidden(true)
            // ← and → step through the page's saves. In a text field (the note, a rename)
            // the arrow still moves the caret.
            Button("Previous save") { step(forward: false) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(model.dialog != nil || model.isSearchOpen)
                .opacity(0)
                .accessibilityHidden(true)
            Button("Next save") { step(forward: true) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(model.dialog != nil || model.isSearchOpen)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .onAppear {
            withAnimation(reduceMotion ? Motion.fade : Motion.spring.delay(0.06)) { appeared = true }
        }
    }

    private func step(forward: Bool) {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
            if forward { text.moveRight(nil) } else { text.moveLeft(nil) }
            return
        }
        model.showNeighbour(forward: forward)
    }

    /// The toolbar, inspector and source strip fade in and slide 12 pt from the trailing
    /// edge just after the picture; under Reduce motion they only fade.
    private struct Chrome: ViewModifier {
        @Environment(\.cvReduceMotion) private var reduceMotion
        let appeared: Bool
        func body(content: Content) -> some View {
            content
                .opacity(appeared ? 1 : 0)
                .offset(x: appeared || reduceMotion ? 0 : 12)
        }
    }

    /// The preview, and under it where it came from. Links, posts, videos and pages show
    /// the page itself as the preview.
    private var main: some View {
        VStack(spacing: 16) {
            if let match = model.duplicateNotice(for: item.id) {
                DuplicateNoticeView(match: match)
                    .cvTransition(.top)
            }
            // Only the picture flies between the card and the detail, as one layer. Moving
            // to the previous or next save slides it 24 pt instead; the flight back to the
            // grid follows once the slide has settled.
            stage
                .geometryGroup()
                .heroGeometry(model.heroID == item.id ? item.id : "detail-\(item.id)")
                .id(item.id)
                .transition(Motion.slide(forward: model.detailForward, reduceMotion))
            SourceStrip(item: item)
                .id(item.id)
                .transition(.opacity)
                .modifier(Chrome(appeared: appeared))
            MoreLikeThis(item: item)
                .id("more-\(item.id)")
                .modifier(Chrome(appeared: appeared))
        }
    }

    @ViewBuilder
    private var stage: some View {
        switch item.kind {
        case .motion:
            MotionDetail(item: item)
        case .font:
            FontDetail(item: item)
        case .colours:
            ColourDetail(item: item)
        case .section, .page:
            SectionDetail(item: item)
        case .link, .post, .video:
            WebsitePanel(item: item)
        default:
            PreviewCard(item: item)
        }
    }
}

/// The big rounded stage that shows the original image of an image save, or else the
/// screenshot, in the middle with the same room on every side (`PreviewStage`). SVG is drawn
/// as an image, never opened as a document, so a script inside it never runs.
struct PreviewCard: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    var body: some View {
        PreviewStage(
            url: item.previewURL,
            label: item.imageURL != nil ? "Image of \(item.title)" : "Picture of \(item.title)",
            growsSmall: item.kind == .icon || item.kind == .image
        ) {
            KindPlaceholder(kind: item.kind, iconSize: 44)
        }
        .background(Theme.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

// MARK: Section

private struct SectionDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var tab: Tab = .preview

    enum Tab { case preview, live, code }

    private var hasCode: Bool { item.htmlURL != nil || item.cssURL != nil }

    /// `--live` opens on the Live tab once, for checking.
    @MainActor private static var launchTabUsed = false
    @MainActor private static func applyLaunchTab(_ model: AppModel, _ tab: Binding<Tab>) {
        guard !launchTabUsed, model.launchLiveWidth != nil else { return }
        launchTabUsed = true
        DispatchQueue.main.async { tab.wrappedValue = .live }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // A page only offers its code when it has some.
            if item.kind == .section || hasCode {
                HStack(spacing: 8) {
                    Pill(title: item.kind == .page ? "Page" : "Preview", isSelected: tab == .preview, size: .small) { withCVAnimation { tab = .preview } }
                    Pill(title: "Live", isSelected: tab == .live, size: .small) { withCVAnimation { tab = .live } }
                        .disabled(item.htmlURL == nil)
                        .help(item.htmlURL == nil ? "This save has no HTML to render" : "The saved code, rendered, at any width")
                    Pill(title: "Code", isSelected: tab == .code, size: .small) { withCVAnimation { tab = .code } }
                        .disabled(!hasCode)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Show")
            }
            let _ = Self.applyLaunchTab(model, $tab)
            switch tab {
            case .preview where item.kind == .page: WebsitePanel(item: item)
            case .preview: PreviewCard(item: item)
            case .live: LiveView(item: item)
            case .code: CodeView(item: item)
            }
        }
    }
}

private struct CodeView: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let html = model.store?.readText(item.htmlURL) {
                    CodeBlock(title: "HTML", fileName: "index.html", code: html)
                }
                if let css = model.store?.readText(item.cssURL) {
                    CodeBlock(title: "CSS", fileName: "styles.css", code: css)
                }
            }
        }
    }
}

struct CodeBlock: View {
    @Environment(AppModel.self) private var model
    let title: String
    let fileName: String
    let code: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).textStyle(.label).foregroundStyle(Theme.textPrimary)
                Text(fileName).font(CVFonts.mono(size: 12)).foregroundStyle(Theme.textTertiary)
                Spacer()
                Button { model.copyText(code, confirmation: "\(title) copied") } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Rectangle().fill(Theme.lineHairline).frame(height: 1)
            ScrollView(.horizontal) {
                Text(code)
                    .font(CVFonts.mono(size: 13, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .lineSpacing(3)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
    }
}

// MARK: Motion

private struct MotionDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    var body: some View {
        if let url = item.videoURL {
            MotionPlayer(url: url, item: item)
        } else {
            PreviewCard(item: item)
        }
    }
}

// MARK: Fonts

private struct FontDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    private var fonts: [Save.FontInfo] { item.save.fonts ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Formatting.plural(fonts.count, "font")) on \(item.domain)")
                            .textStyle(.headline)
                            .foregroundStyle(Theme.textPrimary)
                        Text("Hover a font to copy its CSS or download it")
                            .textStyle(.callout).fontWeight(.regular)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                }
                .padding(.bottom, 8)
                if !model.isDismissed("fonts-licence") {
                    Banner(
                        style: .warning,
                        title: "Fonts have licences",
                        message: "Check the licence before you use \(fonts.prefix(2).map(\.family).joined(separator: " or ")) in your own projects.",
                        actionTitle: "Read licence",
                        action: { model.openSource(item) },
                        onClose: { model.dismiss("fonts-licence") }
                    )
                }
                if fonts.isEmpty {
                    PreviewCard(item: item).frame(height: 360)
                }
                ForEach(fonts, id: \.family) { font in
                    FontRow(item: item, font: font)
                }
            }
            .padding(.top, 4)
        }
    }
}

private struct FontRow: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    let font: Save.FontInfo
    @ViewState private var hovering = false
    @FocusState private var focused: Bool

    private var files: [URL] {
        let all = item.save.fonts ?? []
        return item.fontURLs.filter { FontExporter.family(forFile: $0.lastPathComponent, among: all) == font.family }
    }

    private var detail: String {
        let weights = (font.weights ?? []).map(String.init).joined(separator: ", ")
        return [font.usage, weights.isEmpty ? nil : weights].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 16) {
            Text("Aa")
                .font(SavedFonts.font(files: files, family: font.family, size: 26))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 56, height: 56)
                .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.control))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(font.family).textStyle(.callout).foregroundStyle(Theme.textPrimary)
                if !detail.isEmpty {
                    Text(detail).textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                }
            }
            Spacer()
            // Actions stay in the keyboard order; they show on hover or when focused.
            ZStack(alignment: .trailing) {
                Text(files.isEmpty ? "No files" : Formatting.plural(files.count, "file"))
                    .textStyle(.caption).fontWeight(.regular)
                    .foregroundStyle(Theme.textTertiary)
                    .opacity(hovering || focused ? 0 : 1)
                HStack(spacing: 8) {
                    Button { model.copyText(FontExporter.cssSnippet(font), confirmation: "CSS for \(font.family) copied") } label: {
                        Label("Copy CSS", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    .focused($focused)
                    Button { download() } label: { Label("Download", systemImage: "arrow.down.to.line") }
                        .buttonStyle(PillButtonStyle(kind: .primary, size: .small))
                        .disabled(files.isEmpty)
                        .help(files.isEmpty ? "This site didn\u{2019}t allow its font files to be saved. You can still copy the CSS." : "Save the font files")
                }
                .opacity(hovering || focused ? 1 : 0)
            }
        }
        .padding(12)
        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(hovering ? Theme.lineStrong : Theme.lineHairline))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(font.family), \(detail)")
    }

    private func download() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save here"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        // Only what was really copied is reported. A file of the same name is never replaced.
        var copied = 0
        var failed: [String] = []
        for file in files {
            do {
                try FileManager.default.copyItem(at: file, to: folder.appendingPathComponent(file.lastPathComponent))
                copied += 1
            } catch {
                failed.append(file.lastPathComponent)
            }
        }
        if copied > 0 { model.show(Toast(style: .success, message: "Saved \(Formatting.plural(copied, "file"))")) }
        if !failed.isEmpty {
            model.showError("Couldn\u{2019}t save \(failed.joined(separator: ", ")). A file with that name may already be there, so pick another folder.")
        }
    }
}

// MARK: Colours

private struct ColourDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem

    private var colours: [Save.Colour] { item.save.colours ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Formatting.plural(colours.count, "colour")) on \(item.domain)")
                            .textStyle(.headline).foregroundStyle(Theme.textPrimary)
                        Text("Hover a colour to copy it, Option click to find saves with it")
                            .textStyle(.callout).fontWeight(.regular).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                }
                if colours.isEmpty {
                    PreviewCard(item: item).frame(height: 360)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 16) {
                        ForEach(Array(colours.enumerated()), id: \.offset) { _, colour in
                            Swatch(colour: colour)
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
    }
}

private struct Swatch: View {
    @Environment(AppModel.self) private var model
    let colour: Save.Colour
    @ViewState private var hovering = false
    @FocusState private var focused: Bool

    private var fill: Color {
        guard let (r, g, b) = HexColour.components(colour.hex) else { return Theme.surfaceCard }
        return Color(.sRGB, red: r, green: g, blue: b)
    }

    var body: some View {
        Button {
            if NSEvent.modifierFlags.contains(.option) {
                model.findColour(colour.hex)
            } else {
                model.copyText(colour.hex.uppercased(), confirmation: "\(colour.hex.uppercased()) copied")
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                    .fill(fill)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
                    .overlay {
                        if hovering || focused {
                            Label("Copy", systemImage: "doc.on.doc")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Theme.surfacePage, in: Capsule())
                                .floatShadow()
                        }
                    }
                // The name and hex always show, so a palette can be read at a glance.
                VStack(alignment: .leading, spacing: 2) {
                    if let name = colour.name {
                        Text(name).textStyle(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                    Text(colour.hex.uppercased()).font(CVFonts.mono(size: 12)).foregroundStyle(Theme.textPrimary)
                }
                .padding(.horizontal, 2)
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.panel))
        }
        .buttonStyle(.plain)
        .focused($focused)
        .onHover { hovering = $0 }
        .help("Click to copy, Option click to find saves with this colour")
        .accessibilityLabel("\(colour.name ?? "Colour") \(colour.hex.uppercased())\(colour.role.map { ", \($0)" } ?? "")")
        .accessibilityHint("Copies the hex value")
        .accessibilityAction(named: "Find saves with this colour") { model.findColour(colour.hex) }
    }
}
