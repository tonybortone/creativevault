import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Card picture")
struct CardArtTests {
    /// The picture area of a card, 16:10.
    let area = CGSize(width: 320, height: 200)

    @Test("a tall page takes 76 percent of the width, starts 16 pt from the top and is cut by the bottom edge")
    func tallPage() {
        let place = CardArt.placement(natural: CGSize(width: 1280, height: 1700), in: area)
        #expect(place.frame.width == 243)
        #expect(place.frame.minY == 16)
        #expect(abs(place.frame.midX - area.width / 2) <= 1, "in the middle, left to right")
        #expect(place.frame.maxY > area.height)
        #expect(place.cutByBottom)
    }

    @Test("a wide strip that cannot reach the bottom sits whole in the middle")
    func wideStrip() {
        let place = CardArt.placement(natural: CGSize(width: 1200, height: 120), in: area)
        #expect(place.frame.width == 243)
        #expect(!place.cutByBottom)
        #expect(abs(place.frame.midY - area.height / 2) <= 1)
        #expect(place.frame.minY >= 0 && place.frame.maxY <= area.height)
    }

    @Test("a small picture never grows past one image pixel per point")
    func smallPicture() {
        let place = CardArt.placement(natural: CGSize(width: 60, height: 40), in: area)
        #expect(place.frame.size == CGSize(width: 120, height: 80))
        #expect(!place.cutByBottom)
    }

    @Test("the same rule at every card size")
    func everySize() {
        for width in [160.0, 230.0, 540.0] {
            let area = CGSize(width: width, height: width * 10 / 16)
            let place = CardArt.placement(natural: CGSize(width: 1280, height: 1700), in: area)
            #expect(abs(place.frame.width - width * CardArt.widthShare) <= 0.5)
            #expect(place.frame.minY == CardArt.topInset)
            #expect(place.cutByBottom)
        }
    }

    @Test("nothing to draw gives no frame")
    func empty() {
        #expect(CardArt.placement(natural: .zero, in: area).frame == .zero)
        #expect(CardArt.placement(natural: CGSize(width: 10, height: 10), in: .zero).frame == .zero)
    }
}

@Suite("Card backdrop")
struct BackdropTests {
    func image(width: Int, height: Int, _ draw: (CGContext) -> Void) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(context)
        return try #require(context.makeImage())
    }

    func fill(_ context: CGContext, _ rect: CGRect, red: CGFloat, green: CGFloat, blue: CGFloat) {
        context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        context.fill(rect)
    }

    /// Red, green and blue of every pixel, the top row first.
    func pixels(_ image: CGImage) throws -> [[(Int, Int, Int)]] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        try #require(drawn)
        return (0..<image.height).map { y in
            (0..<image.width).map { x in
                let index = (y * image.width + x) * 4
                return (Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2]))
            }
        }
    }

    @Test("the backdrop is a tiny copy, 64 pixels wide, whatever the picture's size")
    func tiny() throws {
        let page = try image(width: 1600, height: 1000) { fill($0, CGRect(x: 0, y: 0, width: 1600, height: 1000), red: 1, green: 1, blue: 1) }
        let backdrop = try #require(Backdrop.make(from: page))
        #expect(backdrop.width == 64)
        #expect(backdrop.height == 40)
    }

    @Test("it is a little darker than the picture")
    func darker() throws {
        let white = try image(width: 800, height: 500) { fill($0, CGRect(x: 0, y: 0, width: 800, height: 500), red: 1, green: 1, blue: 1) }
        let rows = try pixels(try #require(Backdrop.make(from: white)))
        for (r, g, b) in rows.joined() {
            #expect(abs(r - 204) <= 2 && abs(g - 204) <= 2 && abs(b - 204) <= 2, "white becomes 80 percent grey")
        }
    }

    @Test("it is blurred: a hard edge becomes a soft ramp, and the borders keep their colour")
    func blurred() throws {
        let halves = try image(width: 1600, height: 1000) {
            fill($0, CGRect(x: 0, y: 0, width: 800, height: 1000), red: 0, green: 0, blue: 0)
            fill($0, CGRect(x: 800, y: 0, width: 800, height: 1000), red: 1, green: 1, blue: 1)
        }
        let row = try pixels(try #require(Backdrop.make(from: halves)))[20].map(\.0)
        #expect(row[1] <= 3, "the left border stays black")
        #expect(row[62] >= 200, "the right border stays light")
        #expect(row[31] > 40 && row[32] < 170, "the middle is a grey between the two")
        #expect(zip(row, row.dropFirst()).allSatisfy { $0 <= $1 }, "one smooth ramp from dark to light")
        let steps = zip(row, row.dropFirst()).map { $1 - $0 }
        #expect((steps.max() ?? 0) < 40, "no hard edge is left")
    }

    @Test("a tall page keeps its top, as the card does")
    func keepsTop() throws {
        // Core Graphics draws from the bottom: the red band is the top 400 pixels.
        let tall = try image(width: 800, height: 4000) {
            fill($0, CGRect(x: 0, y: 0, width: 800, height: 4000), red: 1, green: 1, blue: 1)
            fill($0, CGRect(x: 0, y: 3600, width: 800, height: 400), red: 1, green: 0, blue: 0)
        }
        let backdrop = try #require(Backdrop.make(from: tall))
        #expect(backdrop.width == 64)
        #expect(backdrop.height == 64, "never taller than 64 pixels")
        let rows = try pixels(backdrop)
        let top = rows[2][32]
        let bottom = rows[61][32]
        #expect(top.0 > top.1 + 80, "the top is still red")
        #expect(bottom.1 > 150, "further down it is the page's white")
    }

    @Test("colours come out a little stronger, never washed out")
    func saturated() throws {
        let muted = try image(width: 400, height: 250) { fill($0, CGRect(x: 0, y: 0, width: 400, height: 250), red: 0.6, green: 0.4, blue: 0.4) }
        let (r, g, _) = try pixels(try #require(Backdrop.make(from: muted)))[10][10]
        // Before: 0.6 and 0.4, a gap of 0.2. After: the gap grows by 1.3, then all is 0.8 as bright.
        #expect(abs((r - g) - Int((0.2 * 1.3 * 0.8 * 255).rounded())) <= 3)
    }
}
