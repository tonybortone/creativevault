import CreativeVaultCore
import SwiftUI

/// Setup in three screens, black and white: the library, the Chrome extension, a first save.
/// The library and a first space ("Inspiration") are made on the first screen, so the first
/// save from Chrome arrives live on the last one.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var step: Step = .library
    @ViewState private var forward = true
    @ViewState private var customFolder: URL?
    @ViewState private var extensionSeen = false
    @ViewState private var error: String?
    /// Saves in the library when the last screen opened; one more means the first save came in.
    @ViewState private var baseline: Set<String>?
    @ViewState private var arrived: SavedItem?

    enum Step: Int, CaseIterable { case library = 1, chrome, firstSave }

    private var libraryURL: URL { customFolder ?? AppPaths.defaultLibrary }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                stepView
                    .id(step)
                    .transition(transition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if step != .library {
                bottomBar
            }
        }
        .background(Theme.surfacePage)
        .ignoresSafeArea()
        .onAppear {
            if let suggested = model.suggestedLibrary { customFolder = suggested }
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
        case .library: libraryStep
        case .chrome: chromeStep
        case .firstSave: firstSaveStep
        }
    }

    // MARK: 1. Library

    private var libraryStep: some View {
        VStack(spacing: 0) {
            AppIconView(size: 72, mono: true).padding(.bottom, 26)
            Text("Welcome to CreativeVault")
                .textStyle(.title)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 16)
            (Text("Your library lives in ") + Text(AppPaths.shortDisplayName(for: libraryURL)).foregroundColor(Theme.textPrimary))
                .textStyle(.body)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(width: 440)
                .help(libraryURL.standardizedFileURL.path)
                .accessibilityLabel("Your library lives in \(AppPaths.displayName(for: libraryURL))")
                .padding(.bottom, 22)
            Button("Get started", action: start)
                .buttonStyle(PillButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .padding(.bottom, 14)
            Button("Choose another folder", action: chooseFolder)
                .buttonStyle(.plain)
                .textStyle(.caption)
                .foregroundStyle(Theme.textSecondary)
                .underline()
            if let error {
                Text(error)
                    .textStyle(.caption)
                    .foregroundStyle(Theme.accentRedText)
                    .multilineTextAlignment(.center)
                    .frame(width: 440)
                    .padding(.top, 14)
            }
            if !BuildInfo.isOwnerBuild {
                Text("Free for your first \(Licence.freeSaves) saves")
                    .textStyle(.caption)
                    .fontWeight(.regular)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.top, 28)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 2. Chrome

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
                        if extensionSeen {
                            Image(systemName: "checkmark.circle").font(.system(size: 14)).accessibilityHidden(true)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        Text(extensionSeen ? "The extension is connected" : "Waiting for the extension\u{2026}")
                            .textStyle(.caption).fontWeight(.regular)
                    }
                    .foregroundStyle(extensionSeen ? Theme.textPrimary : Theme.textTertiary)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task {
            model.installChromeHelper()
            // The host writes extension.json when the extension pings it. Move on by itself.
            while !Task.isCancelled && !extensionSeen {
                try? await Task.sleep(for: .seconds(1))
                model.refreshExtensionStatus()
                if model.extensionConnected { withCVAnimation { extensionSeen = true } }
            }
            guard !Task.isCancelled, extensionSeen else { return }
            try? await Task.sleep(for: .seconds(1.2))
            if step == .chrome { go(to: .firstSave) }
        }
    }

    // MARK: 3. First save

    private var firstSaveStep: some View {
        StepPage(title: arrived == nil ? "Try your first save" : "Your first save is in", subtitle: "") {
            VStack(alignment: .leading, spacing: 22) {
                if let item = arrived {
                    FirstSaveCard(item: item)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    HStack(spacing: 10) {
                        Text("Open any website and press")
                        Kbd(keys: Kbd.chromePicker, large: true)
                    }
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityElement(children: .combine)
                    Text("Then click any part of the page. It appears here, with its preview.")
                        .textStyle(.body)
                        .foregroundStyle(Theme.textSecondary)
                    Button { model.openChrome() } label: { Label("Open Chrome", systemImage: "arrow.up.right.square") }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for your first save\u{2026}").textStyle(.caption).fontWeight(.regular)
                    }
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .onAppear { baseline = Set(model.snapshot.items.map(\.id)) }
        .onChange(of: model.snapshot.items.map(\.id)) { _, ids in
            guard arrived == nil, let baseline, let newID = ids.first(where: { !baseline.contains($0) }),
                  let item = model.item(id: newID) else { return }
            withCVAnimation(reduceMotion) { arrived = item }
            AccessibilityNotification.Announcement("Your first save is in: \(item.title)").post()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                model.finishSetup()
            }
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.lineHairline).frame(height: 1)
            HStack(spacing: 10) {
                ProgressDots(current: step.rawValue, total: Step.allCases.count)
                Spacer()
                Button("Back") { go(to: Step(rawValue: step.rawValue - 1) ?? .library, forward: false) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                if step == .chrome {
                    Button("Skip for now") { go(to: .firstSave) }
                        .buttonStyle(PillButtonStyle(kind: .quiet))
                    if extensionSeen {
                        Button("Continue") { go(to: .firstSave) }
                            .buttonStyle(PillButtonStyle(kind: .primary))
                            .keyboardShortcut(.defaultAction)
                    }
                } else {
                    Button("Open my library") { model.finishSetup() }
                        .buttonStyle(PillButtonStyle(kind: arrived == nil ? .quiet : .primary))
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 72)
        }
    }

    // MARK: Actions

    private func start() {
        error = nil
        do {
            try model.beginSetup(library: libraryURL)
            go(to: .chrome)
        } catch {
            self.error = "We can\u{2019}t use this folder: \(error.localizedDescription)"
        }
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
        }
    }
}

/// The first save as it arrived, in the same card the library uses.
private struct FirstSaveCard: View {
    let item: SavedItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                SaveArtboard(item: item)
                HStack(spacing: 8) {
                    KindChip(kind: item.kind)
                    Spacer(minLength: 8)
                    SourceLabel(item: item)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 11)
            }
            .frame(width: 340, height: 255)
            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Theme.lineHairline))
            Text(item.title)
                .textStyle(.label)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .frame(width: 340, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your first save: \(item.title), \(item.kind.displayName) from \(item.domain)")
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
            if !subtitle.isEmpty {
                Text(subtitle)
                    .textStyle(.body)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 20)
            }
            content
            Spacer(minLength: 0)
        }
        .frame(width: 520, alignment: .leading)
        .padding(.top, 76)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
