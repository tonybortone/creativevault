import CoreGraphics
import Foundation

/// The `save.json` file inside every save folder, as in `schema/save.schema.json`.
/// Fields this app does not know are kept in `extras` (on the save and on each part of it)
/// and written back unchanged, so a save from a newer app or extension never loses them.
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
    /// Top level fields this app does not know.
    public var extras: [String: JSONValue] = [:]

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
        public var extras: [String: JSONValue] = [:]

        public init(url: String, domain: String, pageTitle: String? = nil, favicon: String? = nil) {
            self.url = url
            self.domain = domain
            self.pageTitle = pageTitle
            self.favicon = favicon
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case url, domain, pageTitle, favicon }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            url = try c.decode(String.self, forKey: .url)
            domain = try c.decode(String.self, forKey: .domain)
            pageTitle = try c.decodeIfPresent(String.self, forKey: .pageTitle)
            favicon = try c.decodeIfPresent(String.self, forKey: .favicon)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(url, forKey: .url)
            try c.encode(domain, forKey: .domain)
            try c.encodeIfPresent(pageTitle, forKey: .pageTitle)
            try c.encodeIfPresent(favicon, forKey: .favicon)
        }
    }

    /// Relative paths inside the save folder.
    public struct Files: Codable, Hashable, Sendable {
        public var preview: String?
        public var screenshot: String?
        public var html: String?
        public var css: String?
        public var video: String?
        /// The original image of an image save, `image.<ext>`.
        public var image: String?
        public var fonts: [String]?
        public var extras: [String: JSONValue] = [:]

        public init(
            preview: String? = nil,
            screenshot: String? = nil,
            html: String? = nil,
            css: String? = nil,
            video: String? = nil,
            image: String? = nil,
            fonts: [String]? = nil
        ) {
            self.preview = preview
            self.screenshot = screenshot
            self.html = html
            self.css = css
            self.video = video
            self.image = image
            self.fonts = fonts
        }

        public var isEmpty: Bool {
            preview == nil && screenshot == nil && html == nil && css == nil && video == nil && image == nil && (fonts ?? []).isEmpty && extras.isEmpty
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case preview, screenshot, html, css, video, image, fonts }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            preview = try c.decodeIfPresent(String.self, forKey: .preview)
            screenshot = try c.decodeIfPresent(String.self, forKey: .screenshot)
            html = try c.decodeIfPresent(String.self, forKey: .html)
            css = try c.decodeIfPresent(String.self, forKey: .css)
            video = try c.decodeIfPresent(String.self, forKey: .video)
            image = try c.decodeIfPresent(String.self, forKey: .image)
            fonts = try c.decodeIfPresent([String].self, forKey: .fonts)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(preview, forKey: .preview)
            try c.encodeIfPresent(screenshot, forKey: .screenshot)
            try c.encodeIfPresent(html, forKey: .html)
            try c.encodeIfPresent(css, forKey: .css)
            try c.encodeIfPresent(video, forKey: .video)
            try c.encodeIfPresent(image, forKey: .image)
            try c.encodeIfPresent(fonts, forKey: .fonts)
        }
    }

    /// Element size on the page when captured.
    public struct Box: Codable, Hashable, Sendable {
        public var width: Double?
        public var height: Double?
        public var extras: [String: JSONValue] = [:]

        public init(width: Double? = nil, height: Double? = nil) {
            self.width = width
            self.height = height
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case width, height }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            width = try c.decodeIfPresent(Double.self, forKey: .width)
            height = try c.decodeIfPresent(Double.self, forKey: .height)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(width, forKey: .width)
            try c.encodeIfPresent(height, forKey: .height)
        }

        /// Where the part sits on `screenshot.png`, in CSS pixels. The extension writes the six
        /// placing fields together (x, y, viewportWidth, viewportHeight, scrollX, scrollY,
        /// next to width and height) or none: older saves and page saves have none.
        public var placement: Placement? {
            guard let width, let height, width > 0, height > 0,
                  let x = number("x"), let y = number("y"),
                  let viewportWidth = number("viewportWidth"), let viewportHeight = number("viewportHeight"),
                  let scrollX = number("scrollX"), let scrollY = number("scrollY"),
                  viewportWidth > 0, viewportHeight > 0 else { return nil }
            return Placement(x: x, y: y, width: width, height: height, viewportWidth: viewportWidth, viewportHeight: viewportHeight, scrollX: scrollX, scrollY: scrollY)
        }

        private func number(_ key: String) -> Double? {
            switch extras[key] {
            case .int(let value): Double(value)
            case .double(let value): value.isFinite ? value : nil
            default: nil
            }
        }

        /// A part's box on the visible page it was saved from.
        public struct Placement: Equatable, Sendable {
            public var x, y, width, height: Double
            public var viewportWidth, viewportHeight: Double
            public var scrollX, scrollY: Double

            /// The outline in the screenshot's own pixels: scale is the screenshot's pixel
            /// width over the viewport width (device pixel ratio times browser zoom).
            public func outline(imageWidth: Double) -> CGRect {
                let scale = imageWidth / viewportWidth
                return CGRect(x: x * scale, y: y * scale, width: width * scale, height: height * scale)
            }

            /// The outline clipped to the image, for a part that reached past its edges. Nil
            /// when nothing of the part is on the screenshot.
            public func visibleOutline(imageSize: CGSize) -> CGRect? {
                let clipped = outline(imageWidth: imageSize.width).intersection(CGRect(origin: .zero, size: imageSize))
                return clipped.isNull || clipped.width < 1 || clipped.height < 1 ? nil : clipped
            }
        }
    }

    public struct Colour: Codable, Hashable, Sendable {
        public var name: String?
        public var hex: String
        public var role: String?
        public var coverage: Double?
        public var extras: [String: JSONValue] = [:]

        public init(name: String? = nil, hex: String, role: String? = nil, coverage: Double? = nil) {
            self.name = name
            self.hex = hex
            self.role = role
            self.coverage = coverage
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case name, hex, role, coverage }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decodeIfPresent(String.self, forKey: .name)
            hex = try c.decode(String.self, forKey: .hex)
            role = try c.decodeIfPresent(String.self, forKey: .role)
            coverage = try c.decodeIfPresent(Double.self, forKey: .coverage)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(name, forKey: .name)
            try c.encode(hex, forKey: .hex)
            try c.encodeIfPresent(role, forKey: .role)
            try c.encodeIfPresent(coverage, forKey: .coverage)
        }
    }

    public struct FontInfo: Codable, Hashable, Sendable {
        public var family: String
        public var weights: [Int]?
        public var usage: String?
        public var extras: [String: JSONValue] = [:]

        public init(family: String, weights: [Int]? = nil, usage: String? = nil) {
            self.family = family
            self.weights = weights
            self.usage = usage
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case family, weights, usage }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            family = try c.decode(String.self, forKey: .family)
            weights = try c.decodeIfPresent([Int].self, forKey: .weights)
            usage = try c.decodeIfPresent(String.self, forKey: .usage)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(family, forKey: .family)
            try c.encodeIfPresent(weights, forKey: .weights)
            try c.encodeIfPresent(usage, forKey: .usage)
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
        public var extras: [String: JSONValue] = [:]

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

        enum CodingKeys: String, CodingKey, CaseIterable { case video, duration, easing, delay, properties, trigger }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            video = try c.decodeIfPresent(String.self, forKey: .video)
            duration = try c.decodeIfPresent(Double.self, forKey: .duration)
            easing = try c.decodeIfPresent(String.self, forKey: .easing)
            delay = try c.decodeIfPresent(String.self, forKey: .delay)
            properties = try c.decodeIfPresent([String].self, forKey: .properties)
            trigger = try c.decodeIfPresent(String.self, forKey: .trigger)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(video, forKey: .video)
            try c.encodeIfPresent(duration, forKey: .duration)
            try c.encodeIfPresent(easing, forKey: .easing)
            try c.encodeIfPresent(delay, forKey: .delay)
            try c.encodeIfPresent(properties, forKey: .properties)
            try c.encodeIfPresent(trigger, forKey: .trigger)
        }
    }

    // MARK: Codable

    enum CodingKeys: String, CodingKey, CaseIterable {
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
        extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
    }

    public func encode(to encoder: Encoder) throws {
        try UnknownFields.encode(extras, to: encoder)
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
    case missingKind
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
        case .missingKind: "The save has no kind."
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
        guard !kind.rawValue.isEmpty else { throw SaveValidationError.missingKind }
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
