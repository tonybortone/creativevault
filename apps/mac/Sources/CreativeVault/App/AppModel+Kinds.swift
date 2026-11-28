import AppKit
import CreativeVaultCore
import SwiftUI

/// A request from the detail's ← and → to move focus to the tile before or after.
struct DetailFocusMove: Equatable {
    var tick = 0
    var forward = true
}

/// Prompts, code and boards in the app (`save-kinds.md` 4.2 to 4.9): copying them, ⌘V,
/// making a board, editing a prompt, and the results and pictures of the detail, each change
/// with Undo.
extension AppModel {
    // MARK: Copying

    /// The card's hover capsule: Copy prompt, Copy skill or Copy code, else Copy for AI.
    func copyPrimary(_ item: SavedItem) {
        switch item.kind {
        case .prompt: copyPrompt(item)
        case .code: copyCodeSave(item)
        default: copyForAI(item, inline: true)
        }
    }

    /// What the capsule and the primary button say for a save.
    static func primaryCopyTitle(_ item: SavedItem) -> String {
        switch item.kind {
        case .prompt: item.isSkill ? "Copy skill" : "Copy prompt"
        case .code: "Copy code"
        default: "Copy for AI"
        }
    }

    /// The whole text of a prompt or code save, or a toast saying why not.
    func saveText(_ item: SavedItem) -> String? {
        if let text = store?.readSaveText(item) { return text }
        showError("Couldn\u{2019}t read the text of \u{201C}\(item.title)\u{201D}. If it\u{2019}s still downloading, try again in a moment.")
        return nil
    }

    func variables(of item: SavedItem, text: String) -> [PromptVariable] {
        item.isSkill ? [] : PromptText.variables(in: text, format: item.save.prompt?.textFormat ?? .text)
    }

    /// Copy prompt: the text, or with variables the dialog that fills them. A skill copies
    /// its whole file, front matter included.
    func copyPrompt(_ item: SavedItem) {
        guard let text = saveText(item) else { return }
        if item.isSkill { return copyText(text, confirmation: "Skill copied") }
        if variables(of: item, text: text).isEmpty {
            copyText(text, confirmation: "Prompt copied")
        } else {
            withCVAnimation { dialog = .fillVariables(item) }
        }
    }

    /// Copy as Written: the text with its braces.
    func copyAsWritten(_ item: SavedItem) {
        guard let text = saveText(item) else { return }
        copyText(text, confirmation: "Prompt copied as written")
    }

    /// Copy in the variables dialog: the text with each filled variable replaced. Empty fields
    /// keep their braces. The values are remembered for this save until the app quits.
    func copyFilledPrompt(_ item: SavedItem, values: [String: String]) {
        guard let text = saveText(item) else { return }
        variableValues[item.id] = values
        let filled = values.values.filter { !$0.isEmpty }.count
        let message = filled == 0 ? "Prompt copied as written" : "Prompt copied with \(Formatting.plural(filled, "variable")) filled"
        copyText(PromptText.fill(text, format: item.save.prompt?.textFormat ?? .text, values: values), confirmation: message)
    }

    /// The values the variables dialog starts with: typed last time, else the defaults.
    func startingValues(_ item: SavedItem, variables: [PromptVariable]) -> [String: String] {
        var values: [String: String] = [:]
        let defaults = Dictionary((item.save.prompt?.variables ?? []).map { (PromptText.key(for: $0.name), $0.defaultValue ?? "") }, uniquingKeysWith: { first, _ in first })
        for variable in variables {
            values[variable.key] = variableValues[item.id]?[variable.key] ?? defaults[variable.key] ?? ""
        }
        return values
    }

    /// Copy code on a code save: the whole snippet, up to 2 MB.
    func copyCodeSave(_ item: SavedItem) {
        guard let text = saveText(item) else { return }
        copyText(text, confirmation: "Code copied")
    }

    /// A setting's value, from a click on it in the detail.
    func copySetting(_ setting: Save.PromptInfo.Setting) {
        copyText(setting.value, confirmation: "Copied \(setting.key)")
    }

    /// Open Text File: the text in the user's own app for that file type.
    func openTextFile(_ item: SavedItem) {
        guard let url = item.textURL else { return }
        if !NSWorkspace.shared.open(url) { showError("Couldn\u{2019}t open the text file. Use Show in Finder to find it.") }
    }

