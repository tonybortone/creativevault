import CoreMedia
import Foundation
import ImageIO
import VideoToolbox
@testable import CreativeVaultCore

/// The library the Node server's tests used (packages/mcp/test/tools.test.ts), built the same
/// way in a temporary folder: three saves in Inspiration, a broken one in Other things. Its
/// pictures are 32 pixels square, since a picture with a side under 16 pixels is never sent.
final class MCPFixture {
    let temp: TempLibrary
    var root: URL { temp.root }
    var support: URL { temp.support }
    /// The root as save folders name it: links resolved (`/var` is `/private/var`).
    var realRoot: String { realpath(root.path, nil).map { String(cString: $0) } ?? root.path }

    init() throws {
        temp = try TempLibrary(copyFixture: false)
        try put("library.json", "{}")
        try put("spaces/inspiration/space.json", #"{"name":"Inspiration"}"#)
        try save("inspiration", "2026-11-13-linear-hero-01A", [
            "id": "01A",
            "kind": "section",
            "title": "Linear hero",
            "createdAt": "2026-11-13T10:00:00Z",
            "source": ["url": "https://linear.app/", "domain": "linear.app"],
            "colours": [["hex": "#0A0A0A", "role": "background"], ["hex": "#FFFFFF"]],
            "fonts": [["family": "Inter", "weights": [400, 600], "usage": "body"]],
            "box": ["width": 1200, "height": 640],
            "files": ["preview": "preview.webp", "screenshot": "screenshot.png", "html": "code/index.html", "css": "code/styles.css"],
        ])
        try put("spaces/inspiration/2026-11-13-linear-hero-01A/screenshot.png", Pictures.tile)
        try put("spaces/inspiration/2026-11-13-linear-hero-01A/code/index.html", #"<section class="hero">Plan</section>"#)
        try put("spaces/inspiration/2026-11-13-linear-hero-01A/code/styles.css", ".hero { color: #fff; }\n" + String(repeating: "/* long */\n", count: 3000))
        try save("inspiration", "2026-11-14-button-01B", [
            "id": "01B",
            "kind": "motion",
            "title": "Button hover",
            "createdAt": "2026-11-14T10:00:00Z",
            "source": ["url": "https://designnotes.substack.com/p/x", "domain": "designnotes.substack.com"],
            "colours": [["hex": "#0a0a0a"]],
            "motion": ["duration": 320, "easing": "cubic-bezier(0.2, 0, 0, 1)", "properties": ["transform"], "trigger": "hover"],
            // A path out of the save folder is never read.
            "files": ["preview": "../../../secret.png"],
        ])
        try put("secret.png", Pictures.tile)
        try save("inspiration", "2026-11-15-prompt-01C", [
            "id": "01C",
            "kind": "prompt",
            "title": "Neon fox",
            "createdAt": "2026-11-15T10:00:00Z",
            "source": ["url": "https://substack.com/", "domain": "substack.com"],
            "prompt": ["tool": "Midjourney"],
            "files": ["text": "prompt.txt", "results": ["results/1.png"]],
        ])
        try put("spaces/inspiration/2026-11-15-prompt-01C/prompt.txt", "a neon fox, studio light")
        try put("spaces/inspiration/2026-11-15-prompt-01C/results/1.png", Pictures.tile)
        try put("spaces/other/space.json", #"{"name":"Other things"}"#)
        try put("spaces/other/broken/save.json", "{ not json")
    }

    func put(_ path: String, _ text: String) throws {
        try put(path, Data(text.utf8))
    }

    func put(_ path: String, _ data: Data) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    /// A save.json, with `schemaVersion` and `space` filled in as the Node test did.
    func save(_ space: String, _ folder: String, _ value: [String: Any]) throws {
        var object = value
        object["schemaVersion"] = 1
        object["space"] = space
        try put("spaces/\(space)/\(folder)/save.json", JSONSerialization.data(withJSONObject: object))
    }

    /// A server that reads this library, with every file on this Mac.
    func server(
        probe: any CloudFileProbe = AlwaysLocalProbe(),
        location: LibraryLocation = LibraryLocation(kind: .thisMac)
    ) -> MCPServer {
        MCPServer(environment: .init(
            locator: MCPLibraryLocator(argument: root.path, environment: { [:] }, configURL: support.appendingPathComponent("config.json")),
            probe: probe,
            location: { _ in location }
        ))
    }
}

/// A tool result, read the way an AI app reads it.
struct MCPReply {
    let object: [String: Any]

    var content: [[String: Any]] { object["content"] as? [[String: Any]] ?? [] }
    var texts: String { content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n") }
    var images: [[String: Any]] { content.filter { $0["type"] as? String == "image" } }
    var isError: Bool { object["isError"] as? Bool == true }
}

extension MCPServer {
    func tool(_ name: String, _ arguments: [String: Any] = [:]) -> MCPReply {
        MCPReply(object: call(name, arguments: arguments))
    }

    /// One request through the whole protocol path, as a line in and a line out.
    func request(_ object: [String: Any]) throws -> [String: Any]? {
        let line = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        return try handle(line: line).map { try Sample.jsonObject(Data($0.utf8)) }
    }
}

enum Pictures {
    /// A small PNG an AI app gets as it is: 32 pixels square.
    static let tile = make(width: 32, height: 32)

    /// A picture of `width` by `height` pixels in `type` (`public.png`, `public.tiff`,
    /// `public.jpeg`, `public.heic`), opaque or with transparency, with some detail so it does
    /// not compress to nothing.
    static func make(width: Int, height: Int, alpha: Bool = false, type: String = "public.png") -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        let info = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
        context.setFillColor(CGColor(red: 0.1, green: 0.4, blue: 0.8, alpha: alpha ? 0.5 : 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.2, alpha: 1))
        for index in stride(from: 0, to: width, by: 37) {
            context.fill(CGRect(x: index, y: (index * 7) % max(height, 1), width: 13, height: 29))
        }
        return encode(context.makeImage()!, type: type)
    }

    /// Noise in every colour, which no format compresses: a photo's worth of bytes. It has an
    /// alpha channel; its pixels are all opaque unless `clearCorner`, which leaves the top left
    /// eighth of each side transparent.
    static func noise(width: Int, height: Int, clearCorner: Bool = false, type: String = "public.png") -> Data {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let bytes = context.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var seed: UInt32 = 2_463_534_242
        for row in 0..<height {
            for column in 0..<width {
                let pixel = (row * width + column) * 4
                // The context's first row is the top of the picture.
                if clearCorner, row < height / 8, column < width / 8 {
                    for channel in 0..<4 { bytes[pixel + channel] = 0 }
                    continue
                }
                for channel in 0..<3 {
                    seed ^= seed << 13
                    seed ^= seed >> 17
                    seed ^= seed << 5
                    bytes[pixel + channel] = UInt8(truncatingIfNeeded: seed)
                }
                bytes[pixel + 3] = 255
            }
        }
        return encode(context.makeImage()!, type: type)
    }

    static func encode(_ image: CGImage, type: String) -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return Data() }
        return data as Data
    }

    /// Whether this Mac can write `type`: HEIC needs an encoder some Macs lack.
    static func canWrite(_ type: String) -> Bool {
        !make(width: 32, height: 32, type: type).isEmpty
    }

    /// Whether the AVIF test runs: on a Mac with AV1 hardware that writes AVIF, never in a
    /// virtual Mac. GitHub's Mac runner is one, with no AV1 hardware. There the AVIF test never
    /// returned, twice, and neither did the Motion tests, which use the same video coders; they
    /// held every thread of the test pool, nothing else ran, and the job hit its 45 minute limit.
    static var canTestAVIF: Bool {
        !isVirtualMac && VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) && canWrite("public.avif")
    }

