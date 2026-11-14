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
/// folders in the app), the picture as PNG (for Figma, Slack, Mail and AI chats), and the
/// save folder (for the Finder). Dragging a selection carries every selected save.
struct SaveDrag: Codable, Transferable {
    var ids: [String]
    /// The picture of the first save, as the PNG other apps get.
    var imageURL: URL?
    /// The folder of the first save, for the Finder.
    var folderURL: URL

    init(items: [SavedItem]) {
        ids = items.map(\.id)
        imageURL = items.first.flatMap(AppModel.peekURL)
        folderURL = items.first?.folderURL ?? URL(fileURLWithPath: "/")
    }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .creativeVaultSave)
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
