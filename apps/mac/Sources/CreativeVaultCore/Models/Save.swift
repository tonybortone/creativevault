import Foundation

/// The `save.json` file inside every save folder.
/// Mirrors `schema/save.schema.json` field for field (`additionalProperties: false`).
public struct Save: Codable, Hashable, Sendable, Identifiable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: String
    public var kind: SaveKind
    public var title: String
    public var source: Source
    public var space: String
    public var createdAt: Date
    public var starred: Bool
    public var note: String?
    public var files: Files?
    public var box: Box?
    public var colours: [Colour]?
    public var fonts: [FontInfo]?
    public var motion: Motion?

    public init(
        id: String,
        kind: SaveKind,
        title: String,
        source: Source,
        space: String,
        createdAt: Date,
        starred: Bool = false,
        note: String? = nil,
        files: Files? = nil,
        box: Box? = nil,
        colours: [Colour]? = nil,
        fonts: [FontInfo]? = nil,
        motion: Motion? = nil
    ) {
        self.schemaVersion = Save.currentSchemaVersion
        self.id = id
        self.kind = kind
        self.title = title
        self.source = source
        self.space = space
        self.createdAt = createdAt
        self.starred = starred
        self.note = note
        self.files = files
        self.box = box
        self.colours = colours
        self.fonts = fonts
        self.motion = motion
    }

    public struct Source: Codable, Hashable, Sendable {
        public var url: String
        public var domain: String
        public var pageTitle: String?
        /// Relative path to the favicon file inside the save folder.
        public var favicon: String?

        public init(url: String, domain: String, pageTitle: String? = nil, favicon: String? = nil) {
            self.url = url
            self.domain = domain
            self.pageTitle = pageTitle
            self.favicon = favicon
        }
    }

    /// Relative paths inside the save folder.
    public struct Files: Codable, Hashable, Sendable {
        public var preview: String?
        public var screenshot: String?
        public var html: String?
        public var css: String?
        public var video: String?
        public var fonts: [String]?

        public init(
            preview: String? = nil,
            screenshot: String? = nil,
            html: String? = nil,
            css: String? = nil,
            video: String? = nil,
            fonts: [String]? = nil
        ) {
            self.preview = preview
            self.screenshot = screenshot
            self.html = html
            self.css = css
            self.video = video
            self.fonts = fonts
        }

        public var isEmpty: Bool {
            preview == nil && screenshot == nil && html == nil && css == nil && video == nil && (fonts ?? []).isEmpty
        }
    }

    /// Element size on the page when captured.
    public struct Box: Codable, Hashable, Sendable {
        public var width: Double?
        public var height: Double?

        public init(width: Double? = nil, height: Double? = nil) {
            self.width = width
            self.height = height
        }
    }

    public struct Colour: Codable, Hashable, Sendable {
        public var name: String?
        public var hex: String
        public var role: String?
        public var coverage: Double?

        public init(name: String? = nil, hex: String, role: String? = nil, coverage: Double? = nil) {
            self.name = name
            self.hex = hex
            self.role = role
            self.coverage = coverage
        }
    }

    public struct FontInfo: Codable, Hashable, Sendable {
        public var family: String
        public var weights: [Int]?
        public var usage: String?

        public init(family: String, weights: [Int]? = nil, usage: String? = nil) {
            self.family = family
            self.weights = weights
            self.usage = usage
        }
    }

    public struct Motion: Codable, Hashable, Sendable {
        public var video: String?
        /// Milliseconds.
        public var duration: Double?
        public var easing: String?
        public var delay: String?
        public var properties: [String]?
        public var trigger: String?

        public init(
            video: String? = nil,
            duration: Double? = nil,
            easing: String? = nil,
            delay: String? = nil,
            properties: [String]? = nil,
            trigger: String? = nil
        ) {
            self.video = video
            self.duration = duration
            self.easing = easing
            self.delay = delay
            self.properties = properties
            self.trigger = trigger
        }
    }

    // MARK: Codable

    enum CodingKeys: String, CodingKey {
        case schemaVersion, id, kind, title, source, space, createdAt, starred, note, files, box, colours, fonts, motion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(SaveKind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        source = try c.decode(Source.self, forKey: .source)
        space = try c.decode(String.self, forKey: .space)
        let created = try c.decode(String.self, forKey: .createdAt)
        guard let date = ISODate.parse(created) else {
            throw DecodingError.dataCorruptedError(forKey: .createdAt, in: c, debugDescription: "createdAt is not an ISO 8601 date: \(created)")
        }
        createdAt = date
        starred = try c.decodeIfPresent(Bool.self, forKey: .starred) ?? false
        note = try c.decodeIfPresent(String.self, forKey: .note)
        files = try c.decodeIfPresent(Files.self, forKey: .files)
        box = try c.decodeIfPresent(Box.self, forKey: .box)
        colours = try c.decodeIfPresent([Colour].self, forKey: .colours)
        fonts = try c.decodeIfPresent([FontInfo].self, forKey: .fonts)
        motion = try c.decodeIfPresent(Motion.self, forKey: .motion)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(title, forKey: .title)
        try c.encode(source, forKey: .source)
        try c.encode(space, forKey: .space)
        try c.encode(ISODate.format(createdAt), forKey: .createdAt)
        try c.encode(starred, forKey: .starred)
        try c.encodeIfPresent(note, forKey: .note)
        if let files, !files.isEmpty { try c.encode(files, forKey: .files) }
        try c.encodeIfPresent(box, forKey: .box)
        try c.encodeIfPresent(colours, forKey: .colours)
        try c.encodeIfPresent(fonts, forKey: .fonts)
        try c.encodeIfPresent(motion, forKey: .motion)
    }
}

