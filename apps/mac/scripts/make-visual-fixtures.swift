// Draws the pictures in Tests/CreativeVaultCoreTests/Fixtures/Visual, used by the colour,
// text and similarity tests. Run from apps/mac:
//   swift scripts/make-visual-fixtures.swift
// Core Graphics and Core Text only, so the pictures are the same on every Mac.
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let folder = URL(fileURLWithPath: "Tests/CreativeVaultCoreTests/Fixtures/Visual", isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let width = 600
let height = 376

func colour(_ hex: String, _ alpha: CGFloat = 1) -> CGColor {
    let value = UInt32(hex.dropFirst(), radix: 16)!
    return CGColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
}

/// Top left origin, like a web page.
func draw(_ name: String, _ body: (CGContext) -> Void) throws {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    body(context)
    let image = context.makeImage()!
    let url = folder.appendingPathComponent(name)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Could not write \(name)") }
    print("wrote \(url.path)")
}

func rect(_ context: CGContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: String, radius: CGFloat = 0) {
    context.setFillColor(colour(fill))
    context.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.fillPath()
}

func text(_ context: CGContext, _ string: String, x: CGFloat, y: CGFloat, size: CGFloat, colour fill: String, bold: Bool = false) {
    let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour(fill),
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
    context.saveGState()
    // Text draws with a bottom left origin: flip back around the baseline.
    context.translateBy(x: x, y: y + size)
    context.scaleBy(x: 1, y: -1)
    context.textPosition = .zero
    CTLineDraw(line, context)
    context.restoreGState()
}

func gradient(_ context: CGContext, _ frame: CGRect, _ from: String, _ to: String, radius: CGFloat = 0, vertical: Bool = false) {
    context.saveGState()
    context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [colour(from), colour(to)] as CFArray, locations: [0, 1])!
    let end = vertical ? CGPoint(x: frame.minX, y: frame.maxY) : CGPoint(x: frame.maxX, y: frame.maxY)
    context.drawLinearGradient(gradient, start: frame.origin, end: end, options: [])
    context.restoreGState()
}

/// A light product hero with an indigo button and an indigo card.
func hero(_ context: CGContext, heading: String, shift: CGFloat, swapColumns: Bool = false) {
    rect(context, 0, 0, 600, 376, "#F7F8F8")
    rect(context, 0, 0, 600, 56, "#FFFFFF")
    rect(context, 32, 20, 16, 16, "#0A0A0A", radius: 8)
    for index in 0..<3 { rect(context, 400 + CGFloat(index) * 60, 24, 44, 8, "#D0D3DA", radius: 4) }
    let textX: CGFloat = swapColumns ? 300 : 40
    let cardX: CGFloat = swapColumns ? 40 : 380
    text(context, heading, x: textX + shift, y: 110, size: 30, colour: "#0A0A0A", bold: true)
    rect(context, textX + shift, 160, 220, 10, "#9AA0AA", radius: 5)
    rect(context, textX + shift, 182, 180, 10, "#9AA0AA", radius: 5)
    rect(context, textX + shift, 220, 120, 40, "#5E6AD2", radius: 20)
    rect(context, textX + 136 + shift, 220, 100, 40, "#E4E6EB", radius: 20)
    gradient(context, CGRect(x: cardX, y: 96, width: 180, height: 220), "#8EA2FF", "#5E6AD2", radius: 18)
}

try draw("hero-indigo-a.png") { hero($0, heading: "Plan and build", shift: 0) }
// Nearly the same capture: three pixels to the right, one word different.
try draw("hero-indigo-b.png") { hero($0, heading: "Plan and build", shift: 3) }
// The same kind of hero, laid out the other way round.
try draw("hero-indigo-c.png") { hero($0, heading: "Ship faster", shift: 0, swapColumns: true) }

// A warm poster: a dusk sky, a sun and dark hills.
try draw("poster-dusk.png") { context in
    gradient(context, CGRect(x: 0, y: 0, width: 600, height: 376), "#FF8A3D", "#E5484D", vertical: true)
    context.setFillColor(colour("#FFD27A"))
    context.fillEllipse(in: CGRect(x: 230, y: 120, width: 140, height: 140))
    context.setFillColor(colour("#2B1B3D"))
    context.move(to: CGPoint(x: 0, y: 376))
    context.addLine(to: CGPoint(x: 0, y: 260))
    context.addCurve(to: CGPoint(x: 600, y: 250), control1: CGPoint(x: 200, y: 180), control2: CGPoint(x: 380, y: 330))
    context.addLine(to: CGPoint(x: 600, y: 376))
    context.fillPath()
}

// A dark pricing table with words to read.
try draw("pricing-dark.png") { context in
    rect(context, 0, 0, 600, 376, "#0A0A0A")
    text(context, "Simple pricing", x: 40, y: 32, size: 28, colour: "#F5F5F5", bold: true)
    for index in 0..<3 {
        let x = 40 + CGFloat(index) * 180
        rect(context, x, 96, 160, 240, "#1C1C1E", radius: 14)
        text(context, ["Hobby", "Pro", "Team"][index], x: x + 16, y: 116, size: 18, colour: "#FFFFFF", bold: true)
        text(context, ["$0", "$20", "$50"][index], x: x + 16, y: 150, size: 26, colour: "#FFFFFF", bold: true)
        rect(context, x + 16, 280, 128, 36, index == 1 ? "#F76B15" : "#3A3A3C", radius: 18)
    }
}

// Words only, for reading text.
try draw("text-get-started.png") { context in
    rect(context, 0, 0, 600, 376, "#FFFFFF")
    text(context, "Get started free", x: 48, y: 110, size: 44, colour: "#111111", bold: true)
    text(context, "No credit card needed", x: 48, y: 190, size: 26, colour: "#444444")
}
