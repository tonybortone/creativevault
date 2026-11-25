import AppKit
import CreativeVaultCore
import SwiftUI

/// Notes: New Note, writing as the person types, Copy Note and the Format menu.
extension AppModel {
    /// New Note (⌥⌘N, the toolbar, an empty space, the command palette): an empty note in the
    /// space or folder on screen, open for writing at once. Elsewhere it goes in the open note's
    /// place, the only space, or asks which space.
    func newNote() {
        if case .library(.folder(let folder, let name)) = route, let space = space(folder) {
            return createNote(in: space, folder: name)
        }
        if let space = currentSpace { return createNote(in: space, folder: nil) }
        if let open = openItem, let space = space(open.spaceFolder) { return createNote(in: space, folder: open.subfolder) }
        switch snapshot.spaces.count {
        case 0: _ = defaultSpace()
        case 1: createNote(in: snapshot.spaces[0], folder: nil)
        default: withCVAnimation { dialog = .newNoteWhere }
        }
    }

    /// Makes the note and opens it with the caret in its first line. Notes are not counted as
    /// saves, so this works on any licence.
    func createNote(in space: Space, folder: String?) {
        guard let store else { return }
        do {
            let note = try countedWrites(store).createNote(inSpace: space.folder, subfolder: folder)
            showMade(note)
            focusNoteID = note.id
            open(note)
            reload()
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t make a new note in \(space.name). Try again."))
        }
    }

    /// Writes what was typed. Returns the note as saved and the date of its file, or nil when
    /// it could not be written (a toast says so; the editor keeps the text and tries again).
    func saveNote(_ item: SavedItem, markdown: String, expected: Date?) -> (item: SavedItem, fileDate: Date?)? {
        guard let store else { return nil }
        let current = snapshot.item(id: item.id) ?? item
        do {
            let updated = try store.updateNote(current, markdown: markdown, expected: expected)
            replace(updated)
            return (updated, store.textModificationDate(updated))
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save \u{201C}\(current.title)\u{201D}. Your text is still here; it saves again as you type."))
            return nil
        }
    }

    /// Copy Note: the Markdown exactly as written.
    func copyNote(_ item: SavedItem) {
        noteEditor?.saveNow()
        guard let text = saveText(item) else { return }
        copyText(text, confirmation: "Note copied")
    }

    /// The open note, when there is one: the Format menu works on it.
    var openNote: SavedItem? {
        guard let item = openItem, item.kind == .note else { return nil }
        return item
    }

    func formatNote(_ command: NoteCommand) {
        noteEditor?.perform(command)
    }
}

/// New Note on All saves, Recent, Starred or a website: one button per space.
struct NewNoteWhereDialog: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focus: String?

    var body: some View {
        DialogCard(width: 400) {
            Text("New note")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 8)
            Text("Which space should it go in?")
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary).padding(.bottom, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.snapshot.spaces) { space in
                        Button {
                            withCVAnimation { model.dialog = nil }
                            model.createNote(in: space, folder: nil)
                        } label: {
                            HStack(spacing: 12) {
                                Circle().fill(space.colour.tones.solid).frame(width: 10, height: 10)
                                Text(space.name).textStyle(.label).foregroundStyle(Theme.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(focus == space.folder ? Theme.surfaceCard : .clear, in: RoundedRectangle(cornerRadius: Radius.control))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focused($focus, equals: space.folder)
                    }
                }
            }
            .frame(maxHeight: 280)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 20)
            HStack {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .onAppear { focus = model.snapshot.spaces.first?.folder }
    }
}