// MARK: Validation

public enum SaveValidationError: Error, Equatable, CustomStringConvertible {
    case schemaVersion(Int)
    case emptyID
    case titleTooLong
    case missingSourceURL
    case missingDomain
    case missingSpace
    case badColour(String)
    case coverageOutOfRange

    public var description: String {
        switch self {
        case .schemaVersion(let v): "schemaVersion must be 1, got \(v)."
        case .emptyID: "The save has no id."
        case .titleTooLong: "The title is longer than 200 characters."
        case .missingSourceURL: "The save has no source url."
        case .missingDomain: "The save has no source domain."
        case .missingSpace: "The save has no space."
        case .badColour(let hex): "\(hex) is not a six digit hex colour."
        case .coverageOutOfRange: "Colour coverage must be between 0 and 1."
        }
    }
}

extension Save {
    /// Checks the rules from the JSON schema that the type system cannot express.
    public func validate() throws {
        guard schemaVersion == Save.currentSchemaVersion else { throw SaveValidationError.schemaVersion(schemaVersion) }
        guard !id.trimmingCharacters(in: .whitespaces).isEmpty else { throw SaveValidationError.emptyID }
        guard title.count <= 200 else { throw SaveValidationError.titleTooLong }
        guard !source.url.isEmpty else { throw SaveValidationError.missingSourceURL }
        guard !source.domain.isEmpty else { throw SaveValidationError.missingDomain }
        guard !space.isEmpty else { throw SaveValidationError.missingSpace }
        for colour in colours ?? [] {
            guard HexColour.isValid(colour.hex) else { throw SaveValidationError.badColour(colour.hex) }
            if let coverage = colour.coverage, !(0...1).contains(coverage) { throw SaveValidationError.coverageOutOfRange }
        }
    }

    /// Title to show, falls back to the domain when empty.
    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? source.domain : trimmed
    }
}

public enum HexColour {
    /// `^#[0-9A-Fa-f]{6}$`
    public static func isValid(_ hex: String) -> Bool {
        guard hex.count == 7, hex.first == "#" else { return false }
        return hex.dropFirst().allSatisfy { $0.isHexDigit }
    }

    /// Red, green and blue from 0 to 1.
    public static func components(_ hex: String) -> (Double, Double, Double)? {
        guard isValid(hex), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    /// Relative luminance (WCAG), used to pick readable text on a swatch.
    public static func luminance(_ hex: String) -> Double {
        guard let (r, g, b) = components(hex) else { return 1 }
        func channel(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }
}

/// ISO 8601 dates as written by the extension (`Date.prototype.toISOString`).
public enum ISODate {
    public static func parse(_ string: String) -> Date? {
        if let date = try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
        if let date = try? Date(string, strategy: Date.ISO8601FormatStyle()) { return date }
        return nil
    }

    public static func format(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}
