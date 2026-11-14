import CreativeVaultCore
import SwiftUI

/// The 7 step setup flow. Black and white only.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var step: Step = .welcome
    @ViewState private var forward = true
    @ViewState private var libraryChoice: LibraryChoice = .iCloud
    @ViewState private var customFolder: URL?
    @ViewState private var spaceName = "Inspiration"
    @ViewState private var extensionSeen = false
    @ViewState private var error: String?

    enum Step: Int, CaseIterable { case welcome, library, space, chrome, ai, firstSave, done }
    enum LibraryChoice { case iCloud, custom }

    private var libraryURL: URL {
        libraryChoice == .custom ? (customFolder ?? AppPaths.defaultLibrary) : AppPaths.defaultLibrary
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                stepView
                    .id(step)
                    .transition(transition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if step != .welcome && step != .done {
                bottomBar
            }
        }
        .background(Theme.surfacePage)
        .ignoresSafeArea()
        .onAppear {
            if let suggested = model.suggestedLibrary {
                customFolder = suggested
                libraryChoice = .custom
            }
            model.refreshExtensionStatus()
            extensionSeen = model.extensionConnected
        }
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: forward ? 40 : -40)),
            removal: .opacity.combined(with: .offset(x: forward ? -40 : 40))
        )
    }

    @ViewBuilder
    private var stepView: some View {
        switch step {
        case .welcome: welcome
        case .library: libraryStep
        case .space: spaceStep
        case .chrome: chromeStep
        case .ai: aiStep
        case .firstSave: firstSaveStep
        case .done: doneStep
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 0) {
            AppIconView(size: 72, mono: true).padding(.bottom, 26)
            Text("Welcome to CreativeVault")
                .textStyle(.title)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 16)
            Text("Save any part of any website, with its code and its motion. Setup takes about two minutes.")
                .textStyle(.body)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(width: 400)
                .padding(.bottom, 20)
            Button("Get started") { go(to: .library) }
                .buttonStyle(PillButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .padding(.bottom, 18)
            Text("Free for your first \(Licence.freeSaves) saves")
                .textStyle(.caption)
                .fontWeight(.regular)
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var libraryStep: some View {
        StepPage(title: "Where should your library live?", subtitle: "Everything is kept in a normal folder on your Mac. Pick one.") {
            VStack(alignment: .leading, spacing: 20) {
                OptionCard(
                    symbol: "cloud",
                    title: "iCloud Drive › CreativeVault",
                    subtitle: "Recommended. It syncs to your other Macs.",
                    selected: libraryChoice == .iCloud
                ) { libraryChoice = .iCloud }
                OptionCard(
                    symbol: "folder",
                    title: customFolder.map(AppPaths.displayName(for:)) ?? "Choose another folder…",
                    subtitle: customFolder == nil ? "Documents, Dropbox or an external drive." : "Click to pick a different folder.",
                    selected: libraryChoice == .custom
                ) { chooseFolder() }
                Text("You can move it later in Settings.")
                    .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                if let error {
                    Text(error).textStyle(.caption).foregroundStyle(Theme.textPrimary)
                }
            }
        }
    }

    private var spaceStep: some View {
        StepPage(title: "Name your first space", subtitle: "Spaces are folders for your saves. Make one now, add more later.") {
            SpaceNameField(name: $spaceName, onSubmit: next)
        }
    }

    private var chromeStep: some View {
        StepPage(title: "Add the Chrome extension", subtitle: "This is how you save things from websites.") {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    NumberedLine(number: 1) { Text("Click Add to Chrome, then Add extension") }
                    NumberedLine(number: 2) {
                        HStack(spacing: 10) {
                            Text("Pin CreativeVault to the toolbar")
                            Image(systemName: "puzzlepiece.extension").accessibilityHidden(true)
                        }
                    }
                    NumberedLine(number: 3) {
                        HStack(spacing: 10) {
                            Text("On any page, press")
                            Kbd(keys: Kbd.chromePicker)
                            Text("or the key you set in Chrome").foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
                Button {
                    model.openChrome(url: URL(string: "https://chromewebstore.google.com/search/CreativeVault"))
                } label: {
                    Label("Add to Chrome", systemImage: "puzzlepiece.extension")
                }
                .buttonStyle(PillButtonStyle(kind: .primary))
                if let helperError = model.chromeHelperError {
                    // The extension can never connect while this lasts, so no waiting line.
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13))
                            .accessibilityHidden(true)
                        Text(helperError)
                            .textStyle(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Theme.accentRedText)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Error: \(helperError)")
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: extensionSeen ? "checkmark.circle" : "circle.dashed")
                            .font(.system(size: 14))
                            .accessibilityHidden(true)
                        Text(extensionSeen ? "The extension is connected" : "Waiting for the extension…")
                            .textStyle(.caption).fontWeight(.regular)
                    }
                    .foregroundStyle(extensionSeen ? Theme.textPrimary : Theme.textTertiary)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task {
            model.installChromeHelper()
            // The host writes extension.json when the extension pings it.
            while !Task.isCancelled && !extensionSeen {
                try? await Task.sleep(for: .seconds(2))
                model.refreshExtensionStatus()
                if model.extensionConnected { withCVAnimation { extensionSeen = true } }
            }
        }
    }

    private var aiStep: some View {
        StepPage(title: "Connect your AI (optional)", subtitle: "Let your AI read your saves while you build. You can change this later.") {
            VStack(alignment: .leading, spacing: 20) {
                VStack(spacing: 0) {
                    ForEach(Array([AIApp.claude, .chatgpt, .gemini, .cursor].enumerated()), id: \.element) { index, app in
                        HStack(spacing: 12) {
                            Text(String(app.name.prefix(1)))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.textOnInverse)
                                .frame(width: 26, height: 26)
                                .background(Theme.surfaceInverse, in: RoundedRectangle(cornerRadius: 7))
                                .accessibilityHidden(true)
                            Text(app.name).textStyle(.callout).foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Button("Connect") { model.dialog = .connectAI(app) }
                                .buttonStyle(PillButtonStyle(kind: .secondary))
                                .accessibilityLabel("Connect \(app.name)")
                        }
                        .padding(.vertical, 10)
                        if index < 3 { Rectangle().fill(Theme.lineHairline).frame(height: 1) }
                    }
                }
                .padding(.horizontal, 16)
                .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Theme.lineStrong))
                Text("Using Grok, Perplexity or another AI? Use Copy for AI on any save.")
                    .textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
            }
        }
        .overlay {
            if let dialog = model.dialog {
                ZStack {
                    Shadows.dim.ignoresSafeArea().onTapGesture { model.dialog = nil }
                    DialogView(dialog: dialog)
                }
            }
        }
    }

    private var firstSaveStep: some View {
        StepPage(title: "Save your first reference", subtitle: "Open any website in Chrome and try it now.") {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 14) {
                    HowTile(number: 1, label: "Press \(Kbd.chromePicker)") {
                        Kbd(keys: Kbd.chromePicker, large: true)
                    }
                    HowTile(number: 2, label: "Click a part of the page") {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Theme.textPrimary, lineWidth: 2)
                            .frame(width: 62, height: 40)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "cursorarrow").font(.system(size: 16)).offset(x: -6, y: -2)
                            }
                    }
                    HowTile(number: 3, label: "Find it in your library") {
                        VStack(alignment: .leading, spacing: 5) {
                            RoundedRectangle(cornerRadius: 5).fill(Theme.lineStrong).frame(width: 56, height: 26)
                            RoundedRectangle(cornerRadius: 2).fill(Theme.textPrimary).frame(width: 36, height: 4)
                        }
                        .padding(6)
                        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                Button { model.openChrome() } label: { Label("Open Chrome", systemImage: "arrow.up.right.square") }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
            }
        }
    }

    private var doneStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.textPrimary)
                .padding(.bottom, 20)
                .accessibilityHidden(true)
            Text("You\u{2019}re all set")
                .textStyle(.title)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 16)
            Text("Here is what we set up. Change any of it in Settings.")
                .textStyle(.body)
                .foregroundStyle(Theme.textSecondary)
                .padding(.bottom, 18)
            VStack(spacing: 0) {
                SummaryRow(label: "Library", value: AppPaths.displayName(for: libraryURL))
                SummaryRow(label: "First space", value: spaceName.trimmingCharacters(in: .whitespaces).isEmpty ? "None yet" : spaceName)
                SummaryRow(label: "Chrome extension", value: extensionSeen ? "Added" : "Not yet")
                SummaryRow(label: "AI", value: "Copy for AI", divider: false)
            }
            .padding(.horizontal, 16)
            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
            .padding(.bottom, 18)
            if let error {
                Text(error).textStyle(.caption).foregroundStyle(Theme.textPrimary).padding(.bottom, 10)
            }
            Button("Open my library", action: finish)
                .buttonStyle(PillButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
        }
        .frame(width: 520, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 40)
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.lineHairline).frame(height: 1)
            HStack(spacing: 10) {
                ProgressDots(current: step.rawValue, total: 6)
                Spacer()
                Button("Back") { go(to: Step(rawValue: step.rawValue - 1) ?? .welcome, forward: false) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                if step == .chrome || step == .ai {
                    Button("Skip for now", action: next)
                        .buttonStyle(PillButtonStyle(kind: .quiet))
                }
                Button("Continue", action: next)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(step == .space && spaceName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 24)
            .frame(height: 72)
        }
    }

    // MARK: Actions

    private func next() {
        error = nil
        if step == .library {
            do {
                try LibraryStore(root: libraryURL).prepare()
            } catch {
                self.error = "We can\u{2019}t use this folder: \(error.localizedDescription)"
                return
            }
        }
        go(to: Step(rawValue: step.rawValue + 1) ?? .done)
    }

    private func go(to target: Step, forward: Bool = true) {
        self.forward = forward
        withCVAnimation(reduceMotion) { step = target }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use this folder"
        panel.message = "Choose where your library lives"
        if panel.runModal() == .OK, let url = panel.url {
            customFolder = url
            libraryChoice = .custom
        } else if customFolder != nil {
            libraryChoice = .custom
        }
    }

    private func finish() {
        do {
            try model.completeSetup(library: libraryURL, firstSpace: spaceName)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: Pieces

private struct StepPage<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .textStyle(.title)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 20)
            Text(subtitle)
                .textStyle(.body)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 20)
            content
            Spacer(minLength: 0)
        }
        .frame(width: 520, alignment: .leading)
        .padding(.top, 76)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct OptionCard: View {
    let symbol: String
    let title: String
    let subtitle: String
    let selected: Bool
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.callout).foregroundStyle(Theme.textPrimary).lineLimit(1).truncationMode(.middle)
                    Text(subtitle).textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                ZStack {
                    Circle().strokeBorder(selected ? Theme.textPrimary : Theme.lineStrong, lineWidth: selected ? 6 : 1.5)
                }
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 18)
            .frame(height: 72)
            .background(hovering && !selected ? Theme.surfaceRaised : Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(selected ? Theme.textPrimary : Theme.lineStrong, lineWidth: selected ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.panel))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(title). \(subtitle)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