    /// Copy for AI on a prompt, code, board or note: the text, and with it one picture: a prompt's
    /// result, or several on one numbered sheet drawn off the main thread.
    func copyKindForAI(_ item: SavedItem, inline: Bool) {
        let options = settings.copyForAI
        let base = copyForAIInput(item, settings: options)
        // A prompt or code save whose text cannot be read says so, never copies without it.
        if item.kind != .board, base.text == nil, saveText(item) == nil { return }
        let urls = item.kind == .board ? item.boardImageURLs : item.resultURLs
        let attachment = base.attachment
        let id = item.id
        Task { @MainActor [weak self] in
            var input = base
            var png: Data?
            switch attachment {
            case .image:
                png = await Task.detached { urls.first.flatMap(AppModel.pastePNG) }.value
            case .contactSheet:
                png = await ContactSheet.render(images: urls, numbered: true, maxSide: ContactSheet.defaultMaxSide)
            case .none, .screenshot:
                png = nil
            }
            guard let self else { return }
            if png == nil { input.attachment = .none }
            let entry = NSPasteboardItem()
            entry.setString(CopyForAI.build(input, settings: options), forType: .string)
            if let png { entry.setData(png, forType: .png) }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([entry])
            self.show(Toast(style: .success, message: CopyForAI.summary(input, settings: options, attached: png != nil)))
            guard inline else { return }
            withAnimation(Motion.fade) { self.copiedID = id }
            try? await Task.sleep(for: .seconds(1.5))
            if self.copiedID == id { withAnimation(Motion.fade) { self.copiedID = nil } }
        }
    }

    /// Copy Image on a board: its contact sheet, numbered.
    func copyBoardSheet(_ item: SavedItem) {
        let urls = item.boardImageURLs
        Task { @MainActor [weak self] in
            let png = await ContactSheet.render(images: urls, numbered: true)
            guard let self else { return }
            guard let png else { return self.show(Toast(style: .info, message: "\u{201C}\(item.title)\u{201D} has no picture to copy")) }
            let entry = NSPasteboardItem()
            entry.setData(png, forType: .png)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([entry])
            self.show(Toast(style: .success, message: "Image copied"))
        }
    }

    /// One picture, from a board tile or a result.
    func copyPicture(_ url: URL) {
        guard let png = Self.pastePNG(url) else { return }
        let entry = NSPasteboardItem()
        entry.setData(png, forType: .png)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([entry])
        show(Toast(style: .success, message: "Image copied"))
    }

    /// Quick Look over a set of pictures, starting at one.
    func quickLook(_ urls: [URL], from start: URL?) {
        guard let first = start ?? urls.first else { return }
        quickLookURLs = urls.isEmpty ? [first] : urls
        quickLookURL = first
    }

    // MARK: ⌘V

    /// What the clipboard holds, read once.
    func readPasteInput(_ pasteboard: NSPasteboard) -> PasteInput {
        let files = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        let images = files.isEmpty ? (pasteboard.readObjects(forClasses: [NSImage.self], options: nil)?.count ?? 0) : 0
        return PasteInput(
            fileURLs: files,
            imageCount: images,
            string: pasteboard.string(forType: .string),
            webAddress: pasteboard.string(forType: .URL),
            sourceURL: pasteboard.string(forType: NSPasteboard.PasteboardType("org.chromium.source-url"))
        )
    }

    /// ⌘V in the library, or File › New Save from Clipboard: copied text becomes a prompt or
    /// a code save, files copied in the Finder are imported.
    func pasteAsNewSave() {
        guard let store, let space = defaultSpace() else { return }
        switch ClipboardSave.plan(readPasteInput(.general)) {
        case .files(let urls):
            importFiles(urls, into: space)
        case .refuse(let refusal):
            show(Toast(style: .info, message: Self.pasteRefusalMessage(refusal)))
        case let .prompt(text, format, skill, source):
            var prompt = Save.PromptInfo(tool: source.tool, format: format.rawValue, skill: skill)
            if prompt.tool == nil, skill != nil { prompt.tool = PromptTool.claude.rawValue }
            savePasted(kind: .prompt, text: text, title: PromptText.promptTitle(text, format: format, skill: skill), source: source,
                       prompt: prompt, code: nil, into: space, store: store,
                       confirmation: skill == nil ? "Saved a prompt to \(space.name)" : "Saved a skill to \(space.name)")
        case let .code(text, language, source):
            savePasted(kind: .code, text: text, title: CodeLanguage.codeTitle(text, language: language), source: source,
                       prompt: nil, code: Save.CodeInfo(language: language, languageFrom: "detected"), into: space, store: store,
                       confirmation: "Saved code to \(space.name)")
        }
    }

