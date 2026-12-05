import Foundation

/// Builds what Copy for AI puts on the clipboard (docs/spec.md, section 5).
///
/// ```
/// ## Linear hero (section)
/// Source: https://linear.app
/// Fonts: Inter 600, Inter 400
/// Colours: #0A0A0A, #5E6AD2, #F7F8F8
/// ```html
/// <section class="hero">…</section>
/// ```
/// Screenshot: attached
/// ```
/// That is a save with code inside: a section, a page, an icon, and the fonts and colours
/// saves. An image save attaches its original image instead ("Image: attached, the original
/// file"). What is included follows Settings › Copy for AI. Animations, links, posts, videos
/// and images paste their content instead, never code (`CopyForAI+Content.swift`).
public enum CopyForAI {
    public struct Input: Sendable {
        public var save: Save
        public var html: String?
        public var css: String?
        public var hasScreenshot: Bool
        /// The save has its original image (an image save), attached in place of a screenshot.
        public var hasImage: Bool
        /// An animation's video goes on the clipboard as a file.
        public var hasVideo: Bool
        /// The whole text of a prompt or a code save (`LibraryStore.readSaveText`).
        public var text: String?
        /// How many pictures a prompt made.
        public var results: Int
        /// A board's captions, in picture order, empty strings for pictures without one.
        public var captions: [String]
        /// The picture that goes on the clipboard with the text.
        public var attachment: Attachment
        /// A book's number of highlights when `text` holds only the first of them, as the MCP
        /// helper cuts a long `highlights.md`. Nil when `text` is the whole file.
        public var highlightsTotal: Int?

        /// What goes on the clipboard next to the text. One item, since chats read only the
        /// first.
        public enum Attachment: Sendable, Hashable {
            case none, screenshot, image
            /// Several pictures on one numbered sheet (`ContactSheet`).
            case contactSheet
            /// An animation's video file.
            case video
        }

        public init(
            save: Save,
            html: String? = nil,
            css: String? = nil,
            hasScreenshot: Bool = false,
            hasImage: Bool = false,
            hasVideo: Bool = false,
            text: String? = nil,
            results: Int = 0,
            captions: [String] = [],
            attachment: Attachment? = nil
        ) {
            self.save = save
            self.html = html
            self.css = css
            self.hasScreenshot = hasScreenshot
            self.hasImage = hasImage
            self.hasVideo = hasVideo
            self.text = text
            self.results = results
            self.captions = captions
            self.attachment = attachment ?? (hasVideo ? .video : hasImage ? .image : hasScreenshot ? .screenshot : .none)
        }
    }

    public static func build(_ input: Input, settings: CopyForAISettings) -> String {
        switch settings.format {
        case .markdown: markdown(input, settings: settings)
        case .json: json(input, settings: settings)
        }
    }

    /// The source to name, or nil for the app's own stand ins: `file:clipboard` (a paste),
    /// `file:board` and `file:<name>` (an import). They say only "This Mac", so the line is left
    /// out. A page opened from a file keeps its real `file://` address.
    static func sourceURL(_ save: Save) -> String? {
        let url = save.source.url
        guard url.lowercased().hasPrefix("file:") else { return url }
        return url.lowercased().hasPrefix("file://") ? url : nil
    }

    public static func markdown(_ input: Input, settings: CopyForAISettings) -> String {
        if let lines = kindMarkdown(input, settings: settings) { return lines.joined(separator: "\n") }
        let save = input.save
        var lines = ["## \(save.displayTitle) (\(save.kind.rawValue))"]
        if settings.sourceLink, let source = sourceURL(save) {
            lines.append("Source: \(source)")
        }
        if settings.fontsAndColours {
            if let fonts = fontsLine(save.fonts) { lines.append("Fonts: \(fonts)") }
            if let colours = save.colours, !colours.isEmpty {
                lines.append("Colours: \(colours.map { $0.hex.uppercased() }.joined(separator: ", "))")
            }
        }
        if settings.code {
            if let html = nonEmpty(input.html) { lines.append(contentsOf: codeBlock(html, language: "html")) }
            if let css = nonEmpty(input.css) { lines.append(contentsOf: codeBlock(css, language: "css")) }
        }
        if settings.screenshot && input.hasImage {
            lines.append("Image: attached, the original file")
        } else if settings.screenshot && input.hasScreenshot {
            lines.append("Screenshot: attached")
        }
        return lines.joined(separator: "\n")
    }

