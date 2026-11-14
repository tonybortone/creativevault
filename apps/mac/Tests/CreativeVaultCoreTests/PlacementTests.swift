import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Where a part sits on screenshot.png")
struct PlacementTests {
    func box(_ json: String) throws -> Save.Box {
        try JSONDecoder().decode(Save.Box.self, from: Data(json.utf8))
    }

    @Test("the six placing fields are read by name from the box")
    func reads() throws {
        let placed = try box(#"{"width":300,"height":120,"x":40,"y":-20,"viewportWidth":1280,"viewportHeight":800,"scrollX":0,"scrollY":1500.5}"#)
        let placement = try #require(placed.placement)
        #expect(placement == Save.Box.Placement(x: 40, y: -20, width: 300, height: 120, viewportWidth: 1280, viewportHeight: 800, scrollX: 0, scrollY: 1500.5))
        // The fields stay in extras, so the save writes back unchanged.
        let again = try box(String(decoding: JSONEncoder().encode(placed), as: UTF8.self))
        #expect(again.placement == placement)
    }

    @Test("an older save, a page save or a box missing one field has no placement")
    func missing() throws {
        #expect(try box(#"{"width":300,"height":120}"#).placement == nil)
        #expect(try box(#"{"width":300,"height":120,"x":40,"y":20,"viewportWidth":1280,"viewportHeight":800,"scrollX":0}"#).placement == nil)
        #expect(try box(#"{"width":300,"height":120,"x":"40","y":20,"viewportWidth":1280,"viewportHeight":800,"scrollX":0,"scrollY":0}"#).placement == nil)
        #expect(try box(#"{"width":300,"height":120,"x":40,"y":20,"viewportWidth":0,"viewportHeight":800,"scrollX":0,"scrollY":0}"#).placement == nil)
    }

    @Test("the outline is the box times the screenshot's scale, clipped to the image")
    func outline() throws {
        let placement = Save.Box.Placement(x: 40, y: -20, width: 300, height: 120, viewportWidth: 1280, viewportHeight: 800, scrollX: 0, scrollY: 0)
        // A Retina capture: 2560 pixels wide for a 1280 px window.
        let image = CGSize(width: 2560, height: 1600)
        #expect(placement.outline(imageWidth: image.width) == CGRect(x: 80, y: -40, width: 600, height: 240))
        #expect(placement.visibleOutline(imageSize: image) == CGRect(x: 80, y: 0, width: 600, height: 200))
        // At 150 % browser zoom on Retina the scale is 3.
        #expect(placement.outline(imageWidth: 3840) == CGRect(x: 120, y: -60, width: 900, height: 360))
        // Entirely off the visible page: nothing to draw.
        let below = Save.Box.Placement(x: 0, y: 900, width: 100, height: 50, viewportWidth: 1280, viewportHeight: 800, scrollX: 0, scrollY: 0)
        #expect(below.visibleOutline(imageSize: image) == nil)
    }

    @Test("a placed save's main picture is never the page screenshot")
    func mainPicture() throws {
        let files = Save.Files(preview: "preview.webp", screenshot: "screenshot.png")
        var save = Save(id: "01PLACE00000000000000000001", kind: .section, title: "Hero", source: .init(url: "https://linear.app", domain: "linear.app"), space: "inbox", createdAt: Date(), files: files)
        save.box = try box(#"{"width":300,"height":120,"x":40,"y":20,"viewportWidth":1280,"viewportHeight":800,"scrollX":0,"scrollY":0}"#)
        let folder = URL(fileURLWithPath: "/tmp/save")
        let item = SavedItem(save: save, folderURL: folder, spaceFolder: "inbox")
        #expect(item.previewURL?.lastPathComponent == "preview.webp")
        #expect(item.pageScreenshotURL?.lastPathComponent == "screenshot.png")
        #expect(item.placement != nil)

        save.files = Save.Files(screenshot: "screenshot.png")
        #expect(SavedItem(save: save, folderURL: folder, spaceFolder: "inbox").previewURL == nil)
        save.box = Save.Box(width: 300, height: 120)
        // An older save: its screenshot was the part itself.
        #expect(SavedItem(save: save, folderURL: folder, spaceFolder: "inbox").previewURL?.lastPathComponent == "screenshot.png")
    }
}