    static func pasteRefusalMessage(_ refusal: PasteRefusal) -> String {
        switch refusal {
        case .nothing: "Nothing on the clipboard to save. Copy some text or code, then press \u{2318}V."
        case .picture, .webAddress: "\u{2318}V saves text and code. Drop pictures on the window, and save links from Chrome."
        case .tooLong(.code): "That code is too long for one save. Keep it under 2 MB."
        case .tooLong: "That text is too long for one save. Keep it under 1 MB."
        }
    }

    private func savePasted(
        kind: SaveKind, text: String, title: String, source: PasteSource, prompt: Save.PromptInfo?, code: Save.CodeInfo?,
        into space: Space, store: LibraryStore, confirmation: String
    ) {
        guard !licenceBlocksSaving() else { return }
        var save = Save(id: ULID.make(), kind: kind, title: title, source: .init(url: source.url, domain: source.domain), space: space.folder, createdAt: Date())
        save.prompt = prompt
        save.code = code
        do {
            // Counted like any new save. A text the same as one already in the space gets the
            // duplicate notice once the Mac has read it (`DuplicateGuard`).
            let item = try countedWrites(store).write(save, files: SaveFilesPayload(text: text))
            refreshLicence()
            selection = [item.id]
            selectionAnchor = item.id
            show(Toast(style: .success, message: confirmation))
            reload()
        } catch LicenceError.trialEnded {
            refreshLicence()
            dialog = .trialEnded
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save that text. Try again."))
        }
    }

    // MARK: Boards

    /// The saves of a selection that can go on a board: those with a picture, never boards.
    nonisolated static func boardPictures(_ items: [SavedItem]) -> [SavedItem] {
        items.filter { $0.kind != .board && ($0.imageURL ?? $0.previewURL) != nil }
    }

    /// Make Board from N Saves: a new board in the page's space (or the first save's on All
    /// saves, Recent or Starred), titled New board, opened at once. The saves stay as they are.
    func makeBoard(from items: [SavedItem]) {
        guard let store else { return }
        let pictures = Self.boardPictures(items)
        guard pictures.count >= 2 else { return show(Toast(style: .info, message: "Select two or more saves with pictures")) }
        guard !licenceBlocksSaving() else { return }
        var space = pictures[0].spaceFolder
        var subfolder: String?
        if case .library(.space(let folder)) = route { space = folder }
        if case .library(.folder(let folder, let name)) = route { space = folder; subfolder = name }
        do {
            let board = try countedWrites(store).createBoard(from: pictures, inSpace: space, subfolder: subfolder, title: "New board", posters: MotionPosters.cache)
            refreshLicence()
            let left = items.count - pictures.count
            let name = self.space(space)?.name ?? space
            show(Toast(style: .success, message: left == 0
                ? "Made a board from \(pictures.count) saves in \(name)"
                : "Made a board from \(pictures.count) saves. \(left) had no picture, so \(left == 1 ? "it" : "they") stayed out."))
            reload()
            renameOnOpenID = board.id
            open(board)
        } catch LicenceError.trialEnded {
            refreshLicence()
            dialog = .trialEnded
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t make that board. Try again."))
        }
    }

    func addBoardImages(_ item: SavedItem, from urls: [URL]) {
        guard let store else { return }
        let images = urls.filter { LibraryStore.ImportKind.of($0) == .image }.map { url in
            BoardImage(blob: FileBlob(copying: url, fileExtension: url.pathExtension.lowercased()))
        }
        guard !images.isEmpty else { return }
        apply(store) { try store.addBoardImages(item, images: images) }
    }

