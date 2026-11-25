import CreativeVaultCore
import SwiftUI

/// Routes `AppModel.dialog` to its view. Esc closes every dialog.
struct DialogView: View {
    @Environment(AppModel.self) private var model
    let dialog: Dialog

    var body: some View {
        content
            .onExitCommand { close() }
    }

    @ViewBuilder
    private var content: some View {
        switch dialog {
        case .deleteAll: DeleteAllDialog()
        case .trialEnded: TrialEndedDialog()
        case .restorePurchase(let afterUnlock): RestorePurchaseDialog(afterUnlock: afterUnlock)
        case .deactivateMac: DeactivateMacDialog()
        case .licenceTurnedOff: LicenceTurnedOffDialog()
        case .newSpace: SpaceNameDialog(space: nil)
        case .renameSpace(let space): SpaceNameDialog(space: space)
        case .addPost: AddPostDialog()
        case .trashSpace(let space): TrashSpaceDialog(space: space)
        case .newFolder(let space): FolderNameDialog(space: space)
        case .trashFolder(let space, let folder): TrashFolderDialog(space: space, folder: folder)
        case .renameSave(let item): RenameSaveDialog(item: item)
        case .fillVariables(let item): FillVariablesDialog(item: item)
        case .otherTool(let item): OtherToolDialog(item: item)
        case .editConflict(let item, let text, let save): EditConflictDialog(item: item, text: text, save: save)
        case .newNoteWhere: NewNoteWhereDialog()
        case .newBook: NewBookDialog()
        case .importHighlights: ImportHighlightsDialog()
        }
    }

    private func close() {
        // Restore purchase or Deactivate waiting for Polar stays until the answer lands.
        switch dialog {
        case .restorePurchase, .deactivateMac: if model.dialogBusy { return }
        default: break
        }
        withCVAnimation { model.dialog = nil }
    }
}

/// Move space to Trash: it takes every save in the space with it, so it asks first.
struct TrashSpaceDialog: View {
    @Environment(AppModel.self) private var model
    let space: Space
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard {
            DialogIcon(icon: .trash, tones: .red)
                .padding(.bottom, 16)
            Text(space.saveCount == 0 ? "Move \u{201C}\(space.name)\u{201D} to the Trash?" : "Move \u{201C}\(space.name)\u{201D} and its \(Formatting.saves(space.saveCount)) to the Trash?")
                .textStyle(.headline)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
            Text("You can bring them back from the Trash.")
                .textStyle(.labelRegular)
                .foregroundStyle(Theme.textSecondary)
                .padding(.bottom, 20)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                    .focused($focus)
                Button {
                    withCVAnimation { model.dialog = nil }
                    model.trashSpace(space)
                } label: {
                    AppLabel("Move to Trash", icon: .trash)
                }
                .buttonStyle(PillButtonStyle(kind: .danger))
            }
        }
        .onAppear { focus = true }
    }
}

/// New Folder in a space.
struct FolderNameDialog: View {
    @Environment(AppModel.self) private var model
    let space: Space
    @ViewState private var name = ""
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 400) {
            Text("New folder")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 8)
            Text("Folders keep \(space.name) tidy.")
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary).padding(.bottom, 16)
            CVTextField(placeholder: "Folder name", text: $name, focused: focus)
                .focused($focus)
                .onSubmit(submit)
                .padding(.bottom, 20)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Make folder", action: submit)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { focus = true }
    }

    private func submit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withCVAnimation { model.dialog = nil }
        model.createFolder(named: trimmed, in: space)
    }
}

/// Move folder to Trash: it takes the saves inside with it, so it asks first.
struct TrashFolderDialog: View {
    @Environment(AppModel.self) private var model
    let space: Space
    let folder: SpaceFolder
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard {
            DialogIcon(icon: .trash, tones: .red).padding(.bottom, 16)
            Text(folder.saveCount == 0 ? "Move the folder \u{201C}\(folder.displayName)\u{201D} to the Trash?" : "Move \u{201C}\(folder.displayName)\u{201D} and its \(Formatting.saves(folder.saveCount)) to the Trash?")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
            Text("You can bring them back from the Trash.")
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary).padding(.bottom, 20)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                    .focused($focus)
                Button {
                    withCVAnimation { model.dialog = nil }
                    model.trashFolder(folder, in: space)
                } label: {
                    AppLabel("Move to Trash", icon: .trash)
                }
                .buttonStyle(PillButtonStyle(kind: .danger))
            }
        }
        .onAppear { focus = true }
    }
}

/// Rename a save from its menu.
struct RenameSaveDialog: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var title = ""
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 400) {
            Text("Rename save")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 16)
            CVTextField(placeholder: "Title", text: $title, focused: focus)
                .focused($focus)
                .onSubmit(submit)
                .padding(.bottom, 20)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Rename", action: submit)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            title = item.title
            focus = true
        }
    }

    private func submit() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withCVAnimation { model.dialog = nil }
        model.rename(item, to: trimmed)
    }
}

struct DeleteAllDialog: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard {
            DialogIcon(icon: .trash, tones: .red).padding(.bottom, 16)
            Text("Delete all \(Formatting.saves(model.snapshot.items.count))?")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 12)
            Text("Every save moves to the Trash on your Mac. Your spaces stay. You can bring the saves back from the Trash.")
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 20)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Delete all") {
                    withCVAnimation { model.dialog = nil }
                    model.deleteAllSaves()
                }
                .buttonStyle(PillButtonStyle(kind: .danger))
                .focused($focus)
            }
        }
        .onAppear { focus = true }
    }
}

/// New space (with its colour) and Rename space.
struct SpaceNameDialog: View {
    @Environment(AppModel.self) private var model
    let space: Space?
    @ViewState private var name = ""
    /// New space only: the next colour no space uses yet, until the person picks one.
    @ViewState private var colour: SpaceColour = .blue
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 400) {
            Text(space == nil ? "New space" : "Rename space")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 8)
            Text("Spaces are folders for your saves.")
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary).padding(.bottom, 16)
            CVTextField(placeholder: "Space name", text: $name, focused: focus)
                .focused($focus)
                .onSubmit(submit)
                .padding(.bottom, space == nil ? 16 : 20)
            if space == nil {
                SpaceColourSwatches(selection: $colour)
                    .padding(.bottom, 20)
            }
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button(space == nil ? "Create space" : "Rename", action: submit)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            name = space?.name ?? ""
            colour = SpaceColour.next(after: model.snapshot.spaces.map(\.colour))
            focus = true
        }
    }

    private func submit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withCVAnimation { model.dialog = nil }
        if let space { model.renameSpace(space, to: trimmed) } else { model.createSpace(named: trimmed, colour: colour) }
    }
}

/// Text field from the setup flow: 52 px high, 2 px ring when focused.
/// Apply `.focused(...)` on the field itself and pass the same state as `focused` for the ring.
struct CVTextField: View {
    let placeholder: String
    @Binding var text: String
    var large = false
    var focused = false

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: large ? 17 : 15))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: large ? 52 : 40)
            .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.control))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.control)
                    .strokeBorder(focused ? Theme.lineFocus : Theme.lineStrong, lineWidth: focused ? 2 : 1)
            )
            .accessibilityLabel(placeholder)
    }
}
