import AppKit
import CreativeVaultCore
@testable import CreativeVaultRender
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import WebKit

/// A look at the layers next to the page they came from. Runs only with `CV_VISUAL_DIR` set:
/// it writes, for each case, the render of the saved code, the layered SVG drawn by WebKit, and
/// both side by side with their difference, so a person can check that boxes, text and images
/// line up. The mean difference is printed too.
@Suite("Visual check", .serialized, .enabled(if: ProcessInfo.processInfo.environment["CV_VISUAL_DIR"] != nil))
@MainActor
struct VisualCheckTests {
    /// Its own renderer: snapshots read the web view after a job, so no other suite may load a
    /// document into it in between.
    static let renderer = DesignRenderer(rules: RenderSupport.rules)

    static var out: URL {
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CV_VISUAL_DIR"] ?? NSTemporaryDirectory(), isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("sample saves: the render and its layers", .timeLimit(.minutes(2)))
    func samples() async throws {
        let cases = [
            ("linear-hero", "inspiration/2026-11-13-linear-hero-01M7A4EEC0M9S346Q3D25VT4F5"),
            ("pricing-table", "clients/2026-11-12-pricing-table-01M788Y4W0SS6YS3C4DWA7N360"),
            ("floating-nav", "inspiration/heroes/2026-11-13-floating-nav-01M79RDXP0V37E3S3E28JT97KB"),
        ]
        for (name, folder) in cases {
            let item = try RenderSupport.sample(folder)
            let layout = try await Self.renderer.layout(try RenderSupport.sampleInput(item))
            let render = try await snapshotPart(layout)
            let result = try LayeredSVG.make(item: item, layout: layout)
            try await compare(name, reference: render, svg: result.svg, size: CGSize(width: layout.width, height: layout.height))
        }
    }

    @Test("parts with pictures, placed on a page screenshot: crops land on their boxes", .timeLimit(.minutes(2)))
    func photos() async throws {
        for (name, force) in [("card", 322.0), ("rounded-clip", 0), ("area-mismatch", 448)] {
            let (html, css) = try RenderSupport.fixture(name)
            // The page as it looked: the same code with its pictures in place.
            let shown = html.replacingOccurrences(of: #"src="https://example\.com/[^"]+""#, with: "src=\"\(Self.photo)\"", options: .regularExpression)
            let viewport = CGSize(width: 1280, height: 900)
            let pageInput = DesignRenderInput(html: shown, css: css, viewport: viewport, forceWidth: force > 0 ? force : nil, page: false, cutHeight: DesignWalker.maxCutHeight)
            let shownLayout = try await Self.renderer.layout(pageInput)
            let screenshot = try await snapshot(CGRect(origin: .zero, size: viewport))

            // A save of that part, its screenshot the page, its code with the pictures remote.
            let folder = Self.out.appendingPathComponent("save-\(name)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("code"), withIntermediateDirectories: true)
            try write(screenshot, to: folder.appendingPathComponent("screenshot.png"))
            try html.write(to: folder.appendingPathComponent("code/index.html"), atomically: true, encoding: .utf8)
            try css?.write(to: folder.appendingPathComponent("code/styles.css"), atomically: true, encoding: .utf8)
            var box = Save.Box(width: shownLayout.width, height: name == "area-mismatch" ? 180 : shownLayout.height)
            box.extras = ["x": .double(shownLayout.originPoint.x), "y": .double(shownLayout.originPoint.y), "viewportWidth": .double(1280),
                          "viewportHeight": .double(900), "scrollX": .int(0), "scrollY": .int(0)]
            let save = Save(id: "01M7VISUAL\(name.count)0000000000000AB", kind: .section, title: "Visual \(name)",
                            source: .init(url: "https://example.com", domain: "example.com"), space: "design", createdAt: Date(),
                            files: .init(screenshot: "screenshot.png", html: "code/index.html", css: "code/styles.css"), box: box)
            let item = SavedItem(save: save, folderURL: folder, spaceFolder: "design")

            let result = try await Self.renderer.layeredSVG(for: item, html: html, css: css)
            let layout = try await Self.renderer.layout(try RenderSupport.sampleInput(item))
            print("\(name): placeholders \(result.placeholders), untrusted \(result.cropsUntrusted), picture \(result.picture?.rawValue ?? "none")")
            // A picture is the save's own image at its box's size; layers are at the render's size.
            let size = result.picture == nil ? CGSize(width: layout.width, height: layout.height) : CGSize(width: box.width ?? layout.width, height: box.height ?? layout.height)
            let reference = try #require(crop(screenshot, CGRect(origin: shownLayout.originPoint, size: result.picture == nil ? CGSize(width: shownLayout.width, height: shownLayout.height) : size), viewportWidth: 1280))
            try await compare(name, reference: reference, svg: result.svg, size: size)
        }
    }

    // MARK: Helpers

    /// A made up picture: a gradient with a few circles, as a PNG data address.
    static let photo: String = {
        let width = 640, height = 360
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let colours = [CGColor(red: 0.98, green: 0.6, blue: 0.2, alpha: 1), CGColor(red: 0.3, green: 0.2, blue: 0.8, alpha: 1)] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colours, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.8))
        for i in 0..<5 { context.fillEllipse(in: CGRect(x: 40 + i * 120, y: 120 + (i % 2) * 60, width: 80, height: 80)) }
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return "data:image/png;base64," + (data as Data).base64EncodedString()
    }()

    /// A picture of the renderer's last document.
    private func snapshot(_ rect: CGRect) async throws -> CGImage {
        let view = try #require(Self.renderer.webView)
        let configuration = WKSnapshotConfiguration()
        configuration.rect = rect
        configuration.snapshotWidth = NSNumber(value: Double(rect.width) * 2)
        let image = try await view.takeSnapshot(configuration: configuration)
        return try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
    }

    private func snapshotPart(_ layout: DesignLayout) async throws -> CGImage {
        let view = try #require(Self.renderer.webView)
        let needed = CGSize(width: max(view.frame.width, layout.originPoint.x + layout.width), height: max(view.frame.height, layout.originPoint.y + layout.height))
        if needed != view.frame.size { view.frame = CGRect(origin: .zero, size: needed) }
        return try await snapshot(CGRect(origin: layout.originPoint, size: CGSize(width: layout.width, height: layout.height)))
    }

    /// The SVG drawn by the same locked WebKit render. A family this Mac lacks (Inter in the
    /// samples) is drawn in Helvetica, as the render of the code fell back to it, so the two
    /// compare letter for letter. Design apps get the family the save names.
    private func drawSVG(_ svg: String, size: CGSize) async throws -> CGImage {
        let css = "body{margin:0;background:#fff} text[font-family=Inter],text[font-family=Inter] tspan{font-family:Helvetica}"
        let input = DesignRenderInput(html: "<div style=\"line-height:0\">\(svg)</div>", css: css, viewport: size, forceWidth: nil, page: true, cutHeight: 100)
        _ = try await Self.renderer.run(input, script: "return 1", arguments: [:])
        return try await snapshot(CGRect(origin: .zero, size: size))
    }

    private func crop(_ image: CGImage, _ rect: CGRect, viewportWidth: Double) -> CGImage? {
        let scale = Double(image.width) / viewportWidth
        return image.cropping(to: CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale).integral)
    }