    func removeBoardImage(_ item: SavedItem, path: String) {
        guard let store else { return }
        do {
            let (updated, removed) = try store.removeBoardImage(item, path: path)
            replace(updated)
            let undo: @MainActor (AppModel) -> Void = { model in
                guard let store = model.store, let current = model.item(id: item.id) else { return }
                model.apply(store) { try store.restoreBoardImage(current, removed: removed) }
            }
            registerUndo("Remove from Board", undo)
            show(Toast(style: .success, message: "Removed from the board", actionTitle: "Undo", action: { [weak self] in
                guard let self else { return }
                if self.undoManager?.undoActionName == "Remove from Board", self.undoManager?.canUndo == true { self.undoManager?.undo() } else { undo(self) }
            }))
            reload()
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t remove that picture. Try again."))
        }
    }

    func setCaption(_ item: SavedItem, path: String, caption: String) {
        guard let store else { return }
        let old = item.save.board?.items.first { $0.file == path }?.caption
        guard (caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : caption) != old else { return }
        apply(store) { try store.setCaption(item, path: path, caption: caption) }
        registerUndo("Caption") { model in
            guard let store = model.store, let current = model.item(id: item.id) else { return }
            model.apply(store) { try store.setCaption(current, path: path, caption: old) }
        }
    }

    // MARK: Results

    func addResults(_ item: SavedItem, from urls: [URL]) {
        guard let store else { return }
        apply(store) { try store.addResults(item, files: urls) }
    }

    func removeResult(_ item: SavedItem, path: String) {
        guard let store else { return }
        do {
            let (updated, removed) = try store.removeResult(item, path: path)
            replace(updated)
            let undo: @MainActor (AppModel) -> Void = { model in
                guard let store = model.store, let current = model.item(id: item.id) else { return }
                model.apply(store) { try store.restoreResult(current, removed: removed) }
            }
            registerUndo("Remove Result", undo)
            show(Toast(style: .success, message: "Removed the result", actionTitle: "Undo", action: { [weak self] in
                guard let self else { return }
                if self.undoManager?.undoActionName == "Remove Result", self.undoManager?.canUndo == true { self.undoManager?.undo() } else { undo(self) }
            }))
            reload()
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t remove that result. Try again."))
        }
    }

    // MARK: Editing a prompt

    /// Done in the prompt editor. Returns false when nothing was written: the file changed
    /// meanwhile (the conflict dialog opens) or the write failed.
    @discardableResult
    func savePromptEdit(_ item: SavedItem, text: String, settings rows: [Save.PromptInfo.Setting], defaults: [String: String], expected: Date?) -> Bool {
        var save = item.save
        var prompt = save.prompt ?? Save.PromptInfo()
        prompt.format = PromptText.formatAfterEdit(current: prompt.textFormat, text: text).rawValue
        prompt.settings = rows
            .map { Save.PromptInfo.Setting(key: $0.key.trimmingCharacters(in: .whitespacesAndNewlines), value: $0.value) }
            .filter { !$0.key.isEmpty }
        let found = PromptText.variables(in: text, format: prompt.textFormat)
        let kept = found.compactMap { variable -> Save.PromptInfo.Variable? in
            guard let value = defaults[variable.key], !value.isEmpty else { return nil }
            return Save.PromptInfo.Variable(name: variable.name, defaultValue: value)
        }
        prompt.variables = kept.isEmpty ? nil : kept
        if prompt.settings?.isEmpty == true { prompt.settings = nil }
        prompt.skill = PromptText.skill(in: text)
        if prompt.skill != nil, prompt.tool == nil { prompt.tool = PromptTool.claude.rawValue }
        save.prompt = prompt
        return writePromptEdit(item, text: text, save: save, expected: expected)
    }

    /// Keep mine in the conflict dialog: the edited text, settings and defaults on top of the
    /// save as it is now, so what changed elsewhere meanwhile (results, the tool, the note,
    /// the counters) stays.
    func keepMine(_ item: SavedItem, text: String, save: Save) {
        let current = self.item(id: item.id) ?? item
        _ = writePromptEdit(current, text: text, save: Self.applyingEdit(of: save, to: current.save), expected: nil)
    }

    /// The fields an edit of a prompt changes, from `edit`, on top of `base`.
    nonisolated static func applyingEdit(of edit: Save, to base: Save) -> Save {
        var save = base
        var prompt = base.prompt ?? Save.PromptInfo()
        prompt.format = edit.prompt?.format
        prompt.settings = edit.prompt?.settings
        prompt.variables = edit.prompt?.variables
        prompt.skill = edit.prompt?.skill
        if prompt.tool == nil { prompt.tool = edit.prompt?.tool }
        save.prompt = prompt
        return save
    }

