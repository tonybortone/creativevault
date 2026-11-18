import CreativeVaultCore
import SwiftUI

/// Setup in three screens, black and white: the library, the Chrome extension, a first save.
/// The library and a first space ("Inspiration") are made on the first screen, so the first
/// save from Chrome arrives live on the last one.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.cvReduceMotion) private var reduceMotion
    @ViewState private var step: Step = .library
    @ViewState private var forward = true
    @ViewState private var choice: LibraryChoice?
    @ViewState private var extensionSeen = false
    /// Set up Chrome was pressed: the address is on the clipboard and the folder is open.
    @ViewState private var chromeOpened = false
    @ViewState private var error: String?
    /// Saves in the library when the last screen opened; one more means the first save came in.
    @ViewState private var baseline: Set<String>?
    @ViewState private var arrived: SavedItem?
    /// What the chosen folder holds: a library from another Mac, room for a new one, or (synced,
    /// empty) nothing yet.
    @ViewState private var found: LibraryStore.SetupStart?
    /// A synced folder with no library yet: setup asks whether this is the first Mac, then waits.
    @ViewState private var asking: Asking?

    enum Asking { case firstMac, waiting }

    enum Step: Int, CaseIterable { case library = 1, chrome, firstSave }

    /// Where the library goes. Nothing is picked for the user: iCloud Drive and this Mac are
    /// offered side by side, and another folder is one click away.
    enum LibraryChoice: Equatable { case iCloud, thisMac, folder(URL) }

    private var libraryURL: URL? {
        switch choice {
        case .iCloud: AppPaths.defaultLibrary
        case .thisMac: AppPaths.localLibrary
        case .folder(let url): url
        case nil: nil
        }
    }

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
            if let suggested = model.suggestedLibrary { choice = .folder(suggested) }
            switch model.launchSetupAsk {
            case "first-mac": asking = .firstMac
            case "waiting": asking = .waiting
            default: break
            }
            model.refreshExtensionStatus()
        }
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        // A calm push: the next screen comes in a short way from the side it continues to.
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: forward ? 48 : -48)),
            removal: .opacity.combined(with: .offset(x: forward ? -48 : 48))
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

    @ViewBuilder
    private var libraryStep: some View {
        if let asking, let libraryURL {
            firstMacStep(asking, url: libraryURL)
        } else {
            chooseStep
        }
    }

    private var chooseStep: some View {
        VStack(spacing: 0) {
            AppIconView(size: 72).padding(.bottom, 28)
            Text("Welcome to CreativeVault")
                .textStyle(.title)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 16)
            Text("Where should your library live?")
                .textStyle(.body)
                .foregroundStyle(Theme.textSecondary)
                .padding(.bottom, 24)
            HStack(spacing: 12) {
                LibraryOption(
                    icon: .cloud,
                    title: "iCloud Drive",
                    detail: AppPaths.iCloudDriveAvailable ? "Synced by Apple to your other Macs" : "Turn on iCloud Drive in System Settings first",
                    isSelected: choice == .iCloud,
                    isEnabled: AppPaths.iCloudDriveAvailable
                ) { select(.iCloud) }
                LibraryOption(
                    icon: .laptop,
                    title: "Only on this Mac",
                    detail: "A CreativeVault folder in your home folder",
                    isSelected: choice == .thisMac,
                    isEnabled: true
                ) { select(.thisMac) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 440)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Library location")
            .padding(.bottom, 16)
            if found == .existing {
                Text("Found your library from your other Mac. CreativeVault uses it as it is.")
                    .textStyle(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: 440)
                    .padding(.bottom, 16)
            } else if case .folder(let url) = choice {
                (Text("Your library lives in ") + Text(AppPaths.shortDisplayName(for: url)).foregroundColor(Theme.textPrimary))
                    .textStyle(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: 440)
                    .help(url.standardizedFileURL.path)
                    .accessibilityLabel("Your library lives in \(AppPaths.displayName(for: url))")
                    .padding(.bottom, 16)
            }
            Button("Get started", action: start)
                .buttonStyle(PillButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(libraryURL == nil)
                .padding(.top, 8)
                .padding(.bottom, 16)
            Button("Choose another folder", action: chooseFolder)
                .buttonStyle(.plain)
                .textStyle(.caption)
                .foregroundStyle(Theme.textSecondary)
                .underline()
            if let dropbox = AppPaths.dropboxFolder {
                Button("Use Dropbox instead") { select(.folder(dropbox.appendingPathComponent("CreativeVault", isDirectory: true))) }
                    .buttonStyle(.plain)
                    .textStyle(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .underline()
                    .padding(.top, 8)
            }
            if let error {
                Text(error)
                    .textStyle(.caption)
                    .foregroundStyle(Theme.accentRedText)
                    .multilineTextAlignment(.center)
                    .frame(width: 440)
                    .padding(.top, 16)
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
        // A library already in the chosen folder (from another Mac) is named before Get started.
        .task(id: libraryURL) {
            found = libraryURL.map(model.setupStart(for:))
        }
    }

    /// A synced folder with no library on this Mac yet: it may still be downloading from the
    /// other Mac, so setup asks before it makes a second one, then waits for it.
    private func firstMacStep(_ asking: Asking, url: URL) -> some View {
        let provider = LibraryLocation.of(url).providerName ?? "iCloud Drive"
        return VStack(spacing: 0) {
            AppIconView(size: 72).padding(.bottom, 28)
            switch asking {
            case .firstMac:
                Text("Is this your first Mac with CreativeVault?")
                    .textStyle(.title)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 16)
                Text("There\u{2019}s no library in \(AppPaths.displayName(for: url)) on this Mac yet. If you use CreativeVault on another Mac, \(provider) may still be downloading it.")
                    .textStyle(.body)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(width: 440)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 24)
                HStack(spacing: 12) {
                    Button("No, wait for it") { withCVAnimation(reduceMotion) { self.asking = .waiting } }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                    Button("Yes, start a new library") { startNew(url) }
                        .buttonStyle(PillButtonStyle(kind: .primary))
                        .keyboardShortcut(.defaultAction)
                }
            case .waiting:
                Text("Looking for your library\u{2026}")
                    .textStyle(.title)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 16)
                ProgressView()
                    .controlSize(.small)
                    .padding(.bottom, 16)
                Text("Keep CreativeVault open. Your library shows up here once \(provider) has downloaded it.")
                    .textStyle(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(width: 440)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 24)
                Button("Start a new library instead") { startNew(url) }
                    .buttonStyle(.plain)
                    .textStyle(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .underline()
            }
            if let error {
                Text(error)
                    .textStyle(.caption)
                    .foregroundStyle(Theme.accentRedText)
                    .multilineTextAlignment(.center)
                    .frame(width: 440)
                    .padding(.top, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Esc goes back to the choice of folder.
        .onExitCommand { withCVAnimation(reduceMotion) { self.asking = nil } }
        // Stops when setup leaves this step. Once the library is here, the first screen names it.
        .task(id: asking == .waiting) {
            guard asking == .waiting, await model.waitForLibrary(at: url) else { return }
            found = .existing
            withCVAnimation(reduceMotion) { self.asking = nil }
        }
    }

    // MARK: 2. Chrome

    /// One button does the setup chores (the extension folder, the address on the clipboard,
    /// the browser and the Finder); the person does the three things only they can.
    private var chromeStep: some View {
        StepPage(title: "Set up \(model.browserName)", subtitle: "Add the CreativeVault extension. It takes a minute, and only once.") {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        if model.setUpChrome() { withCVAnimation(reduceMotion) { chromeOpened = true } }
                    } label: {
                        AppLabel("Set up \(model.browserName)", icon: .puzzlePiece)
                    }
                    .buttonStyle(PillButtonStyle(kind: chromeOpened ? .secondary : .primary))
                    .disabled(!model.hasBundledExtension)
                    Text(chromeOpened
                         ? "The address is on your clipboard, and the extension folder is open in the Finder."
                         : model.hasBundledExtension
                            ? "Opens \(model.browserName) and the extension folder, with the address ready to paste."
                            : "This copy of CreativeVault is incomplete. Download the app again to add the extension.")
                        .textStyle(.caption).fontWeight(.regular)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 12) {
                    NumberedLine(number: 1) {
                        HStack(spacing: 8) {
                            Text("Paste the address in \(model.browserName)")
                            Kbd(keys: "⌘ V")
                            Text("and press Return")
                        }
                    }
                    NumberedLine(number: 2) { Text("Turn on Developer mode") }
                    NumberedLine(number: 3) { Text("Drag the Chrome Extension folder onto that page") }
                }
                if let helperError = model.chromeHelperError {
                    // The extension can never connect while this lasts, so no waiting line.
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        AppIconImage(.warningFill, size: 16)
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
                            AppIconImage(.checkCircle, size: 18).accessibilityHidden(true)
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
            // Only a ping newer than this step counts: an old extension.json, from a test or a
            // browser that is gone, must not skip it.
            let started = Date()
            while !Task.isCancelled && !extensionSeen {
                try? await Task.sleep(for: .seconds(1))
                model.refreshExtensionStatus()
                if model.extensionStatus?.isFresh(since: started) == true { withCVAnimation { extensionSeen = true } }
            }
            guard !Task.isCancelled, extensionSeen else { return }
            try? await Task.sleep(for: .seconds(1.2))
            if step == .chrome { go(to: .firstSave) }
        }
    }

    // MARK: 3. First save

    private var firstSaveStep: some View {
        StepPage(title: arrived == nil ? "Try your first save" : "Your first save is in", subtitle: "") {
            VStack(alignment: .leading, spacing: 24) {
                if let item = arrived {
                    // Lands with a small settle: the app spring overshoots a touch from 90 percent.
                    VStack(alignment: .leading, spacing: 16) {
                        FirstSaveCard(item: item)
                        // What to do next, and that the app need not stay open.
                        HStack(spacing: 6) {
                            Text("Keep going: press")
                            Kbd(keys: model.pickerShortcut, large: false)
                            Text("on any page. Saves arrive here even when CreativeVault is closed.")
                        }
                        .textStyle(.caption).fontWeight(.regular)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityElement(children: .combine)
                    }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9)))
                } else {
                    HStack(spacing: 12) {
                        Text("Open a site you love and press")
                        Kbd(keys: model.pickerShortcut, large: true)
                    }
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityElement(children: .combine)
                    Text("Then click any part of the page. It appears here, with its preview.")
                        .textStyle(.body)
                        .foregroundStyle(Theme.textSecondary)
                    Button { model.openChrome() } label: { AppLabel("Open \(model.browserName)", icon: .arrowSquareOut) }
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
            // The first save stays on screen, with what it brought, until the person moves on.
            withCVAnimation(reduceMotion) { arrived = item }
            AccessibilityNotification.Announcement("Your first save is in: \(item.title)").post()
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.lineHairline).frame(height: 1)
            HStack(spacing: 12) {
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

    private func select(_ new: LibraryChoice) {
        error = nil
        withCVAnimation(reduceMotion) { choice = new }
    }

    private func start() {
        error = nil
        guard let libraryURL else { return }
        do {
            if try model.beginSetup(library: libraryURL) == .unknown {
                withCVAnimation(reduceMotion) { asking = .firstMac }
                return
            }
            go(to: .chrome)
        } catch {
            self.error = "This folder can\u{2019}t be used. Click Choose another folder to pick a different one."
        }
    }

    private func startNew(_ url: URL) {
        error = nil
        do {
            try model.createLibrary(at: url)
            asking = nil
            go(to: .chrome)
        } catch {
            self.error = "This folder can\u{2019}t be used. Click Choose another folder to pick a different one."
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
            select(.folder(url))
        }
    }
}

/// One of the two equal library choices in setup: a card that selects, never a default.
private struct LibraryOption: View {
    let icon: AppIcon
    let title: String
    let detail: String
    let isSelected: Bool
    let isEnabled: Bool
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    AppIconImage(icon, size: 25)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityHidden(true)
                    Spacer()
                    AppIconImage(isSelected ? .checkCircleFill : .circle, size: 20)
                        .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textTertiary)
                        .accessibilityHidden(true)
                }
                .padding(.bottom, 4)
                Text(title).textStyle(.label).foregroundStyle(Theme.textPrimary)
                Text(detail)
                    .textStyle(.caption).fontWeight(.regular)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                    .strokeBorder(isSelected ? Theme.textPrimary : (hovering ? Theme.lineStrong : .clear), lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(detail)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The first save as it arrived, in the same card the library uses: the picture edge to edge,
/// then its name and where it came from. As wide as the step column so it sits in the middle
/// of the window with the same room on both sides. The setup window is a fixed 880 by 600, so
/// the picture is 16:9 rather than the grid's 16:10, which would push the receipt under the
/// bottom bar.
private struct FirstSaveCard: View {
    let item: SavedItem
    static let size = CGSize(width: StepPage<EmptyView>.width, height: (StepPage<EmptyView>.width * 9 / 16).rounded())

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let shape = RoundedRectangle(cornerRadius: SaveCard.radius, style: .continuous)
            VStack(alignment: .leading, spacing: 0) {
                SaveArtboard(item: item)
                    .frame(width: Self.size.width, height: Self.size.height)
                    .clipped()
                SaveCardMeta(item: item)
            }
            .frame(width: Self.size.width)
            .background(Theme.surfaceCard)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.lineHairline))
            if !item.receipt.isEmpty {
                HStack(spacing: 8) {
                    ForEach(item.receipt, id: \.self) { part in
                        Text(part)
                            .textStyle(.caption)
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Theme.surfaceCard, in: Capsule())
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your first save: \(item.title), \(item.kind.displayName) from \(item.domain). It brought \(item.receipt.joined(separator: ", ")).")
    }
}

// MARK: Pieces

private struct StepPage<Content: View>: View {
    /// The column every step's content sits in, in the middle of the window.
    static var width: CGFloat { 520 }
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
        .frame(width: Self.width, alignment: .leading)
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
                .accessibilityLabel("Step \(number),")
            content
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
        }
        // VoiceOver reads "Step 1, Turn on Developer mode": the number and the instruction.
        .accessibilityElement(children: .combine)
    }
}

/// Step dots: the current step is an 18 px bar.
private struct ProgressDots: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...total, id: \.self) { index in
                Capsule()
                    .fill(index <= current ? Theme.textPrimary : Theme.lineStrong)
                    .frame(width: index == current ? 18 : 6, height: 6)
            }
            Text("Step \(current) of \(total)")
                .textStyle(.caption)
                .fontWeight(.regular)
                .foregroundStyle(Theme.textSecondary)
                .padding(.leading, 8)
        }
        .cvAnimation(value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current) of \(total)")
    }
}
