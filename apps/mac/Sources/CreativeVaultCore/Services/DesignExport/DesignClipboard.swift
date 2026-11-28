import AppKit
import Foundation

/// What Copy for Figma and Copy for Webflow put on the clipboard. Each is one pasteboard item,
/// written for this Mac only, so Universal Clipboard never sends a large SVG or JSON to other
/// devices. The two are never written together: two items in one write would join their
/// plain text in a browser.
public enum DesignClipboard {
    /// Chromium's type for a web page's own clipboard types.
    public static let chromiumType = NSPasteboard.PasteboardType("org.chromium.web-custom-data")
    /// Firefox's type for the same. Untested in a live Firefox.
    public static let firefoxType = NSPasteboard.PasteboardType("org.mozilla.custom-clipdata")
    /// The web clipboard type the Webflow Designer reads.
    public static let webflowMIME = "application/json"

    /// Copy for Figma: the SVG markup as plain text and nothing else. No PNG and no
    /// `public.svg-image`, so a paste handler cannot pick a picture instead of the layers.
    public static func figmaItem(svg: String) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(svg, forType: .string)
        return item
    }

    /// Copy for Webflow: the XscpData JSON as `application/json` in Chromium's and Firefox's
    /// custom data, and as plain text.
    public static func webflowItem(json: String) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setData(WebCustomData.chromium([(webflowMIME, json)]), forType: chromiumType)
        item.setData(WebCustomData.firefox([(webflowMIME, json)]), forType: firefoxType)
        item.setString(json, forType: .string)
        return item
    }

    /// Replaces what the pasteboard holds with one item, for this Mac only. The app writes to
    /// `NSPasteboard.general`; tests write to a pasteboard of their own.
    @discardableResult
    public static func write(_ item: NSPasteboardItem, to pasteboard: NSPasteboard) -> Bool {
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        return pasteboard.writeObjects([item])
    }

    /// The Webflow JSON a Chromium browser would read from the pasteboard, or nil.
    public static func webflowJSON(on pasteboard: NSPasteboard) -> String? {
        guard let data = pasteboard.pasteboardItems?.first?.data(forType: chromiumType) else { return nil }
        return WebCustomData.chromiumValue(data, type: webflowMIME)
    }
}
