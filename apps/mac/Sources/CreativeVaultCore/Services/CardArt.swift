import CoreGraphics
import Foundation

/// Where a save's picture sits in the picture area of its card: sharp, on a blurred copy of
/// itself (`Backdrop`). It takes `widthShare` of the area's width, starts `topInset` from the
/// top and, when it is tall, runs past the bottom edge, which cuts it. A picture too short to
/// reach the bottom sits whole in the middle instead. No SwiftUI here, so the rule is tested
/// on its own.
public enum CardArt {
    /// How much of the area's width the picture takes.
    public static let widthShare: CGFloat = 0.76
    /// From the top of the area to the top of a tall picture.
    public static let topInset: CGFloat = 16

    public struct Placement: Equatable, Sendable {
        /// In the area's own coordinates, from its top left corner.
        public var frame: CGRect
        /// The picture runs past the bottom edge: only its top corners are round.
        public var cutByBottom: Bool

        public init(frame: CGRect, cutByBottom: Bool) {
            self.frame = frame
            self.cutByBottom = cutByBottom
        }
    }

    /// The picture's frame for its natural size (half its pixels) in an area of this size.
    public static func placement(natural: CGSize, in area: CGSize) -> Placement {
        guard natural.width > 0, natural.height > 0, area.width > 0, area.height > 0 else {
            return Placement(frame: .zero, cutByBottom: false)
        }
        // Never past one image pixel per point, so a small picture stays sharp.
        let width = min(area.width * widthShare, natural.width * PreviewFit.maxUpscale).rounded()
        let height = max(1, (width * natural.height / natural.width).rounded())
        let x = ((area.width - width) / 2).rounded()
        if topInset + height >= area.height {
            return Placement(frame: CGRect(x: x, y: topInset, width: width, height: height), cutByBottom: true)
        }
        return Placement(frame: CGRect(x: x, y: ((area.height - height) / 2).rounded(), width: width, height: height), cutByBottom: false)
    }

    /// An animation's recording sits whole, never cut: in the middle, at most `widthShare` of
    /// the area's width, with at least `topInset` above and below it, and never past one image
    /// pixel per point. A tall or square recording shrinks to the area's height instead of
    /// running past the bottom edge.
    public static func wholePlacement(natural: CGSize, in area: CGSize) -> Placement {
        guard natural.width > 0, natural.height > 0, area.width > 0, area.height > 0 else {
            return Placement(frame: .zero, cutByBottom: false)
        }
        let room = CGSize(width: area.width * widthShare, height: max(1, area.height - 2 * topInset))
        let scale = min(room.width / natural.width, room.height / natural.height, PreviewFit.maxUpscale)
        let width = max(1, (natural.width * scale).rounded())
        let height = max(1, (natural.height * scale).rounded())
        let frame = CGRect(x: ((area.width - width) / 2).rounded(), y: ((area.height - height) / 2).rounded(), width: width, height: height)
        return Placement(frame: frame, cutByBottom: false)
    }
}

/// The soft backdrop behind a card's picture: a tiny copy of the picture, blurred, a little
/// more saturated and a little darker. It is made once, from a copy that is already small,
/// and the card scales it up, so the grid never blurs a full size picture while it scrolls.
/// Plain arithmetic on at most 64 by 64 pixels: no Core Image, the same result on every Mac.
public enum Backdrop {
    /// The tiny copy's width in pixels.
    public static let width = 64
    /// Its greatest height: only the top of a tall page shows behind the picture.
    public static let maxHeight = 64
    /// Three box blurs of this radius come close to a Gaussian blur of 4.5 pixels, which at
    /// this size is the 22 pt blur of the design on a card.
    static let blurRadius = 4
    static let blurPasses = 3
    static let saturation = 1.3
    static let brightness = 0.8

    /// The backdrop of a picture, or nil when there is nothing to draw.
    public static func make(from image: CGImage) -> CGImage? {
        guard image.width > 0, image.height > 0 else { return nil }
        let width = Self.width
        let wholeHeight = max(1, Int((Double(image.height) * Double(width) / Double(image.width)).rounded()))
        let height = min(wholeHeight, maxHeight)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.noneSkipLast.rawValue
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info) else { return false }
            context.interpolationQuality = .medium
            // The picture's top stays; a tall page is cut at the bottom, as the card cuts it.
            context.draw(image, in: CGRect(x: 0, y: height - wholeHeight, width: width, height: wholeHeight))
            return true
        }
        guard drawn else { return nil }

        var channels = (0..<3).map { channel in
            (0..<(width * height)).map { Double(pixels[$0 * 4 + channel]) / 255 }
        }
        for index in channels.indices {
            for _ in 0..<blurPasses { boxBlur(&channels[index], width: width, height: height, radius: blurRadius) }
        }
        for pixel in 0..<(width * height) {
            let (r, g, b) = (channels[0][pixel], channels[1][pixel], channels[2][pixel])
            let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
            for (channel, value) in [r, g, b].enumerated() {
                let vivid = luminance + (value - luminance) * saturation
                pixels[pixel * 4 + channel] = UInt8((min(1, max(0, vivid)) * brightness * 255).rounded())
            }
            pixels[pixel * 4 + 3] = 255
        }
        return pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info)?.makeImage()
        }
    }

    /// One box blur, across then down. Past an edge the edge pixel repeats, so the borders
    /// keep their colour instead of fading to black.
    private static func boxBlur(_ channel: inout [Double], width: Int, height: Int, radius: Int) {
        let window = Double(radius * 2 + 1)
        var across = channel
        for y in 0..<height {
            for x in 0..<width {
                var sum = 0.0
                for step in -radius...radius { sum += channel[y * width + min(max(x + step, 0), width - 1)] }
                across[y * width + x] = sum / window
            }
        }
        for y in 0..<height {
            for x in 0..<width {
                var sum = 0.0
                for step in -radius...radius { sum += across[min(max(y + step, 0), height - 1) * width + x] }
                channel[y * width + x] = sum / window
            }
        }
    }
}
