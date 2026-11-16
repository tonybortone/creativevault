import Foundation

/// What the clipboard holds when ⌘V is pressed in the library, read by the app from
/// `NSPasteboard`. No AppKit here, so the plan is tested on its own.
public struct PasteInput: Sendable {
    /// Files copied in the Finder.
    public var fileURLs: [URL]
    /// Pictures on the clipboard that are not files.
    public var imageCount: Int
    public var string: String?
    /// `public.url`
    public var webAddress: String?
    /// `org.chromium.source-url`: the page Chrome copied the text from.
    public var sourceURL: String?

    public init(fileURLs: [URL] = [], imageCount: Int = 0, string: String? = nil, webAddress: String? = nil, sourceURL: String? = nil) {
        self.fileURLs = fileURLs
        self.imageCount = imageCount
        self.string = string
        self.webAddress = webAddress
        self.sourceURL = sourceURL
    }
}

/// What a paste becomes.
public enum PastePlan: Equatable, Sendable {
    /// The same as dropping those files on the window.
    case files([URL])
    case prompt(text: String, format: TextFormat, skill: Save.PromptInfo.Skill?, source: PasteSource)
    case code(text: String, language: String, source: PasteSource)
    case refuse(PasteRefusal)
}

/// Where pasted text came from: the page Chrome names, scrubbed, or this Mac.
public struct PasteSource: Equatable, Sendable {
    public var url: String
    public var domain: String
    /// The prompt's tool, from the page's domain, or `claude` for a skill.
    public var tool: String?

    public init(url: String, domain: String, tool: String? = nil) {
        self.url = url
        self.domain = domain
        self.tool = tool
    }

    /// A paste with no page behind it.
    public static let clipboard = PasteSource(url: "file:clipboard", domain: "This Mac")
}

/// Why nothing was saved. Each has its own toast.
public enum PasteRefusal: Equatable, Sendable {
    case nothing, picture, webAddress, tooLong(SaveKind)
}

public enum ClipboardSave {
    /// The plan for a paste, first match wins: files; a lone web address (refused in this
    /// release); text, as code when it looks like code and as a prompt otherwise; a picture
    /// with no text (refused in this release); nothing.
    public static func plan(_ input: PasteInput) -> PastePlan {
        if !input.fileURLs.isEmpty { return .files(input.fileURLs) }

        let text = input.string.map(TextFiles.normaliseLineEnds)
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if isLoneWebAddress(trimmed) { return .refuse(.webAddress) }
        if trimmed.isEmpty, let address = input.webAddress?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty {
            return .refuse(.webAddress)
        }

        if let text, !trimmed.isEmpty {
            let isCode = CodeLanguage.isJSON(trimmed) || CodeLanguage.looksLikeCode(text)
            let kind: SaveKind = isCode ? .code : .prompt
            if TextFiles.tooLong(text, for: kind) { return .refuse(.tooLong(kind)) }
            var source = pageSource(input.sourceURL) ?? .clipboard
            if isCode {
                source.tool = nil
                return .code(text: text, language: CodeLanguage.detectLanguage(text), source: source)
            }
            let skill = PromptText.skill(in: text)
            if skill != nil { source.tool = PromptTool.claude.rawValue }
            return .prompt(text: text, format: skill == nil ? .text : .markdown, skill: skill, source: source)
        }

        if input.imageCount > 0 { return .refuse(.picture) }
        return .refuse(.nothing)
    }

    /// One http or https address and nothing else.
    static func isLoneWebAddress(_ text: String) -> Bool {
        guard !text.isEmpty, !text.contains(where: \.isWhitespace),
              let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              components.host?.isEmpty == false
        else { return false }
        return true
    }

    /// The page Chrome copied from, scrubbed, with the tool its domain names.
    static func pageSource(_ sourceURL: String?) -> PasteSource? {
        guard let raw = sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines), isLoneWebAddress(raw) else { return nil }
        let url = URLScrub.scrub(raw)
        guard let domain = URLScrub.domain(of: url) else { return nil }
        return PasteSource(url: url, domain: domain, tool: PromptTool.forDomain(domain)?.rawValue)
    }
}
