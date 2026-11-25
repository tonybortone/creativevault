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
    /// Prompt saves. Kept, unused, on a save of another kind, so changing back restores it.
    public var prompt: PromptInfo?
    /// Code saves. Kept, unused, on a save of another kind, so changing back restores it.
    public var code: CodeInfo?
    /// Board saves.
    public var board: BoardInfo?
    /// Book saves: authors, where the reading is, pages and how it was found.
    public var book: BookInfo?
    /// When a note's text or a book's highlights last changed, written by the Mac app.
    public var editedAt: Date?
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
        motion: Motion? = nil,
        prompt: PromptInfo? = nil,
        code: CodeInfo? = nil,
        board: BoardInfo? = nil,
        book: BookInfo? = nil,
        editedAt: Date? = nil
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
        self.prompt = prompt
        self.code = code
        self.board = board
        self.book = book
        self.editedAt = editedAt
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
        /// The text of a prompt (`prompt.txt` or `prompt.md`) or a code save
        /// (`code/snippet.<ext>`). Every reader opens this path.
        public var text: String?
        /// What a prompt made, `results/<n>.<ext>`, in order.
        public var results: [String]?
        public var extras: [String: JSONValue] = [:]

        public init(
            preview: String? = nil,
            screenshot: String? = nil,
            html: String? = nil,
            css: String? = nil,
            video: String? = nil,
            image: String? = nil,
            fonts: [String]? = nil,
            text: String? = nil,
            results: [String]? = nil
        ) {
            self.preview = preview
            self.screenshot = screenshot
            self.html = html
            self.css = css
            self.video = video
            self.image = image
            self.fonts = fonts
            self.text = text
            self.results = results
        }

        public var isEmpty: Bool {
            preview == nil && screenshot == nil && html == nil && css == nil && video == nil && image == nil && (fonts ?? []).isEmpty
                && text == nil && (results ?? []).isEmpty && extras.isEmpty
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case preview, screenshot, html, css, video, image, fonts, text, results }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            preview = try c.decodeIfPresent(String.self, forKey: .preview)
            screenshot = try c.decodeIfPresent(String.self, forKey: .screenshot)
            html = try c.decodeIfPresent(String.self, forKey: .html)
            css = try c.decodeIfPresent(String.self, forKey: .css)
            video = try c.decodeIfPresent(String.self, forKey: .video)
            image = try c.decodeIfPresent(String.self, forKey: .image)
            fonts = try c.decodeIfPresent([String].self, forKey: .fonts)
            text = try c.decodeIfPresent(String.self, forKey: .text)
            results = try c.decodeIfPresent([String].self, forKey: .results)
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
            try c.encodeIfPresent(text, forKey: .text)
            try c.encodeIfPresent(results, forKey: .results)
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

    // MARK: Prompt, code and board

    public struct PromptInfo: Codable, Hashable, Sendable {
        /// `midjourney`, `kling`, `veo`, `runway`, `sora`, `claude`, `chatgpt` or `other`.
        /// Another value is kept and shown through `toolName`.
        public var tool: String?
        /// The name shown when `tool` is `other` or not known.
        public var toolName: String?
        /// `text` or `markdown`. A string, so a value from a newer app survives.
        public var format: String?
        public var settings: [Setting]?
        /// Only names that have a default. Variables themselves are read from the text.
        public var variables: [Variable]?
        public var skill: Skill?
        /// The number the next result file takes. Never goes down.
        public var nextResult: Int?
        public var extras: [String: JSONValue] = [:]

        public init(
            tool: String? = nil,
            toolName: String? = nil,
            format: String? = nil,
            settings: [Setting]? = nil,
            variables: [Variable]? = nil,
            skill: Skill? = nil,
            nextResult: Int? = nil
        ) {
            self.tool = tool
            self.toolName = toolName
            self.format = format
            self.settings = settings
            self.variables = variables
            self.skill = skill
            self.nextResult = nextResult
        }

        /// `format` read as a known value; plain text when missing or not known.
        public var textFormat: TextFormat { format.flatMap(TextFormat.init(rawValue:)) ?? .text }

        public struct Setting: Codable, Hashable, Sendable {
            public var key: String
            public var value: String
            public var extras: [String: JSONValue] = [:]

            public init(key: String, value: String) {
                self.key = key
                self.value = value
            }

            enum CodingKeys: String, CodingKey, CaseIterable { case key, value }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                key = try c.decode(String.self, forKey: .key)
                value = try c.decode(String.self, forKey: .value)
                extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
            }

            public func encode(to encoder: Encoder) throws {
                try UnknownFields.encode(extras, to: encoder)
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(key, forKey: .key)
                try c.encode(value, forKey: .value)
            }
        }

        public struct Variable: Codable, Hashable, Sendable {
            public var name: String
            public var defaultValue: String?
            public var extras: [String: JSONValue] = [:]

            public init(name: String, defaultValue: String? = nil) {
                self.name = name
                self.defaultValue = defaultValue
            }

            enum CodingKeys: String, CodingKey, CaseIterable {
                case name
                case defaultValue = "default"
            }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                name = try c.decode(String.self, forKey: .name)
                defaultValue = try c.decodeIfPresent(String.self, forKey: .defaultValue)
                extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
            }

            public func encode(to encoder: Encoder) throws {
                try UnknownFields.encode(extras, to: encoder)
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(name, forKey: .name)
                try c.encodeIfPresent(defaultValue, forKey: .defaultValue)
            }
        }

        /// From the skill front matter, already cut to 100 and 1024 code points.
        public struct Skill: Codable, Hashable, Sendable {
            public var name: String?
            public var description: String?
            public var extras: [String: JSONValue] = [:]

            public init(name: String? = nil, description: String? = nil) {
                self.name = name
                self.description = description
            }

            enum CodingKeys: String, CodingKey, CaseIterable { case name, description }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                name = try c.decodeIfPresent(String.self, forKey: .name)
                description = try c.decodeIfPresent(String.self, forKey: .description)
                extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
            }

            public func encode(to encoder: Encoder) throws {
                try UnknownFields.encode(extras, to: encoder)
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encodeIfPresent(name, forKey: .name)
                try c.encodeIfPresent(description, forKey: .description)
            }
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case tool, toolName, format, settings, variables, skill, nextResult }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tool = try c.decodeIfPresent(String.self, forKey: .tool)
            toolName = try c.decodeIfPresent(String.self, forKey: .toolName)
            format = try c.decodeIfPresent(String.self, forKey: .format)
            settings = try c.decodeIfPresent([Setting].self, forKey: .settings)
            variables = try c.decodeIfPresent([Variable].self, forKey: .variables)
            skill = try c.decodeIfPresent(Skill.self, forKey: .skill)
            nextResult = try c.decodeIfPresent(Int.self, forKey: .nextResult)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(tool, forKey: .tool)
            try c.encodeIfPresent(toolName, forKey: .toolName)
            try c.encodeIfPresent(format, forKey: .format)
            try c.encodeIfPresent(settings, forKey: .settings)
            try c.encodeIfPresent(variables, forKey: .variables)
            try c.encodeIfPresent(skill, forKey: .skill)
            try c.encodeIfPresent(nextResult, forKey: .nextResult)
        }
    }

    public struct CodeInfo: Codable, Hashable, Sendable {
        /// An id from `CodeLanguage`; `text` when not known.
        public var language: String?
        /// `page`, `file`, `detected` or `user`. A string, so a value from a newer app survives.
        public var languageFrom: String?
        public var fileName: String?
        public var lines: Int?
        /// Only the lines an editor had drawn were saved.
        public var partial: Bool?
        public var extras: [String: JSONValue] = [:]

        public init(language: String? = nil, languageFrom: String? = nil, fileName: String? = nil, lines: Int? = nil, partial: Bool? = nil) {
            self.language = language
            self.languageFrom = languageFrom
            self.fileName = fileName
            self.lines = lines
            self.partial = partial
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case language, languageFrom, fileName, lines, partial }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            language = try c.decodeIfPresent(String.self, forKey: .language)
            languageFrom = try c.decodeIfPresent(String.self, forKey: .languageFrom)
            fileName = try c.decodeIfPresent(String.self, forKey: .fileName)
            lines = try c.decodeIfPresent(Int.self, forKey: .lines)
            partial = try c.decodeIfPresent(Bool.self, forKey: .partial)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(language, forKey: .language)
            try c.encodeIfPresent(languageFrom, forKey: .languageFrom)
            try c.encodeIfPresent(fileName, forKey: .fileName)
            try c.encodeIfPresent(lines, forKey: .lines)
            try c.encodeIfPresent(partial, forKey: .partial)
        }
    }

    public struct BoardInfo: Codable, Hashable, Sendable {
        /// The pictures in the order they were added. A missing list reads as empty and is
        /// written back missing, so `board: {}` stays `board: {}`.
        public var items: [Item]
        /// The number the next board picture takes. Never goes down.
        public var nextNumber: Int?
        public var extras: [String: JSONValue] = [:]

        public init(items: [Item] = [], nextNumber: Int? = nil) {
            self.items = items
            self.nextNumber = nextNumber
        }

        public struct Item: Codable, Hashable, Sendable {
            /// `board/<n>.<ext>`
            public var file: String
            public var caption: String?
            /// Where the picture came from, http or https only.
            public var sourceURL: String?
            /// The id of the save it was copied from.
            public var from: String?
            public var width: Double?
            public var height: Double?
            public var extras: [String: JSONValue] = [:]

            public init(file: String, caption: String? = nil, sourceURL: String? = nil, from: String? = nil, width: Double? = nil, height: Double? = nil) {
                self.file = file
                self.caption = caption
                self.sourceURL = sourceURL
                self.from = from
                self.width = width
                self.height = height
            }

            enum CodingKeys: String, CodingKey, CaseIterable { case file, caption, sourceURL, from, width, height }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                file = try c.decode(String.self, forKey: .file)
                caption = try c.decodeIfPresent(String.self, forKey: .caption)
                sourceURL = try c.decodeIfPresent(String.self, forKey: .sourceURL)
                from = try c.decodeIfPresent(String.self, forKey: .from)
                width = try c.decodeIfPresent(Double.self, forKey: .width)
                height = try c.decodeIfPresent(Double.self, forKey: .height)
                extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
            }

            public func encode(to encoder: Encoder) throws {
                try UnknownFields.encode(extras, to: encoder)
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(file, forKey: .file)
                try c.encodeIfPresent(caption, forKey: .caption)
                try c.encodeIfPresent(sourceURL, forKey: .sourceURL)
                try c.encodeIfPresent(from, forKey: .from)
                try c.encodeIfPresent(width, forKey: .width)
                try c.encodeIfPresent(height, forKey: .height)
            }
        }

        enum CodingKeys: String, CodingKey, CaseIterable { case items, nextNumber }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
            nextNumber = try c.decodeIfPresent(Int.self, forKey: .nextNumber)
            extras = try UnknownFields.decode(from: decoder, known: CodingKeys.self)
        }

        public func encode(to encoder: Encoder) throws {
            try UnknownFields.encode(extras, to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            if !items.isEmpty { try c.encode(items, forKey: .items) }
            try c.encodeIfPresent(nextNumber, forKey: .nextNumber)
        }
    }

    // MARK: Codable

    enum CodingKeys: String, CodingKey, CaseIterable {
        case schemaVersion, id, kind, title, source, space, createdAt, starred, note, files, box, colours, fonts, motion, prompt, code, board, book, editedAt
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
        prompt = try c.decodeIfPresent(PromptInfo.self, forKey: .prompt)
        code = try c.decodeIfPresent(CodeInfo.self, forKey: .code)
        board = try c.decodeIfPresent(BoardInfo.self, forKey: .board)
        book = try c.decodeIfPresent(BookInfo.self, forKey: .book)
        if let edited = try c.decodeIfPresent(String.self, forKey: .editedAt) {
            guard let date = ISODate.parse(edited) else {
                throw DecodingError.dataCorruptedError(forKey: .editedAt, in: c, debugDescription: "editedAt is not an ISO 8601 date: \(edited)")
            }
            editedAt = date
        }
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
        try c.encodeIfPresent(prompt, forKey: .prompt)
        try c.encodeIfPresent(code, forKey: .code)
        try c.encodeIfPresent(board, forKey: .board)
        try c.encodeIfPresent(book, forKey: .book)
        try c.encodeIfPresent(editedAt.map(ISODate.format), forKey: .editedAt)
    }
}

