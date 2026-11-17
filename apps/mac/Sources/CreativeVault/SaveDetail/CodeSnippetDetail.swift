import CreativeVaultCore
import SwiftUI

/// A code save in the detail: the existing `CodeBlock`, highlighted in SF Mono with line
/// numbers, and a Wrap lines pill. The whole text (up to 2 MB) is read for Copy; the view
/// draws only the first 2000 lines or 200 KB, so a large file never freezes the window.
struct CodeSnippetDetail: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var text: String?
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
                if let text {
                    let prefix = TextFiles.displayPrefix(text)
                    CodeBlock(
                        title: CodeLanguage.languageName(language),
                        fileName: fileName,
                        code: String(prefix.shown),
                        language: language,
                        showsLineNumbers: !wraps,
                        wraps: wraps,
                        font: CVFonts.systemMono(size: 13),
                        copy: { model.copyCodeSave(item) }
                    )
                    if prefix.cut {
                        HStack(spacing: 12) {
                            Text("Showing the first \(TextFiles.lineCount(String(prefix.shown)).formatted()) of \(prefix.totalLines.formatted()) lines. Click Open Text File to see it all.")
                                .textStyle(.caption).foregroundStyle(Theme.textSecondary)
                            Button("Open Text File") { model.openTextFile(item) }
                                .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                        }
                    }
                    if SecretText.containsSecret(text) {
                        Text("This text looks like it holds a secret key. Copy for AI and dragging the card leave it out.")
                            .textStyle(.caption).foregroundStyle(Theme.textSecondary)
                    }
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 120)
                }
            }
        }
        .scrollIndicators(.never)
        .task(id: "\(item.id)#\(item.textURL?.path ?? "")#\(model.searchRevision)") {
            guard let store = model.store else { return }
            let item = self.item
            text = await Task.detached(priority: .userInitiated) { store.readSaveText(item) }.value
        }
    }
}
