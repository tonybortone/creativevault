import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import CreativeVaultCore

/// Fixtures and small builders for the editable export tests.
enum DesignFixtures {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/DesignExport", isDirectory: true)
    /// Saves for the export: a page, an SVG icon with code, an SVG image, a Motion save with code,
    /// an area save and a section without code.
    static let library = folder.appendingPathComponent("Library", isDirectory: true)

    /// A layout the render tests wrote from real WebKit output (`CV_UPDATE_FIXTURES=1`).
    static func layout(_ name: String) throws -> DesignLayout {
        try DesignLayout.decode(Data(contentsOf: folder.appendingPathComponent("\(name).layout.json")))
    }

    static let layoutNames = ["card", "mixed-inline", "inline-button", "gradient-text", "rounded-clip", "area-mismatch", "page", "fullheight"]

    /// A save of the fixture library.
    static func item(_ relativeFolder: String) throws -> SavedItem {
        let url = library.appendingPathComponent("spaces/\(relativeFolder)", isDirectory: true)
        let save = try JSONDecoder().decode(Save.self, from: Data(contentsOf: url.appendingPathComponent("save.json")))
        return SavedItem(save: save, folderURL: url, spaceFolder: String(relativeFolder.split(separator: "/")[0]))
    }

    /// One folder for this run's temporary files, removed when the test process ends.
    static let runFolder: URL = {
        let base = ProcessInfo.processInfo.environment["CREATIVEVAULT_SUPPORT_DIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        let url = base.appendingPathComponent("cv-design-run-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        atexit { try? FileManager.default.removeItem(at: DesignFixtures.runFolder) }
        return url
    }()

    /// A fresh temporary folder inside this run's folder, so it goes when the process ends.
    static func tempFolder() throws -> URL {
        let url = runFolder.appendingPathComponent("cv-design-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A save in memory, with its files in `folder`.
    static func save(kind: SaveKind = .section, folder: URL, files: Save.Files, box: Save.Box? = nil, title: String = "Test save") -> SavedItem {
        let save = Save(id: "01M7TEST0000000000000000AB", kind: kind, title: title, source: .init(url: "https://example.com", domain: "example.com"),
                        space: "inspiration", createdAt: Date(timeIntervalSince1970: 1_794_600_000), files: files, box: box)
        return SavedItem(save: save, folderURL: folder, spaceFolder: "inspiration")
    }

    /// A box with a placement on the page screenshot.
    static func placedBox(x: Double, y: Double, width: Double, height: Double, viewportWidth: Double, viewportHeight: Double) -> Save.Box {
        var box = Save.Box(width: width, height: height)
        box.extras = ["x": .double(x), "y": .double(y), "viewportWidth": .double(viewportWidth), "viewportHeight": .double(viewportHeight),
                      "scrollX": .int(0), "scrollY": .int(0)]
        return box
    }

    /// A picture in four solid colours: red, green, blue and white quarters.
    static func quadrants(width: Int, height: Int, alpha: Bool = false) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let w = CGFloat(width) / 2, h = CGFloat(height) / 2
        // CoreGraphics puts y = 0 at the bottom: the top left quarter is drawn at y = h.
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); context.fill(CGRect(x: 0, y: h, width: w, height: h))
        context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1); context.fill(CGRect(x: w, y: h, width: w, height: h))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1); context.fill(CGRect(x: w, y: 0, width: w, height: h))
        if alpha { context.clear(CGRect(x: 0, y: CGFloat(height) - 4, width: 4, height: 4)) }
        return context.makeImage()!
    }

    /// Random noise, which JPEG cannot squeeze.
    static func noise(width: Int, height: Int) -> CGImage {
        var data = Data(count: width * height * 4)
        data.withUnsafeMutableBytes { buffer in
            let words = buffer.bindMemory(to: UInt64.self)
            var state: UInt64 = 0x9E37_79B9_7F4A_7C15
            for i in words.indices {
                state ^= state << 13; state ^= state >> 7; state ^= state << 17
                words[i] = state
            }
        }
        let provider = CGDataProvider(data: data as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// The colour of one pixel, from the top left.
    static func pixel(_ image: CGImage, x: Int, y: Int) -> RGBA {
        var bytes = [UInt8](repeating: 0, count: 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        }
        return RGBA(r: Double(bytes[0]) / 255, g: Double(bytes[1]) / 255, b: Double(bytes[2]) / 255, a: Double(bytes[3]) / 255)
    }

    static func close(_ a: RGBA?, _ b: RGBA, tolerance: Double = 2.5 / 255) -> Bool {
        guard let a else { return false }
        return abs(a.r - b.r) <= tolerance && abs(a.g - b.g) <= tolerance && abs(a.b - b.b) <= tolerance
    }
}

/// Reads an SVG made by the export with the safe parser.
struct ParsedSVG {
    let document: XMLDocument
    let text: String

    init(_ svg: String) throws {
        text = svg
        document = try SafeXML.parse(svg)
    }

    var root: XMLElement { document.rootElement()! }

    func all(_ name: String) -> [XMLElement] {
        let path = name == "*" ? "//*" : "//*[local-name()='\(name)']"
        return (try? document.nodes(forXPath: path))?.compactMap { $0 as? XMLElement } ?? []
    }

    var ids: [String] {
        ((try? document.nodes(forXPath: "//@id")) ?? []).compactMap(\.stringValue)
    }

    func element(id: String) -> XMLElement? {
        all("*").first { $0.attribute(forName: "id")?.stringValue == id }
    }
}

extension XMLElement {
    subscript(attribute name: String) -> String? { attribute(forName: name)?.stringValue }
}
