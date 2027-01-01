import Foundation
import ImageIO

/// The `creativevault://` links the app answers, for the Chrome extension and anyone else:
///
/// - `creativevault://open` shows the library.
/// - `creativevault://save/<id>` opens that save (its ULID).
/// - `creativevault://settings` shows Settings.
///
/// Anything else is ignored, and so is a link with a query or a fragment.
public enum AppLink: Equatable, Sendable {
    case open
    case save(id: String)
    case settings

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
        case .save(let id): URL(string: "\(Self.scheme)://save/\(id)")!
        }
    }

    /// A save id is a ULID: 26 characters of Crockford base 32.
    static func isSaveID(_ text: String) -> Bool {
        let allowed = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        return text.count == 26 && text.uppercased().allSatisfy { allowed.contains($0) }
    }
}

/// Chromium based browsers the extension runs in: the most likely first, Chrome always first, the
/// test builds last. Each keeps its profiles in `folder` under `~/Library/Application Support`.
///
/// `HostManifest.install` always writes Chrome's folder and the capture browser's, even before
/// that browser has run once, and the folder of every other browser here that already exists.
/// Where each browser then reads it is its `lookup`.
public struct ChromiumBrowser: Equatable, Sendable {
    /// Where a browser reads the host manifest on a Mac, from the browsers' own source and docs
    /// (January 2027). "Its own folder" is `NativeMessagingHosts` in `folder`; "Chrome's" is
    /// `Google/Chrome/NativeMessagingHosts`.
    public enum HostLookup: Equatable, Sendable {
        /// Only its own folder: Chrome, its test builds, Chromium and every Edge build.
        case ownFolder
        /// Only Chrome's folder: every Brave build, Opera and Arc. Their own folder is written
        /// too, in case that changes.
        case chromeFolder
        /// The first file it finds, in its own folder, then in Chrome's: every Vivaldi build. So a
        /// file left in its own folder wins, even an old one.
        case ownThenChrome
        /// Not known for sure, so both folders count: Dia, Opera GX and Opera Developer.
        case unknown
    }

    /// What a browser finds in one folder it may read the host manifest from.
    public enum HostFile: Equatable, Sendable {
        /// A manifest that starts this app's host and lets in its extension ids.
        case reaches
        /// A file with that name that does not: an older manifest, or one that cannot be read.
        case stale
        /// No file there.
        case missing
    }

    public let name: String
    public let bundleID: String
    public let folder: String
    /// The address of its extensions page, which setup puts on the clipboard.
    public let extensionsPage: String
    public let lookup: HostLookup

    init(name: String, bundleID: String, folder: String, extensionsPage: String = BundledExtension.extensionsPage, lookup: HostLookup = .ownFolder) {
        self.name = name
        self.bundleID = bundleID
        self.folder = folder
        self.extensionsPage = extensionsPage
        self.lookup = lookup
    }

    public static let all: [ChromiumBrowser] = [
        .init(name: "Chrome", bundleID: "com.google.Chrome", folder: "Google/Chrome"),
        .init(name: "Arc", bundleID: "company.thebrowser.Browser", folder: "Arc/User Data", lookup: .chromeFolder),
        .init(name: "Dia", bundleID: "company.thebrowser.dia", folder: "Dia/User Data", lookup: .unknown),
        .init(name: "Brave", bundleID: "com.brave.Browser", folder: "BraveSoftware/Brave-Browser", extensionsPage: "brave://extensions", lookup: .chromeFolder),
        .init(name: "Edge", bundleID: "com.microsoft.edgemac", folder: "Microsoft Edge", extensionsPage: "edge://extensions"),
        .init(name: "Vivaldi", bundleID: "com.vivaldi.Vivaldi", folder: "Vivaldi", extensionsPage: "vivaldi://extensions", lookup: .ownThenChrome),
        .init(name: "Opera", bundleID: "com.operasoftware.Opera", folder: "com.operasoftware.Opera", extensionsPage: "opera://extensions", lookup: .chromeFolder),
        .init(name: "Opera GX", bundleID: "com.operasoftware.OperaGX", folder: "com.operasoftware.OperaGX", extensionsPage: "opera://extensions", lookup: .unknown),
        .init(name: "Chromium", bundleID: "org.chromium.Chromium", folder: "Chromium"),
        .init(name: "Chrome Beta", bundleID: "com.google.Chrome.beta", folder: "Google/Chrome Beta"),
        .init(name: "Chrome Dev", bundleID: "com.google.Chrome.dev", folder: "Google/Chrome Dev"),
        .init(name: "Chrome Canary", bundleID: "com.google.Chrome.canary", folder: "Google/Chrome Canary"),
        .init(name: "Edge Beta", bundleID: "com.microsoft.edgemac.Beta", folder: "Microsoft Edge Beta", extensionsPage: "edge://extensions"),
        .init(name: "Edge Dev", bundleID: "com.microsoft.edgemac.Dev", folder: "Microsoft Edge Dev", extensionsPage: "edge://extensions"),
        .init(name: "Edge Canary", bundleID: "com.microsoft.edgemac.Canary", folder: "Microsoft Edge Canary", extensionsPage: "edge://extensions"),
        .init(name: "Brave Beta", bundleID: "com.brave.Browser.beta", folder: "BraveSoftware/Brave-Browser-Beta", extensionsPage: "brave://extensions", lookup: .chromeFolder),
        .init(name: "Brave Nightly", bundleID: "com.brave.Browser.nightly", folder: "BraveSoftware/Brave-Browser-Nightly", extensionsPage: "brave://extensions", lookup: .chromeFolder),
        .init(name: "Vivaldi Snapshot", bundleID: "com.vivaldi.Vivaldi.snapshot", folder: "Vivaldi Snapshot", extensionsPage: "vivaldi://extensions", lookup: .ownThenChrome),
        .init(name: "Opera Developer", bundleID: "com.operasoftware.OperaDeveloper", folder: "com.operasoftware.OperaDeveloper", extensionsPage: "opera://extensions", lookup: .unknown),
    ]

    /// Whether this browser may not reach the app, given what is in its own folder and in
    /// Chrome's. A browser whose lookup is not known needs a file that reaches the app in both.
    public func mayMissHost(own: HostFile, chrome: HostFile) -> Bool {
        switch lookup {
        case .ownFolder: own != .reaches
        case .chromeFolder: chrome != .reaches
        case .ownThenChrome: own == .missing ? chrome != .reaches : own != .reaches
        case .unknown: own != .reaches || chrome != .reaches
        }
    }

    /// What the app says when no browser here is installed. Every browser in `all` is named,
    /// the test builds by the browser they belong to; apps/landing/lib/faq.ts says the same.
    public static let noneInstalledMessage = "CreativeVault saves from Chrome, Arc, Brave, Dia, Edge, Opera, Opera GX, Vivaldi or Chromium, or from a test build of Chrome, Brave, Edge, Opera or Vivaldi. Install one of them to start capturing."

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
