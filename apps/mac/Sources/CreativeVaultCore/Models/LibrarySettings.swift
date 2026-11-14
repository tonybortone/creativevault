import Foundation

/// The `library.json` file at the root of the library folder.
/// Holds the library version and the settings shared across Macs.
public struct LibraryManifest: Codable, Hashable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var createdAt: Date
    public var settings: LibrarySettings

    public init(version: Int = LibraryManifest.currentVersion, createdAt: Date = Date(), settings: LibrarySettings = .init()) {
        self.version = version
        self.createdAt = createdAt
        self.settings = settings
    }

    enum CodingKeys: String, CodingKey { case version, createdAt, settings }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? LibraryManifest.currentVersion
        let created = try c.decodeIfPresent(String.self, forKey: .createdAt)
        createdAt = created.flatMap(ISODate.parse) ?? Date(timeIntervalSince1970: 0)
        settings = try c.decodeIfPresent(LibrarySettings.self, forKey: .settings) ?? .init()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(ISODate.format(createdAt), forKey: .createdAt)
        try c.encode(settings, forKey: .settings)
    }
}

/// Settings that travel with the library (Settings › Capture, Copy for AI, storage).
public struct LibrarySettings: Codable, Hashable, Sendable {
    public var copyForAI: CopyForAISettings
    public var capture: CaptureSettings
    /// Storage set aside for the library, in GB. 0 means no limit.
    public var storageLimitGB: Int

    public init(copyForAI: CopyForAISettings = .init(), capture: CaptureSettings = .init(), storageLimitGB: Int = 2) {
        self.copyForAI = copyForAI
        self.capture = capture
        self.storageLimitGB = storageLimitGB
    }

    enum CodingKeys: String, CodingKey { case copyForAI, capture, storageLimitGB }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        copyForAI = try c.decodeIfPresent(CopyForAISettings.self, forKey: .copyForAI) ?? .init()
        capture = try c.decodeIfPresent(CaptureSettings.self, forKey: .capture) ?? .init()
        storageLimitGB = try c.decodeIfPresent(Int.self, forKey: .storageLimitGB) ?? 2
    }

    public var storageLimitBytes: Int64? {
        storageLimitGB > 0 ? Int64(storageLimitGB) * 1_000_000_000 : nil
    }
}

/// Settings › Copy for AI.
public struct CopyForAISettings: Codable, Hashable, Sendable {
    public enum Format: String, Codable, CaseIterable, Sendable { case markdown, json }

    public var code: Bool
    public var screenshot: Bool
    public var fontsAndColours: Bool
    public var motion: Bool
    public var sourceLink: Bool
    public var format: Format

    public init(code: Bool = true, screenshot: Bool = true, fontsAndColours: Bool = true, motion: Bool = true, sourceLink: Bool = true, format: Format = .markdown) {
        self.code = code
        self.screenshot = screenshot
        self.fontsAndColours = fontsAndColours
        self.motion = motion
        self.sourceLink = sourceLink
        self.format = format
    }

    enum CodingKeys: String, CodingKey { case code, screenshot, fontsAndColours, motion, sourceLink, format }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decodeIfPresent(Bool.self, forKey: .code) ?? true
        screenshot = try c.decodeIfPresent(Bool.self, forKey: .screenshot) ?? true
        fontsAndColours = try c.decodeIfPresent(Bool.self, forKey: .fontsAndColours) ?? true
        motion = try c.decodeIfPresent(Bool.self, forKey: .motion) ?? true
        sourceLink = try c.decodeIfPresent(Bool.self, forKey: .sourceLink) ?? true
        format = (try? c.decodeIfPresent(Format.self, forKey: .format)) ?? .markdown
    }
}

/// Settings › Capture.
public struct CaptureSettings: Codable, Hashable, Sendable {
    public enum Destination: String, Codable, CaseIterable, Sendable { case ask, allSaves }
    public enum ImageFormat: String, Codable, CaseIterable, Sendable { case png, webp }

    public var destination: Destination
    public var hideCookieBanners: Bool
    public var motionFPS: Int
    public var imageFormat: ImageFormat

    public init(destination: Destination = .ask, hideCookieBanners: Bool = true, motionFPS: Int = 60, imageFormat: ImageFormat = .png) {
        self.destination = destination
        self.hideCookieBanners = hideCookieBanners
        self.motionFPS = motionFPS
        self.imageFormat = imageFormat
    }

    enum CodingKeys: String, CodingKey { case destination, hideCookieBanners, motionFPS, imageFormat }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        destination = (try? c.decodeIfPresent(Destination.self, forKey: .destination)) ?? .ask
        hideCookieBanners = try c.decodeIfPresent(Bool.self, forKey: .hideCookieBanners) ?? true
        motionFPS = try c.decodeIfPresent(Int.self, forKey: .motionFPS) ?? 60
        imageFormat = (try? c.decodeIfPresent(ImageFormat.self, forKey: .imageFormat)) ?? .png
    }
}