    private func writePromptEdit(_ item: SavedItem, text: String, save: Save, expected: Date?) -> Bool {
        guard let store else { return false }
        let oldText = store.readSaveText(item)
        let oldSave = item.save
        do {
            let updated = try store.updateText(item, text: text, with: save, expected: expected)
            replace(updated)
            editingPromptID = nil
            if let oldText {
                // Undo puts back the earlier text and the fields Done changed, on top of the
                // save as it is then, and only if the file is still the one Done wrote.
                let written = store.textModificationDate(updated)
                registerUndo("Edit Prompt") { model in
                    guard let store = model.store, let current = model.item(id: item.id) else { return }
                    model.apply(store) {
                        try store.updateText(current, text: oldText, with: AppModel.applyingEdit(of: oldSave, to: current.save), expected: written)
                    }
                }
            }
            reload()
            return true
        } catch LibraryError.changedElsewhere {
            withCVAnimation { dialog = .editConflict(item, text: text, save: save) }
            return false
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save your changes to \u{201C}\(item.title)\u{201D}. Try again."))
            return false
        }
    }

    /// Tool in the inspector: a tool of the table, Other with its own name, or none.
    func setPromptTool(_ item: SavedItem, tool: PromptTool?, name: String? = nil) {
        let old = item.save.prompt
        mutate(item) { save in
            var prompt = save.prompt ?? Save.PromptInfo()
            prompt.tool = tool?.rawValue
            prompt.toolName = tool == .other ? name?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40).description : nil
            save.prompt = prompt
        }
        // Undo puts back the tool alone: the counter and the other fields stay as they are now.
        registerUndo("Tool") { model in
            if let current = model.item(id: item.id) {
                model.mutate(current) { save in
                    var prompt = save.prompt ?? Save.PromptInfo()
                    prompt.tool = old?.tool
                    prompt.toolName = old?.toolName
                    save.prompt = prompt
                }
            }
        }
    }

    func setPromptFormat(_ item: SavedItem, to format: TextFormat) {
        guard let store, item.save.prompt?.textFormat != format else { return }
        let old = item.save.prompt?.textFormat ?? .text
        apply(store) { try store.setFormat(item, to: format) }
        registerUndo("Format") { model in
            guard let store = model.store, let current = model.item(id: item.id) else { return }
            model.apply(store) { try store.setFormat(current, to: old) }
        }
    }

    func setCodeLanguage(_ item: SavedItem, to language: String) {
        guard let store, item.save.code?.language != language else { return }
        let old = item.save.code
        apply(store) { try store.setLanguage(item, to: language) }
        registerUndo("Language") { model in
            guard let store = model.store, let current = model.item(id: item.id), let language = old?.language else { return }
            model.apply(store) { try store.setLanguage(current, to: language) }
            if let source = old?.languageFrom, let again = model.item(id: item.id) { model.mutate(again) { $0.code?.languageFrom = source } }
        }
    }

    /// Change to Code and Change to Prompt, with Undo on the toast.
    func convert(_ item: SavedItem, to kind: SaveKind) {
        guard let store else { return }
        let back = item.kind
        guard apply(store, { try store.convertText(item, to: kind) }) else { return }
        let undo: @MainActor (AppModel) -> Void = { model in
            guard let store = model.store, let current = model.item(id: item.id) else { return }
            model.apply(store) { try store.convertText(current, to: back) }
        }
        let name = kind == .code ? "Change to Code" : "Change to Prompt"
        registerUndo(name, undo)
        show(Toast(style: .success, message: kind == .code ? "Changed to code" : "Changed to a prompt", actionTitle: "Undo", action: { [weak self] in
            guard let self else { return }
            if self.undoManager?.undoActionName == name, self.undoManager?.canUndo == true { self.undoManager?.undo() } else { undo(self) }
        }))
    }

    /// Runs a store change on a save, puts the result in the snapshot and reloads. False, after
    /// saying why, when it failed.
    @discardableResult
    func apply(_ store: LibraryStore, _ change: () throws -> SavedItem) -> Bool {
        do {
            replace(try change())
            reload()
            return true
        } catch {
            showError(Self.message(for: error, otherwise: "Couldn\u{2019}t save that change. Try again."))
            return false
        }
    }
}