/// How a prompt's text is written: `prompt.txt` or `prompt.md`.
public enum TextFormat: String, Sendable, Hashable, CaseIterable {
    case text, markdown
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
    case tooManySettings
    case badSetting
    case tooManyVariables
    case badLanguage(String)
    case tooManyResults
    case tooManyBoardItems
    case captionTooLong
    case badBook(String)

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
        case .tooManySettings: "A prompt can have at most \(Save.Limits.settings) settings."
        case .badSetting: "A prompt setting needs a key of 1 to 60 characters and a value of at most 4000."
        case .tooManyVariables: "A prompt can keep defaults for at most \(Save.Limits.variables) variables."
        case .badLanguage(let id): "\(id) is not a language id: use 1 to 24 lower case letters or digits."
        case .tooManyResults: "A prompt can have at most \(Save.Limits.results) results."
        case .tooManyBoardItems: "A board can have at most \(Save.Limits.boardItems) pictures."
        case .captionTooLong: "A caption is longer than \(Save.Limits.caption) characters."
        case .badBook(let detail): "The book's \(detail)."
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
        try validateKinds()
    }

    /// The prompt, code and board rules of `schema/save.schema.json`. Lengths are counted in
    /// Unicode code points, as the schema's `maxLength` counts them.
    private func validateKinds() throws {
        if let prompt {
            let settings = prompt.settings ?? []
            guard settings.count <= Limits.settings else { throw SaveValidationError.tooManySettings }
            for setting in settings {
                let keyLength = setting.key.unicodeScalars.count
                guard (1...Limits.settingKey).contains(keyLength), setting.value.unicodeScalars.count <= Limits.settingValue else {
                    throw SaveValidationError.badSetting
                }
            }
            guard (prompt.variables ?? []).count <= Limits.variables else { throw SaveValidationError.tooManyVariables }
        }
        if let language = code?.language, !Self.isLanguageID(language) {
            throw SaveValidationError.badLanguage(language)
        }
        guard (files?.results ?? []).count <= Limits.results else { throw SaveValidationError.tooManyResults }
        if let items = board?.items {
            guard items.count <= Limits.boardItems else { throw SaveValidationError.tooManyBoardItems }
            for item in items where (item.caption?.unicodeScalars.count ?? 0) > Limits.caption {
                throw SaveValidationError.captionTooLong
            }
        }
        try book?.validate()
    }

    /// `^[a-z0-9]{1,24}$`
    static func isLanguageID(_ id: String) -> Bool {
        let scalars = id.unicodeScalars
        return (1...24).contains(scalars.count) && scalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
    }

    /// Limits from `schema/save.schema.json` and `packages/core/src/save.ts`.
    public enum Limits {
        public static let promptText = 1_000_000
        public static let codeText = 2_000_000
        public static let results = 12
        public static let boardItems = 60
        public static let settings = 40
        public static let settingKey = 60
        public static let settingValue = 4000
        public static let variables = 40
        public static let caption = 500
        public static let bookAuthors = 20
        /// The most `highlights.md` holds, in UTF 8 bytes.
        public static let highlightsText = 5_000_000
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
