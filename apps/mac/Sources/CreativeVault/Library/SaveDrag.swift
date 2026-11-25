import AppKit
import CoreTransferable
import CreativeVaultCore
import UniformTypeIdentifiers

extension UTType {
    /// A dragged save inside CreativeVault: the ids of the saves, so a drop on a space or a
    /// folder moves them instead of importing a picture as a new save. Declared in the app's
    /// Info.plist (`scripts/package-app.sh`).
    static let creativeVaultSave = UTType(exportedAs: "com.designcheer.creativevault.save")
}

/// The one drag definition for saves. In order of preference: the save ids (for spaces and
/// folders in the app), the text of a prompt or code save (for an AI chat or an editor, with
/// secret keys masked), the picture as PNG (for Figma, Slack, Mail and AI chats), and the
/// save folder (for the Finder). Dragging a selection carries every selected save.
struct SaveDrag: Codable, Transferable {
    var ids: [String]
    /// The picture of the first save, as the PNG other apps get.
    var imageURL: URL?
    /// The folder of the first save, for the Finder.
    var folderURL: URL
    /// The text file of the first save, when it is a prompt or code. Read only when a drop
    /// asks for text, never while the card is drawn.
    var textURL: URL?

    init(items: [SavedItem]) {
        ids = items.map(\.id)
        // A note has no picture: it drops as its Markdown.
        imageURL = items.first.flatMap { $0.kind == .note ? nil : AppModel.peekURL($0) }
        folderURL = items.first?.folderURL ?? URL(fileURLWithPath: "/")
        textURL = items.first.flatMap { [.prompt, .code, .note, .book].contains($0.kind) ? $0.textURL : nil }
    }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .creativeVaultSave)
        DataRepresentation(exportedContentType: .utf8PlainText) { drag in
            guard let url = drag.textURL, let handle = try? FileHandle(forReadingFrom: url) else { throw CocoaError(.fileReadNoSuchFile) }
            defer { try? handle.close() }
            let data = try handle.read(upToCount: Save.Limits.codeText) ?? Data()
            // A drag often lands in an AI chat: secret keys stay behind.
            return Data(SecretText.mask(String(decoding: data, as: UTF8.self)).utf8)
        }
        // Only a prompt, code save, note or book offers text; any other card goes straight to its picture.
        .exportingCondition { $0.textURL != nil }
        DataRepresentation(exportedContentType: .png) { drag in
            guard let url = drag.imageURL, let png = AppModel.pastePNG(url) else { throw CocoaError(.fileReadNoSuchFile) }
            return png
        }
        ProxyRepresentation(exporting: \.folderURL)
    }
}

extension NSItemProvider {
    /// The saves a drag from the grid or list carries, when it is one.
    func loadSaveDrag() async -> SaveDrag? {
        await withCheckedContinuation { continuation in
            _ = loadDataRepresentation(forTypeIdentifier: UTType.creativeVaultSave.identifier) { data, _ in
                continuation.resume(returning: data.flatMap { try? JSONDecoder().decode(SaveDrag.self, from: $0) })
            }
        }
    }
}