    public static func json(_ input: Input, settings: CopyForAISettings) -> String {
        if let object = kindJSON(input, settings: settings) { return serialised(object) }
        let save = input.save
        var object: [String: Any] = ["title": save.displayTitle, "kind": save.kind.rawValue]
        if settings.sourceLink, let source = sourceURL(save) {
            object["source"] = source
        }
        if settings.fontsAndColours {
            if let fonts = save.fonts, !fonts.isEmpty {
                object["fonts"] = fonts.map { font -> [String: Any] in
                    var entry: [String: Any] = ["family": font.family]
                    if let weights = font.weights { entry["weights"] = weights }
                    if let usage = font.usage { entry["usage"] = usage }
                    return entry
                }
            }
            if let colours = save.colours, !colours.isEmpty {
                object["colours"] = colours.map { colour -> [String: Any] in
                    var entry: [String: Any] = ["hex": colour.hex.uppercased()]
                    if let name = colour.name { entry["name"] = name }
                    if let role = colour.role { entry["role"] = role }
                    return entry
                }
            }
        }
        if settings.code {
            var code: [String: Any] = [:]
            if let html = nonEmpty(input.html) { code["html"] = html }
            if let css = nonEmpty(input.css) { code["css"] = css }
            if !code.isEmpty { object["code"] = code }
        }
        if settings.screenshot && input.hasImage {
            object["image"] = "attached, the original file"
        } else if settings.screenshot && input.hasScreenshot {
            object["screenshot"] = "attached"
        }
        return serialised(object)
    }

    static func serialised(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// "Inter 600, Inter 400". A font without weights is listed by family only.
    static func fontsLine(_ fonts: [Save.FontInfo]?) -> String? {
        guard let fonts, !fonts.isEmpty else { return nil }
        var parts: [String] = []
        for font in fonts {
            if let weights = font.weights, !weights.isEmpty {
                parts.append(contentsOf: weights.map { "\(font.family) \($0)" })
            } else {
                parts.append(font.family)
            }
        }
        return parts.joined(separator: ", ")
    }

    /// A fenced block. The fence grows when the code itself contains backticks.
    static func codeBlock(_ code: String, language: String) -> [String] {
        var fence = "```"
        while code.contains(fence) { fence += "`" }
        return ["\(fence)\(language)", code.trimmingCharacters(in: .newlines), fence]
    }

    /// The toast after a copy says what went along: "Copied for AI: code, 4 colours and a
    /// screenshot". `attached` is whether a picture made it onto the clipboard.
    public static func summary(_ input: Input, settings: CopyForAISettings, attached: Bool) -> String {
        if let summary = kindSummary(input, attached: attached) { return summary }
        var parts: [String] = []
        if settings.code, nonEmpty(input.html) != nil || nonEmpty(input.css) != nil { parts.append("code") }
        if settings.fontsAndColours {
            let colours = input.save.colours?.count ?? 0
            let fonts = input.save.fonts?.count ?? 0
            if colours > 0 { parts.append(colours == 1 ? "1 colour" : "\(colours) colours") }
            if fonts > 0 { parts.append(fonts == 1 ? "1 font" : "\(fonts) fonts") }
        }
        if attached { parts.append(input.hasImage ? "the image" : "a screenshot") }
        guard let last = parts.popLast() else { return "Copied for AI" }
        return "Copied for AI: " + (parts.isEmpty ? last : parts.joined(separator: ", ") + " and " + last)
    }

    static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    /// `text` without the white space at its end, the same as replacing `\s+$` with nothing,
    /// in one pass from the end. That regular expression tries again from every space of a long
    /// run, so its time grows with the square of the run.
    public static func trimmingTrailingWhitespace(_ text: String) -> String {
        let scalars = text.unicodeScalars
        var end = scalars.endIndex
        while end > scalars.startIndex {
            let last = scalars.index(before: end)
            guard scalars[last].properties.isWhitespace else { break }
            end = last
        }
        return String(scalars[..<end])
    }
}
