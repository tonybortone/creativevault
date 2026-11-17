import AppKit
import CreativeVaultCore
import SwiftUI

/// A code save in the detail: the existing `CodeBlock`, highlighted in SF Mono with line
/// numbers, and a Wrap lines pill. The whole text (up to 2 MB) is read for Copy; the view
/// draws only the first 2000 lines or 200 KB, so a large file never freezes the window. The
/// text is read and scanned once, off the main thread.
struct CodeSnippetDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var loaded: LoadedText?
    @ViewState private var wraps = false

    private var language: String { item.save.code?.language ?? CodeLanguage.plainText }
    private var fileName: String {
        item.save.code?.fileName ?? (item.save.files?.text as NSString?)?.lastPathComponent ?? "snippet.\(CodeLanguage.extensionFor(language))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Pill(title: "Wrap lines", isSelected: wraps, size: .small) { withCVAnimation { wraps.toggle() } }
                    Spacer()
                }
                if item.save.code?.partial == true {
                    Text("Only the lines on screen were saved. Open the page and copy the whole file to keep it all.")
                        .textStyle(.caption).foregroundStyle(Theme.textSecondary)
                }
                if let loaded {
                    CodeBlock(
                        title: CodeLanguage.languageName(language),
                        fileName: fileName,
                        code: loaded.shown,
                        language: language,
                        showsLineNumbers: !wraps,
                        wraps: wraps,
                        font: CVFonts.systemMono(size: 13),
                        copy: { model.copyCodeSave(item) }
                    )
                    if loaded.cut {
                        HStack(spacing: 12) {
                            Text("Showing the first \(loaded.shownLines.formatted()) of \(loaded.totalLines.formatted()) lines. Click Open Text File to see it all.")
                                .textStyle(.caption).foregroundStyle(Theme.textSecondary)
                            Button("Open Text File") { model.openTextFile(item) }
                                .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                        }
                    }
                    if loaded.hasSecret {
                        Text("This text looks like it holds a secret key. Copy for AI and dragging the card leave it out.")
                            .textStyle(.caption).foregroundStyle(Theme.textSecondary)
                    }
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 120)
                }
            }
        }
        .scrollIndicators(.never)
        // ⌘C with no text selected copies the whole code, as Copy code does.
        .focusable()
        .focusEffectDisabled()
        .onCopyCommand {
            guard let text = loaded?.text else { return [] }
            model.show(Toast(style: .success, message: "Code copied"))
            return [NSItemProvider(object: text as NSString)]
        }
        .task(id: "\(item.id)#\(item.textURL?.path ?? "")#\(model.searchRevision)") {
            guard let store = model.store else { return }
            let item = self.item
            loaded = await Task.detached(priority: .userInitiated) { () -> LoadedText? in
                store.readSaveText(item).map { LoadedText($0, format: nil) }
            }.value
        }
    }
}
