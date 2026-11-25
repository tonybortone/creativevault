import CreativeVaultCore
import SwiftUI

/// 11 Empty space: a new space with nothing in it yet.
struct EmptySpaceView: View {
    @Environment(AppModel.self) private var model
    let space: Space

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                SpaceFolderIcon(colour: space.colour, size: 44)
                VStack(alignment: .leading, spacing: 8) {
                    Text(space.name).textStyle(.title).foregroundStyle(Theme.textPrimary).accessibilityAddTraits(.isHeader)
                    Text("Empty · new space").textStyle(.callout).foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 8)

            Spacer()
            NothingSavedYet(space: space)
            Spacer()
            Spacer()
        }
    }
}

/// "Nothing saved here yet" with Capture from a website, Import files, New note, New book and the ⌃ ⇧ C tip.
struct NothingSavedYet: View {
    @Environment(AppModel.self) private var model
    var space: Space?

    var body: some View {
        VStack(spacing: 16) {
            EmptyTilesIllustration()
                .padding(.bottom, 28)
            Text("Nothing saved here yet")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Capture a section, an animation, a font or a palette\nfrom any website, or drop files on this window.")
                .textStyle(.callout)
                .fontWeight(.regular)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button { model.startCapture() } label: { AppLabel("Open \(model.browserName)", icon: .arrowSquareOut) }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                Button { model.importWithPanel(into: space) } label: { AppLabel("Import files", icon: .downloadSimple) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                Button {
                    if let space { model.createNote(in: space, folder: nil) } else { model.newNote() }
                } label: { AppLabel("New note", icon: .note) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .help("Write a note of your own \u{2325}\u{2318}N")
                Button { model.newBook() } label: { AppLabel("New book", icon: .bookOpen) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .help("Keep track of a book and its highlights \u{2303}\u{2318}N")
            }
            .padding(.top, 4)
            Text("Drop files here, or press \u{2318}V to paste text or code.")
                .textStyle(.caption)
                .fontWeight(.regular)
                .foregroundStyle(Theme.textTertiary)
            // The tip only works once Chrome can reach the app.
            Group {
                if model.extensionConnection.hasBeenSeen {
                    HStack(spacing: 8) {
                        Text("Tip: press")
                        Kbd(keys: model.pickerShortcut, large: false)
                        Text("on any page to start capturing")
                    }
                } else {
                    HStack(spacing: 8) {
                        Text("\(model.browserName) isn\u{2019}t connected yet.")
                        Button("Set up \(model.browserName)") { withCVAnimation { model.route = .settings(.capture) } }
                            .buttonStyle(LinkButtonStyle())
                    }
                }
            }
            .textStyle(.caption)
            .fontWeight(.regular)
            .foregroundStyle(Theme.textTertiary)
            .padding(.top, 20)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Three blank tiles with kind icons. No pictures that could pass for saves.
struct EmptyTilesIllustration: View {
    @Environment(\.cvReduceMotion) private var reduceMotion
    @ViewState private var appeared = false

    var body: some View {
        ZStack {
            tile(.colours, width: 110, rotation: -12, x: -62, y: 10)
            tile(.font, width: 120, rotation: 10, x: 70, y: -8)
            tile(.section, width: 136, rotation: 0, x: 0, y: 0)
                .shadow(color: Shadows.floatColor, radius: 14, y: 8)
        }
        .frame(width: 280, height: 120)
        .scaleEffect(appeared || reduceMotion ? 1 : 0.94)
        .opacity(appeared ? 1 : 0)
        .onAppear { withCVAnimation(reduceMotion) { appeared = true } }
        .accessibilityHidden(true)
    }

    private func tile(_ kind: SaveKind, width: CGFloat, rotation: Double, x: CGFloat, y: CGFloat) -> some View {
        ZStack {
            Theme.surfacePage
            AppIconImage(kind.icon, size: width * 0.225)
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(width: width, height: width * 188 / 300)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.lineHairline))
        .shadow(color: Shadows.hairlineColor, radius: 3, y: 2)
        .rotationEffect(.degrees(rotation))
        .offset(x: x, y: y)
    }
}

/// 10 Drop files: the layer shown while files are dragged over the library.
struct DropZoneView: View {
    let count: Int
    let destination: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.accentBlueTint)
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.accentBlueSolid, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            VStack(spacing: 16) {
                AppIconImage(.downloadSimple, size: 32)
                    .foregroundStyle(Theme.markWhite)
                    .frame(width: 64, height: 64)
                    .background(Theme.accentBlueSolid, in: Circle())
                Text(count == 1 ? "Drop 1 file to save" : "Drop \(count) files to save")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.26)
                    .foregroundStyle(Theme.textPrimary)
                Text("Into \(destination) · or drop them on a space in the sidebar")
                    .textStyle(.callout)
                    .fontWeight(.regular)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

/// 24 Folder missing: the library was moved, renamed or its drive is not connected.
struct FolderMissingView: View {
    @Environment(AppModel.self) private var model
    let lastSeen: URL?

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar(title: "All saves")
            Spacer()
            VStack(spacing: 16) {
                DialogIcon(icon: .folderSimpleDashed, tones: .orange, size: 64)
                    .padding(.bottom, 4)
                Text("Your library folder can\u{2019}t be found")
                    .font(.system(size: 28, weight: .bold))
                    .tracking(-0.28)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .textStyle(.body)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button { findFolder() } label: { AppLabel("Find the folder…", icon: .magnifyingGlass) }
                        .buttonStyle(PillButtonStyle(kind: .primary))
                    Button("Start a new library") { startNew() }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }
                .padding(.top, 8)
                Text("Nothing is deleted. Nothing changes until you choose.")
                    .textStyle(.caption)
                    .fontWeight(.regular)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.top, 4)
            }
            Spacer()
            Spacer()
        }
    }

    private var message: String {
        guard let lastSeen else { return "Choose the folder that holds your library." }
        return "It was moved, renamed or the drive is not connected.\nLast seen in \(AppPaths.displayName(for: lastSeen))."
    }

    private func findFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use this folder"
        panel.message = "Find your CreativeVault folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.chooseLibrary(url)
    }

    private func startNew() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Start here"
        panel.message = "Choose an empty folder for a new library"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try LibraryStore(root: url).prepare()
            model.chooseLibrary(url)
        } catch {
            model.showError("Couldn\u{2019}t start a library in that folder. Choose one you can save to, like a folder in Documents.")
        }
    }
}
