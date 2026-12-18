import AppKit
import Foundation

/// What one Copy for AI puts on the clipboard: one item, since chats read only the first. It
/// can hold a file (an animation's video, `public.file-url`), the text (`public.utf8-plain-text`)
/// and a picture (`public.png`), so a single paste in a browser chat or the ChatGPT and Claude
/// apps attaches the file or the picture and a text field still gets the words.
public struct CopyForAIClipboard: Equatable, Sendable {
    public var text: String?
    public var png: Data?
    public var file: URL?

    public init(text: String? = nil, png: Data? = nil, file: URL? = nil) {
        self.text = text
        self.png = png
        self.file = file
    }

    public var isEmpty: Bool { text == nil && png == nil && file == nil }

    /// The types, in the order they are written.
    public var types: [NSPasteboard.PasteboardType] {
        var types: [NSPasteboard.PasteboardType] = []
        if file != nil { types.append(.fileURL) }
        if text != nil { types.append(.string) }
        if png != nil { types.append(.png) }
        return types
    }

    public func item() -> NSPasteboardItem {
        let item = NSPasteboardItem()
        if let file { item.setString(file.absoluteString, forType: .fileURL) }
        if let text { item.setString(text, forType: .string) }
        if let png { item.setData(png, forType: .png) }
        return item
    }

    /// Replaces what the pasteboard holds with this one item. The app writes to
    /// `NSPasteboard.general`; tests write to a pasteboard of their own.
    public func write(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects([item()])
    }
}
