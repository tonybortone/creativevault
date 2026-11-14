import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Preview layout")
struct PreviewLayoutTests {
    let card = CGSize(width: 240, height: 140)
    let stage = CGSize(width: 640, height: 520)

    @Test("a tiny icon grows to a readable size, at most twice its natural size")
    func tinyGrows() {
        let icon = PreviewFit.naturalSize(pixels: CGSize(width: 48, height: 48))
        #expect(icon == CGSize(width: 24, height: 24))
        #expect(PreviewFit.size(natural: icon, available: stage, readableLongSide: 260) == CGSize(width: 48, height: 48))
        let button = CGSize(width: 120, height: 40)
        #expect(PreviewFit.size(natural: button, available: card, readableLongSide: 120) == button)
        #expect(PreviewFit.size(natural: button, available: stage, readableLongSide: 200) == CGSize(width: 200, height: 67))
    }

    @Test("wide and tall things shrink to fit whole, never cropped")
    func fitsWhole() {
        let nav = CGSize(width: 1440, height: 64)
        let shownNav = PreviewFit.size(natural: nav, available: card, readableLongSide: 120)
        #expect(shownNav.width == 240)
        #expect(shownNav.height <= card.height)
        let tall = CGSize(width: 400, height: 4000)
        let shownTall = PreviewFit.size(natural: tall, available: card, readableLongSide: 120)
        #expect(shownTall.height == 140)
        #expect(shownTall.width == 14)
        let square = CGSize(width: 800, height: 800)
        #expect(PreviewFit.size(natural: square, available: card, readableLongSide: 120) == CGSize(width: 140, height: 140))
    }

    @Test("a much taller page scrolls in the detail, a normal one does not")
    func scrolling() {
        #expect(PreviewFit.scrolls(natural: CGSize(width: 720, height: 4500), available: stage))
        #expect(!PreviewFit.scrolls(natural: CGSize(width: 720, height: 900), available: stage))
        #expect(!PreviewFit.scrolls(natural: CGSize(width: 40, height: 300), available: stage))
        #expect(PreviewFit.scrollingSize(natural: CGSize(width: 720, height: 4500), width: 640, readableLongSide: 200) == CGSize(width: 640, height: 4000))
        #expect(PreviewFit.scrollingSize(natural: CGSize(width: 300, height: 3000), width: 640, readableLongSide: 200) == CGSize(width: 300, height: 3000))
    }

    @Test("nothing to draw gives no size")
    func empty() {
        #expect(PreviewFit.size(natural: .zero, available: stage, readableLongSide: 100) == .zero)
        #expect(PreviewFit.size(natural: CGSize(width: 10, height: 10), available: .zero, readableLongSide: 100) == .zero)
    }

    func image(_ draw: (CGContext) -> Void) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(context)
        return try #require(context.makeImage())
    }

    @Test("a logo on a clear background is cut out; an opaque or rounded section is not")
    func cutOut() throws {
        let logo = ImageTraits.measure(try image { $0.setFillColor(CGColor(gray: 0, alpha: 1)); $0.fill(CGRect(x: 16, y: 16, width: 32, height: 32)) })
        #expect(logo.isCutOut)
        #expect((logo.luminance ?? 1) < 0.05)
        #expect(logo.needsBacking(onCanvasLuminance: 0.01))
        #expect(!logo.needsBacking(onCanvasLuminance: 0.96))

        let section = ImageTraits.measure(try image {
            $0.setFillColor(CGColor(gray: 1, alpha: 1))
            $0.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 64, height: 64), cornerWidth: 6, cornerHeight: 6, transform: nil))
            $0.fillPath()
        })
        #expect(!section.isCutOut)
        #expect(!section.needsBacking(onCanvasLuminance: 0.96))

        let white = ImageTraits.measure(try image { $0.setFillColor(CGColor(gray: 1, alpha: 1)); $0.fill(CGRect(x: 8, y: 8, width: 40, height: 40)) })
        #expect(white.isCutOut)
        #expect(white.needsBacking(onCanvasLuminance: 0.96))
        #expect(!white.needsBacking(onCanvasLuminance: 0.01))

        let nothing = ImageTraits.measure(try image { _ in })
        #expect(nothing.luminance == nil)
        #expect(!nothing.needsBacking(onCanvasLuminance: 0.5))
    }
}