private struct SpaceNameField: View {
    @Binding var name: String
    let onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Space name").textStyle(.label).foregroundStyle(Theme.textSecondary)
            CVTextField(placeholder: "Space name", text: $name, large: true, focused: focused)
                .focused($focused)
                .onSubmit(onSubmit)
            HStack(spacing: 8) {
                Text("Ideas:").textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                ForEach(["Inspiration", "Brand", "Clients", "Motion"], id: \.self) { idea in
                    Pill(title: idea, isSelected: name == idea, size: .small) { name = idea }
                }
            }
            .padding(.top, 12)
        }
        .onAppear { focused = true }
    }
}

private struct NumberedLine<Content: View>: View {
    let number: Int
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: String(number))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(Theme.textPrimary, lineWidth: 1.5))
                .accessibilityHidden(true)
            content
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number)")
    }
}

private struct HowTile<Picture: View>: View {
    let number: Int
    let label: String
    @ViewBuilder var picture: Picture

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            picture
                .frame(width: 160, height: 96)
                .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
                .accessibilityHidden(true)
            HStack(alignment: .top, spacing: 6) {
                Text(verbatim: "\(number).").foregroundStyle(Theme.textTertiary)
                Text(label).foregroundStyle(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 14, weight: .medium))
        }
        .frame(width: 164, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct SummaryRow: View {
    let label: String
    let value: String
    var divider = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textPrimary).accessibilityHidden(true)
                Text(label).textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(value).textStyle(.label).foregroundStyle(Theme.textPrimary).lineLimit(1).truncationMode(.middle)
            }
            .padding(.vertical, 11)
            if divider { Rectangle().fill(Theme.lineHairline).frame(height: 1) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Step dots: the current step is an 18 px bar.
private struct ProgressDots: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...total, id: \.self) { index in
                Capsule()
                    .fill(index <= current ? Theme.textPrimary : Theme.lineStrong)
                    .frame(width: index == current ? 18 : 6, height: 6)
            }
            Text("Step \(current) of \(total)")
                .textStyle(.caption)
                .fontWeight(.regular)
                .foregroundStyle(Theme.textSecondary)
                .padding(.leading, 6)
        }
        .cvAnimation(value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current) of \(total)")
    }
}
