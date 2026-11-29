import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import CreativeVaultCore

@Suite("Images for layers")
struct DesignImagesTests {
    private func layout(width: Double, height: Double, boxShadow: String? = nil, origin: [Double] = [0, 0]) -> DesignLayout {
        var root = DesignLayout.Element(tag: "section", r: [0, 0, width, height])
        if let boxShadow { root.s["box-shadow"] = boxShadow }
        return DesignLayout(size: [width, height], origin: origin, viewport: [1280, 900], root: root)
    }

    @Test("a placed part at device scale 2: each quarter crops and averages to its colour")
    func placedQuadrants() throws {
        let folder = try DesignFixtures.tempFolder()
        // The page screenshot: a 200 by 100 CSS viewport at scale 2, the part filling it.
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 400, height: 200), to: folder.appendingPathComponent("screenshot.png"))
        let item = DesignFixtures.save(folder: folder, files: .init(screenshot: "screenshot.png"),
                                       box: DesignFixtures.placedBox(x: 0, y: 0, width: 200, height: 100, viewportWidth: 200, viewportHeight: 100))
        let crops = CropSources(item: item, layout: layout(width: 200, height: 100))
        #expect(crops.sources.count == 1)
        #expect(crops.sources.first?.scale == 2)
        #expect(!crops.cropsUntrusted && crops.k == 1)
        let quarters: [(CGRect, RGBA)] = [
            (CGRect(x: 10, y: 10, width: 80, height: 30), RGBA(r: 1, g: 0, b: 0)),
            (CGRect(x: 110, y: 10, width: 80, height: 30), RGBA(r: 0, g: 1, b: 0)),
            (CGRect(x: 10, y: 60, width: 80, height: 30), RGBA(r: 0, g: 0, b: 1)),
            (CGRect(x: 110, y: 60, width: 80, height: 30), RGBA(r: 1, g: 1, b: 1)),
        ]
        for (rect, colour) in quarters {
            let crop = try #require(crops.crop(rect))
            #expect(crop.width == 160 && crop.height == 60)
            #expect(DesignFixtures.close(crops.averageColour(rect), colour))
        }
        #expect(crops.crop(CGRect(x: 150, y: 50, width: 100, height: 100)) == nil) // out of bounds
        #expect(crops.part == CGSize(width: 200, height: 100))
    }

    @Test("the picture of a whole part: from the preview inside its pad, else the part of the screenshot that is there")
    func wholePicture() throws {
        let preview = CropSource(image: DesignFixtures.quadrants(width: 240, height: 140), scale: 2, origin: CGPoint(x: 10, y: 10), kind: .preview)
        let full = try #require(CropSources(sources: [preview]).picture(size: CGSize(width: 100, height: 50)))
        #expect(full.rect == CGRect(x: 0, y: 0, width: 100, height: 50))
        #expect(full.image.width == 200 && full.image.height == 100)
        // Saved scrolled: the part starts 40 px above the window, which shows its other 60.
        let shot = CropSource(image: DesignFixtures.quadrants(width: 300, height: 200), scale: 1, origin: CGPoint(x: 20, y: -40), kind: .screenshot)
        let lower = try #require(CropSources(sources: [shot]).picture(size: CGSize(width: 100, height: 100)))
        #expect(lower.rect == CGRect(x: 0, y: 40, width: 100, height: 60))
        #expect(lower.image.width == 100 && lower.image.height == 60)
        // Less than half of the part in the picture: none.
        let edge = CropSource(image: DesignFixtures.quadrants(width: 300, height: 200), scale: 1, origin: CGPoint(x: 20, y: 160), kind: .screenshot)
        #expect(CropSources(sources: [edge]).picture(size: CGSize(width: 100, height: 100)) == nil)
        #expect(CropSources(sources: [preview]).picture(size: .zero) == nil)
    }

    @Test("a placement offsets the part on the page screenshot")
    func placementOffset() throws {
        let folder = try DesignFixtures.tempFolder()
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 400, height: 200), to: folder.appendingPathComponent("screenshot.png"))
        // The part is the bottom right quarter of the visible page.
        let item = DesignFixtures.save(folder: folder, files: .init(screenshot: "screenshot.png"),
                                       box: DesignFixtures.placedBox(x: 100, y: 50, width: 100, height: 50, viewportWidth: 200, viewportHeight: 100))
        let crops = CropSources(item: item, layout: layout(width: 100, height: 50))
        #expect(DesignFixtures.close(crops.averageColour(CGRect(x: 10, y: 10, width: 80, height: 30)), RGBA.white))
        // Just outside the part's top left corner is the page: here the red quarter.
        #expect(DesignFixtures.close(crops.pageBackground(layout(width: 100, height: 50)), RGBA(r: 1, g: 0, b: 0)))
    }

    @Test("the preview with its shadow pad is the first source, and a cut one is skipped")
    func previewSource() throws {
        let folder = try DesignFixtures.tempFolder()
        let shadow = "rgba(0, 0, 0, 0.1) 0px 4px 12px 0px" // pad 12 across, 16 down
        // Part 176 by 68 plus the pad: 200 by 100 CSS, at scale 2.
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 400, height: 200), to: folder.appendingPathComponent("preview.png"))
        let item = DesignFixtures.save(folder: folder, files: .init(preview: "preview.png"), box: Save.Box(width: 176, height: 68))
        let crops = CropSources(item: item, layout: layout(width: 176, height: 68, boxShadow: shadow))
        let preview = try #require(crops.sources.first)
        #expect(preview.kind == .preview)
        #expect(preview.scale == 2 && preview.origin == CGPoint(x: 12, y: 16))
        // The part's top left is 12, 16 CSS px into the red quarter.
        #expect(DesignFixtures.close(crops.averageColour(CGRect(x: 0, y: 0, width: 20, height: 10)), RGBA(r: 1, g: 0, b: 0)))

        // A preview cut by the window does not match the part plus its pad.
        let cut = DesignFixtures.save(folder: folder, files: .init(preview: "preview.png"), box: Save.Box(width: 176, height: 120))
        #expect(CropSources(item: cut, layout: layout(width: 176, height: 120, boxShadow: shadow)).sources.allSatisfy { $0.kind != .preview })
        #expect(PreviewGeometry.previewFits(pixelSize: CGSize(width: 400, height: 200), cssWidth: 200, cssHeight: 100))
        #expect(!PreviewGeometry.previewFits(pixelSize: CGSize(width: 400, height: 210), cssWidth: 200, cssHeight: 100))
    }

    @Test("an older save without placement uses its screenshot as the part when the shapes agree")
    func unplacedScreenshot() throws {
        let folder = try DesignFixtures.tempFolder()
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 300, height: 150), to: folder.appendingPathComponent("screenshot.png"))
        let item = DesignFixtures.save(folder: folder, files: .init(screenshot: "screenshot.png"), box: Save.Box(width: 200, height: 100))
        let crops = CropSources(item: item, layout: layout(width: 200, height: 100))
        let source = try #require(crops.sources.first)
        #expect(source.kind == .screenshot && source.origin == .zero && source.scale == 1.5)
        let other = DesignFixtures.save(folder: folder, files: .init(screenshot: "screenshot.png"), box: Save.Box(width: 200, height: 160))
        #expect(CropSources(item: other, layout: layout(width: 200, height: 160)).sources.isEmpty)
    }

    @Test("without a box, the layout's own size stands in")
    func missingBox() throws {
        let folder = try DesignFixtures.tempFolder()
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 200, height: 100), to: folder.appendingPathComponent("screenshot.png"))
        let item = DesignFixtures.save(folder: folder, files: .init(screenshot: "screenshot.png"), box: nil)
        let crops = CropSources(item: item, layout: layout(width: 400, height: 200))
        #expect(crops.sources.first?.scale == 0.5)
        #expect(!crops.cropsUntrusted && crops.k == 1)
    }

    @Test("heights within 15% map in proportion, and beyond that no crop is trusted")
    func drift() throws {
        #expect(FitCheck.k(boxHeight: 110, layoutHeight: 100, page: false) == 1.1)
        #expect(FitCheck.k(boxHeight: 86, layoutHeight: 100, page: false) == 0.86)
        #expect(FitCheck.k(boxHeight: 140, layoutHeight: 100, page: false) == nil)
        #expect(FitCheck.k(boxHeight: 60, layoutHeight: 100, page: false) == nil)
        #expect(FitCheck.k(boxHeight: 60, layoutHeight: 100, page: true) == 1)

        let folder = try DesignFixtures.tempFolder()
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 400, height: 200), to: folder.appendingPathComponent("screenshot.png"))
        // The part is 100 CSS px tall on the page, the render 90: y maps by 10/9.
        let item = DesignFixtures.save(folder: folder, files: .init(screenshot: "screenshot.png"),
                                       box: DesignFixtures.placedBox(x: 0, y: 0, width: 200, height: 100, viewportWidth: 200, viewportHeight: 100))
        let crops = CropSources(item: item, layout: layout(width: 200, height: 90))
        #expect(abs(crops.k - 100.0 / 90) < 0.0001)
        let lower = try #require(crops.crop(CGRect(x: 0, y: 45, width: 100, height: 45)))
        #expect(lower.height == 100) // 45 CSS px times k times 2
        #expect(DesignFixtures.close(crops.averageColour(CGRect(x: 10, y: 50, width: 80, height: 30)), RGBA(r: 0, g: 0, b: 1)))

        let area = CropSources(item: item, layout: layout(width: 200, height: 180))
        #expect(area.cropsUntrusted)
    }

    @Test("transparent corners are drawn over the page colour before JPEG")
    func flattensAlpha() throws {
        let image = DesignFixtures.quadrants(width: 40, height: 40, alpha: true)
        let jpeg = try #require(ImageFiles.jpeg(image, quality: 0.95, background: RGBA(r: 0, g: 1, b: 0), maxPixelSide: 4096))
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(decoded.alphaInfo == .none || decoded.alphaInfo == .noneSkipLast || decoded.alphaInfo == .noneSkipFirst)
        #expect(DesignFixtures.close(DesignFixtures.pixel(decoded, x: 1, y: 1), RGBA(r: 0, g: 1, b: 0), tolerance: 20 / 255))
        let small = try #require(ImageFiles.jpeg(DesignFixtures.quadrants(width: 400, height: 200), quality: 0.85, background: .white, maxPixelSide: 100))
        let smallSource = try #require(CGImageSourceCreateWithData(small as CFData, nil))
        let smallImage = try #require(CGImageSourceCreateImageAtIndex(smallSource, 0, nil))
        #expect(smallImage.width == 100 && smallImage.height == 50)
    }

    @Test("a stitched page screenshot decodes at one image pixel per CSS pixel")
    func pageAtOneX() throws {
        let folder = try DesignFixtures.tempFolder()
        try DesignFixtures.writePNG(DesignFixtures.quadrants(width: 800, height: 3000), to: folder.appendingPathComponent("screenshot.png"))
        let item = DesignFixtures.save(kind: .page, folder: folder, files: .init(preview: "screenshot.png", screenshot: "screenshot.png"), box: Save.Box(width: 400, height: 1500))
        let crops = CropSources(item: item, layout: layout(width: 400, height: 1500, origin: [0, 0]))
        let source = try #require(crops.sources.first)
        #expect(crops.sources.count == 1) // pages have no preview source
        #expect(source.image.width == 400 && source.image.height == 1500)
        #expect(source.scale == 1)
        #expect(!crops.cropsUntrusted)
        #expect(DesignFixtures.close(crops.averageColour(CGRect(x: 250, y: 900, width: 100, height: 100)), RGBA.white))
        // Its picture is the page as saved, from the screenshot's top left corner.
        #expect(crops.part == CGSize(width: 400, height: 1500))
        #expect(crops.pictureOrigin == .zero)
    }

    @Test("pictures decode by skipping pixels: a power of two up to 8 that still covers the size asked for")
    func subsampling() {
        let page = CGSize(width: 2880, height: 16000)
        #expect(ImageFiles.subsampleFactor(pixelSize: page, maxPixelSize: 8000) == 2)
        #expect(ImageFiles.subsampleFactor(pixelSize: page, maxPixelSize: 16000) == 1)
        #expect(ImageFiles.subsampleFactor(pixelSize: page, maxPixelSize: 20000) == 1)
        #expect(ImageFiles.subsampleFactor(pixelSize: page, maxPixelSize: 3000) == 4)
        #expect(ImageFiles.subsampleFactor(pixelSize: page, maxPixelSize: 100) == 8)
        #expect(ImageFiles.subsampleFactor(pixelSize: CGSize(width: 3000, height: 1000), maxPixelSize: 2000) == 1)
        #expect(ImageFiles.subsampleFactor(pixelSize: CGSize(width: 100, height: 100), maxPixelSize: 0) == 1)
    }

    @Test("the page colour comes from the save's own body first")
    func pageBackground() {
        var layout = layout(width: 10, height: 10)
        layout.backdrop = "rgb(9, 9, 11)"
        #expect(CropSources(sources: []).pageBackground(layout).hex == "#09090B")
        layout.backdrop = nil
        #expect(CropSources(sources: []).pageBackground(layout) == .white)
    }
}
