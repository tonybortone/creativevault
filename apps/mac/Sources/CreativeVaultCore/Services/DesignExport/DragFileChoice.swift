import Foundation

/// Which file a drag of a save hands to another app or the Finder: the save's layers, or its
/// original picture, once a warm job made them, else the save folder. With Option held as the
/// drag starts it is always the folder, as before. Only the kinds that offer a drag file get
/// anything but the folder.
public enum DragFileChoice {
    public static func choose(kind: SaveKind?, optionHeld: Bool, readyFile: URL?, folderURL: URL) -> URL {
        guard !optionHeld, let kind, DesignExport.dragKinds.contains(kind), let readyFile else { return folderURL }
        return readyFile
    }
}
