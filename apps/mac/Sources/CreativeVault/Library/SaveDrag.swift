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
/// folders in the app), the text of a prompt, code save, note or book (with secret keys masked),
/// the picture as PNG (for apps that read image data), and one file. That file is the save's
/// layers, or a copy of its original picture (an SVG one cleaned), once they are made, else the
/// save folder. With Option held as the drag starts, it is always the folder. Dragging a
/// selection carries every selected save.
///
/// The layers are made ahead of time by warm jobs (`AppModel+DesignExport`): a drag only looks
/// them up and never makes, writes or copies a file, because Chromium apps such as Figma read
/// only real file addresses. Until they are made, a drag gives the folder, as before.
struct SaveDrag: Codable, Transferable {
    var ids: [String]
    /// The picture of the first save, as the PNG other apps get.
    var imageURL: URL?
    /// The folder of the first save.
    var folderURL: URL
    /// The text file of the first save, when it is a prompt or code. Read only when a drop
    /// asks for text, never while the card is drawn.
    var textURL: URL?
    /// The file another app or the Finder gets: the first save's layers or original picture
    /// once made (`DragFileChoice`), else its folder.
    var dropURL: URL

    /// Built as the drag starts, so Option is read at that moment.
    init(items: [SavedItem]) {
        ids = items.map(\.id)
        // A note has no picture: it drops as its Markdown.
        imageURL = items.first.flatMap { $0.kind == .note ? nil : AppModel.peekURL($0) }
        folderURL = items.first?.folderURL ?? URL(fileURLWithPath: "/")
        textURL = items.first.flatMap { [.prompt, .code, .note, .book].contains($0.kind) ? $0.textURL : nil }
        let first = items.first
        dropURL = DragFileChoice.choose(
            kind: first?.kind,
            optionHeld: NSEvent.modifierFlags.contains(.option),
            // Reads the manifest and stats files only: never renders, writes or copies.
            readyFile: first.flatMap { DesignExportCache().readyDragFile(for: $0) },
            folderURL: folderURL)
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
        ProxyRepresentation(exporting: \.dropURL)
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
