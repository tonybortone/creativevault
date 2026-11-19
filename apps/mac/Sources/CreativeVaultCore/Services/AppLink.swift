import Foundation
import ImageIO

/// The `creativevault://` links the app answers, for the Chrome extension and anyone else:
///
/// - `creativevault://open` shows the library.
/// - `creativevault://save/<id>` opens that save (its ULID).
/// - `creativevault://settings` shows Settings.
/// - `creativevault://licence` opens Settings › Licence with Restore purchase. The app answers it;
///   the Chrome host refuses it (`isOpenableFromChrome`), so the host still opens exactly the three
///   links in docs/messaging.md. It is for a checkout success page in the browser.
///
/// Anything else is ignored, and so is a link with a query or a fragment.
public enum AppLink: Equatable, Sendable {
    case open
    case save(id: String)
    case settings
    case licence

    public static let scheme = "creativevault"

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, let host = url.host?.lowercased(),
              url.query == nil, url.fragment == nil else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        switch host {
        case "open" where parts.isEmpty:
            self = .open
        case "settings" where parts.isEmpty:
            self = .settings
        case "licence" where parts.isEmpty:
            self = .licence
        case "save" where parts.count == 1 && Self.isSaveID(parts[0]):
            self = .save(id: parts[0].uppercased())
        default:
            return nil
        }
    }

    public var url: URL {
        switch self {
        case .open: URL(string: "\(Self.scheme)://open")!
        case .settings: URL(string: "\(Self.scheme)://settings")!
        case .licence: URL(string: "\(Self.scheme)://licence")!
        case .save(let id): URL(string: "\(Self.scheme)://save/\(id)")!
        }
    }

    /// The links the Chrome host may open for the extension: all but `.licence`, which is for
    /// macOS and the browser only.
    public var isOpenableFromChrome: Bool {
        switch self {
        case .open, .settings, .save: true
        case .licence: false
        }
    }

    /// A save id is a ULID: 26 characters of Crockford base 32.
    static func isSaveID(_ text: String) -> Bool {
        let allowed = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        return text.count == 26 && text.uppercased().allSatisfy { allowed.contains($0) }
    }
}

/// Chromium based browsers the extension runs in, most likely first. The host manifest is
/// written for all of them (`HostManifest.browserDirectories`).
public struct ChromiumBrowser: Equatable, Sendable {
    public let name: String
    public let bundleID: String

    public static let all: [ChromiumBrowser] = [
        .init(name: "Chrome", bundleID: "com.google.Chrome"),
        .init(name: "Arc", bundleID: "company.thebrowser.Browser"),
        .init(name: "Dia", bundleID: "company.thebrowser.dia"),
        .init(name: "Brave", bundleID: "com.brave.Browser"),
        .init(name: "Edge", bundleID: "com.microsoft.edgemac"),
        .init(name: "Chromium", bundleID: "org.chromium.Chromium"),
        .init(name: "Chrome Beta", bundleID: "com.google.Chrome.beta"),
        .init(name: "Chrome Dev", bundleID: "com.google.Chrome.dev"),
        .init(name: "Chrome Canary", bundleID: "com.google.Chrome.canary"),
    ]

    /// The browser to open: the default browser when it is a Chromium one, else the first one
    /// installed. Nil when none is installed.
    public static func pick(defaultBrowser: String?, isInstalled: (String) -> Bool) -> ChromiumBrowser? {
        if let defaultBrowser, let match = all.first(where: { $0.bundleID.caseInsensitiveCompare(defaultBrowser) == .orderedSame }) {
            return match
        }
        return all.first { isInstalled($0.bundleID) }
    }
}

/// The image Copy for AI puts on the clipboard, as PNG bytes. A PNG file is used as it is;
/// any other image ImageIO reads (JPEG, WebP, AVIF, GIF, HEIC) is converted. Nil for
/// anything else (SVG is drawn by the app instead).
public enum PasteImage {
    public static func pngData(from url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return pngData(from: data)
    }

    public static func pngData(from data: Data) -> Data? {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return data }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

extension SavedItem {
    /// What a save brought with it, for the first save screen: "Code", "5 colours", "2 fonts",
    /// "Font files", "Original image", "Screenshot", "Animation".
    public var receipt: [String] {
        var parts: [String] = []
        if htmlURL != nil || cssURL != nil { parts.append("Code") }
        if let colours = save.colours, !colours.isEmpty { parts.append(colours.count == 1 ? "1 colour" : "\(colours.count) colours") }
        if let fonts = save.fonts, !fonts.isEmpty { parts.append(fonts.count == 1 ? "1 font" : "\(fonts.count) fonts") }
        if !fontURLs.isEmpty { parts.append("Font files") }
        if save.motion != nil { parts.append("Animation") }
        if imageURL != nil { parts.append("Original image") } else if screenshotURL != nil { parts.append("Screenshot") }
        return parts
    }
}