    /// `size` is the drawing's own size: the render's for layers, the saved box's for a picture.
    private func compare(_ name: String, reference: CGImage, svg: String, size: CGSize) async throws {
        try svg.write(to: Self.out.appendingPathComponent("\(name).svg"), atomically: true, encoding: .utf8)
        let layers = try await drawSVG(svg, size: size)
        try write(reference, to: Self.out.appendingPathComponent("\(name)-render.png"))
        try write(layers, to: Self.out.appendingPathComponent("\(name)-layers.png"))
        // Side by side at 2x: the render, the layers, and their difference.
        let w = Int(size.width * 2), h = Int(size.height * 2)
        let context = CGContext(data: nil, width: w * 3 + 40, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: w * 3 + 40, height: h))
        context.draw(reference, in: CGRect(x: 0, y: 0, width: w, height: h))
        context.draw(layers, in: CGRect(x: w + 20, y: 0, width: w, height: h))
        context.draw(reference, in: CGRect(x: 2 * w + 40, y: 0, width: w, height: h))
        context.setBlendMode(.difference)
        context.draw(layers, in: CGRect(x: 2 * w + 40, y: 0, width: w, height: h))
        let sheet = try #require(context.makeImage())
        try write(sheet, to: Self.out.appendingPathComponent("\(name)-compare.png"))
        print("\(name): mean difference \(String(format: "%.4f", meanDifference(reference, layers, width: w, height: h)))")
    }

    private func meanDifference(_ a: CGImage, _ b: CGImage, width: Int, height: Int) -> Double {
        func pixels(_ image: CGImage) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            bytes.withUnsafeMutableBytes { buffer in
                let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            return bytes
        }
        let x = pixels(a), y = pixels(b)
        var total = 0.0
        for i in stride(from: 0, to: x.count, by: 4) {
            total += Double(abs(Int(x[i]) - Int(y[i])) + abs(Int(x[i + 1]) - Int(y[i + 1])) + abs(Int(x[i + 2]) - Int(y[i + 2]))) / (3 * 255)
        }
        return total / Double(width * height)
    }

    private func write(_ image: CGImage, to url: URL) throws {
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }
}
