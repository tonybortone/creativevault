import AppKit
import CreativeVaultCore
import SwiftUI

/// Copy for AI on a whole space, or a folder of one: every save in one PDF on the clipboard, so a
/// single paste in an AI chat shares them all (`SpaceForAI`, docs/spec.md section 5).
extension AppModel {
    /// What `copiedID` and `preparingForAI` hold for a space or a folder of one. A save's id never
    /// has a slash.
    static func shareID(_ space: Space, folder: SpaceFolder? = nil) -> String {
        "space/\(space.folder)" + (folder.map { "/\($0.name)" } ?? "")
    }

    func copyForAI(_ space: Space, folder: SpaceFolder? = nil) {
        // One at a time. The buttons and menus are off meanwhile; a VoiceOver action is not, so it
        // gets an answer.
        guard preparingForAI == nil else {
            show(Toast(style: .info, message: "Still preparing saves for AI. Try again in a moment."))
            return
        }
        // The sidebar still lists the spaces of a library whose drive was taken out.
        guard let store, libraryState == .ready, store.exists else {
            showError(Self.libraryGone)
            return
        }
        let filter: LibraryFilter = folder.map { .folder(space: space.folder, name: $0.name) } ?? .space(space.folder)
        let name = folder?.displayName ?? space.name
        let options = settings.copyForAI
        let items = snapshot.items(in: filter)
        let here = items.filter { cloud.notLocal(SpaceForAI.files(for: $0, settings: options)).isEmpty }
        let waiting = items.count - here.count + snapshot.pending(in: filter).count
        guard !here.isEmpty else {
            show(Toast(style: .info, message: waiting == 0
                ? "\(name) has no saves to copy yet"
                : "\(name) is still downloading from \(cloud.provider). Click Copy for AI again in a moment."))
            return
        }
        let id = Self.shareID(space, folder: folder)
        let provider = cloud.provider
        let support = AppPaths.supportDirectory
        let showFolders = folder == nil && !space.folders.isEmpty
        let preparing = Toast(style: .info, message: "Preparing \(Formatting.saves(here.count)) for AI\u{2026}", stays: true)
        let change = NSPasteboard.general.changeCount
        // A PDF of before that still waits for its click gives way to this one.
        dismissReadyForAI()
        preparingForAI = id
        spaceForAIToast = preparing.id
        show(preparing)
        spaceForAITask = Task { @MainActor [weak self] in
            let work = Task.detached(priority: .userInitiated) { () -> SpaceCopy in
                let whole = SpaceForAI.make(name: name, items: here, waiting: waiting, showFolders: showFolders, settings: options, store: store)
                let data = await SpacePDF.data(for: whole)
                // The drive went away while its files were read: the PDF would say so on every
                // page.
                guard store.exists else { return .libraryGone }
                guard let data,
                      let file = try? PasteCache(support: support).write(data, id: id.replacingOccurrences(of: "/", with: "-"), title: name, extension: "pdf") else { return .failed }
                return .made(CopyForAIClipboard(text: whole.text, file: file), summary: whole.summary(provider: provider))
            }
            let made = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            // Another library was opened meanwhile: `stopCopyForAI` already cleaned up.
            guard let self, !Task.isCancelled else { return }
            self.stopCopyForAI()
            switch made {
            case .libraryGone: self.showError(Self.libraryGone)
            case .failed: self.showError("Couldn\u{2019}t copy \(name) for AI. Check that your Mac has free space, then try again.")
            case .made(let entry, let summary):
                // Something else was copied while the PDF was made: it stays, and the PDF waits
                // for a click, however long the person is in another app.
                if NSPasteboard.general.changeCount == change {
                    self.putOnClipboard(entry, summary: summary, id: id)
                } else {
                    self.showReadyForAI(entry, summary: summary, id: id, name: name)
                }
            }
        }
    }

    private enum SpaceCopy: Sendable {
        case made(CopyForAIClipboard, summary: String), libraryGone, failed
    }

    private static let libraryGone = "Your library folder can\u{2019}t be found. Connect its drive, then try again."

    /// "The PDF of Northwind is ready." with a Copy button, until it is used or closed.
    private func showReadyForAI(_ entry: CopyForAIClipboard, summary: String, id: String, name: String) {
        let ready = Toast(style: .info, message: "The PDF of \(name) is ready.", actionTitle: "Copy", action: { [weak self] in
            guard let self else { return }
            // `PasteCache` keeps the newest copies only.
            guard entry.file.map({ FileManager.default.fileExists(atPath: $0.path) }) == true else {
                self.showError("The PDF of \(name) is no longer there. Click Copy for AI again.")
                return
            }
            self.putOnClipboard(entry, summary: summary, id: id)
        }, stays: true)
        spaceReadyToast = ready.id
        show(ready)
    }

    private func dismissReadyForAI() {
        if let toast = spaceReadyToast { dismissToast(toast) }
        spaceReadyToast = nil
    }

    private func putOnClipboard(_ entry: CopyForAIClipboard, summary: String, id: String) {
        entry.write(to: NSPasteboard.general)
        show(Toast(style: .success, message: summary))
        withAnimation(Motion.fade) { copiedID = id }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, self.copiedID == id else { return }
            withAnimation(Motion.fade) { self.copiedID = nil }
        }
    }

    /// Another library opens: nothing of the last one is copied any more.
    func forgetSpaceForAI() {
        stopCopyForAI()
        dismissReadyForAI()
    }

    /// Ends a copy of a space: its state and its toast, and the work itself when it still runs.
    func stopCopyForAI() {
        spaceForAITask?.cancel()
        spaceForAITask = nil
        preparingForAI = nil
        if let toast = spaceForAIToast { dismissToast(toast) }
        spaceForAIToast = nil
    }
}

/// The Copy for AI button of a space or folder page: the whole page in one paste.
struct CopySpaceForAIButton: View {
    @Environment(AppModel.self) private var model
    let space: Space
    var folder: SpaceFolder? = nil

    var body: some View {
        let id = AppModel.shareID(space, folder: folder)
        let preparing = model.preparingForAI == id
        Button { model.copyForAI(space, folder: folder) } label: {
            if preparing {
                Label { Text("Preparing\u{2026}") } icon: { ProgressView().controlSize(.mini) }
            } else {
                CopyForAILabel(copied: model.copiedID == id)
            }
        }
        .buttonStyle(PillButtonStyle(kind: .secondary, height: 32))
        .disabled(model.preparingForAI != nil)
        // ⇧⌘C is Copy for AI of what is open: the save when there is one, else the page. Not
        // under a dialog or search, nor while the selection bar shows, when it would copy more
        // than what is selected. One save alone is no reason: it is the one that was last open.
        .keyboardShortcut(isInFront ? KeyboardShortcut("c", modifiers: [.command, .shift]) : nil)
        .help("Copy every save here as one PDF for an AI chat (⇧⌘C)")
    }

    private var isInFront: Bool {
        model.openSaveID == nil && model.dialog == nil && !model.isSearchOpen && model.selection.count < 2
    }
}
