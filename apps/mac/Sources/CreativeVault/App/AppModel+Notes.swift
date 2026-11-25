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

    /// Writes what was typed, where the note is now. Returns the note as saved and the date
    /// of its file, or nil when it could not be written: a toast says why, and the editor keeps
    /// the text, tries again as you type, and keeps it in the Trash if the note closes first.
    func saveNote(_ item: SavedItem, markdown: String, expected: Date?) -> (item: SavedItem, fileDate: Date?)? {
        guard let store else { return nil }
        let current = snapshot.item(id: item.id) ?? item
        do {
            var older: String?
            let updated = try store.updateNote(current, markdown: markdown, expected: expected, keptOlder: { older = $0 })
            replace(updated)
            if let older {
                show(Toast(style: .info, message: "\u{201C}\(updated.title)\u{201D} was also changed on another Mac. That version is in the Trash as \u{201C}\(older)\u{201D}."))
            }
            return (updated, store.textModificationDate(updated))
        } catch LibraryError.notFound {
            // Moved to the Trash while open: nothing to write into. close() keeps the text.
            return nil
        } catch LibraryError.textTooLong {
            showError("\u{201C}\(current.title)\u{201D} is longer than a note can hold (1 MB), so it isn\u{2019}t saved. Make it shorter to save it again.")
            return nil
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save \u{201C}\(current.title)\u{201D}. Your text is still here; it saves again as you type."))
            return nil
        }
    }

    /// The last word on text that could not be saved before its note closed: it goes to the
    /// Trash as a Markdown file, and a toast says where.
    func keepUnsavedNote(_ markdown: String, title: String) {
        guard let store else { return }
        do {
            let name = try store.keepUnsavedNote(markdown: markdown)
            show(Toast(style: .info, message: "\u{201C}\(title)\u{201D} couldn\u{2019}t be saved. What you typed is in the Trash as \u{201C}\(name)\u{201D}."))
        } catch {
            showError("\u{201C}\(title)\u{201D} couldn\u{2019}t be saved, and its text couldn\u{2019}t go to the Trash either. Copy it from the note before closing.")
        }
    }

    /// A closed note's folder takes its title (`LibraryStore.settleNoteFolder`).
    func settleNoteFolder(_ item: SavedItem) {
        guard let store, let settled = try? store.settleNoteFolder(item), settled.folderURL != item.folderURL else { return }
        replace(settled)
        reload()
    }

    /// Typing was refused: the note is full.
    func noteIsFull() {
        showError("A note holds up to 1 MB of text. Make room, or start a new note.")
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
