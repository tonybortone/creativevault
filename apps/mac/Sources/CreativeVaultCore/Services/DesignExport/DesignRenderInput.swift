import CoreGraphics
import Foundation

/// What the offscreen render of one save needs: its code, the viewport it ran in, the width to
/// hold the part at and where a page stops.
public struct DesignRenderInput: Sendable, Equatable {
    /// `files.html`, read with the same 4 MB limit as the Live tab.
    public var html: String
    /// `files.css`.
    public var css: String?
    /// In CSS pixels.
    public var viewport: CGSize
    /// The part's captured width, or nil to keep its own.
    public var forceWidth: Double?
    public var page: Bool
    /// In CSS pixels: the walk stops here.
    public var cutHeight: Double

    public static let maxFileBytes = 4 * 1024 * 1024

    public init(html: String, css: String?, viewport: CGSize, forceWidth: Double?, page: Bool, cutHeight: Double) {
        self.html = html
        self.css = css
        self.viewport = viewport
        self.forceWidth = forceWidth
        self.page = page
        self.cutHeight = cutHeight
    }

    /// The render for a save. A section with a placement renders in its page's viewport, so
    /// media queries match. Without one, and for Motion saves, at least 1280 wide. A page at its
    /// own width, cut where its screenshot ends. `screenshotPixelSize` is the pixel size of the
    /// page screenshot, when there is one.
    public static func make(item: SavedItem, html: String, css: String?, screenshotPixelSize: CGSize?) -> DesignRenderInput {
        let save = item.save
        let boxWidth = save.box?.width.flatMap { $0 > 0 ? $0 : nil }
        var viewport = CGSize(width: 1280, height: 900)
        var forceWidth = boxWidth
        var page = false
        var cut = DesignWalker.maxCutHeight
        switch item.kind {
        case .page:
            page = true
            forceWidth = nil
            let width = boxWidth ?? 1280
            viewport = CGSize(width: Double(LiveDocument.clamp(Int(width.rounded()))), height: 900)
            if let size = screenshotPixelSize, size.width > 0 {
                cut = min(DesignWalker.maxCutHeight, size.height / (size.width / width))
            }
        case .motion:
            viewport = CGSize(width: Double(LiveDocument.clamp(Int(max(boxWidth ?? 0, 1280).rounded()))), height: 900)
        default:
            if let placement = item.placement {
                viewport = CGSize(width: Double(LiveDocument.clamp(Int(placement.viewportWidth.rounded()))), height: max(1, placement.viewportHeight))
            } else {
                viewport = CGSize(width: Double(max(LiveDocument.capturedWidth(save), 1280)), height: 900)
            }
        }
        return DesignRenderInput(html: html, css: css, viewport: viewport, forceWidth: forceWidth, page: page, cutHeight: cut)
    }
}