    /// `kern.hv_vmm_present`: this macOS runs in a virtual machine.
    static var isVirtualMac: Bool {
        var present: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.hv_vmm_present", &present, &size, nil, 0) == 0 && present == 1
    }

    /// The colour of the pixel at `x`, `y` (from the top left) of encoded picture bytes, as
    /// red, green, blue and alpha from 0 to 255.
    static func pixel(_ data: Data, x: Int, y: Int) -> [Int]? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = context.data!.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        let start = (y * image.width + x) * 4
        return (0..<4).map { Int(bytes[start + $0]) }
    }

    /// Width and height of encoded picture bytes.
    static func size(_ data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }
}

/// Files not on this Mac yet: any path containing one of `cloud` reads as not downloaded, and
/// every download asked for is recorded.
final class CloudProbe: CloudFileProbe, @unchecked Sendable {
    let cloud: [String]
    private let lock = NSLock()
    private var asked: [URL] = []

    init(cloud: [String]) {
        self.cloud = cloud
    }

    var requested: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return asked
    }

    func state(of url: URL) -> CloudFileState {
        if cloud.contains(where: { url.path.contains($0) }) { return .notDownloaded }
        return FileManager.default.fileExists(atPath: url.path) ? .local : .missing
    }

    func requestDownload(_ url: URL) {
        lock.lock()
        asked.append(url)
        lock.unlock()
    }
}
