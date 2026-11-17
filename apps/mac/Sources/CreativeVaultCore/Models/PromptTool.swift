import Foundation

/// The AI tool a prompt was written for, the twin of `PROMPT_TOOLS` in
/// `packages/core/src/prompt.ts`. Shown as text only, as a label of where the prompt was
/// written, never as a logo.
public enum PromptTool: String, CaseIterable, Sendable {
    case midjourney, kling, veo, runway, sora, claude, chatgpt, other

    /// The name shown. `other` shows the prompt's own `toolName` instead.
    public var displayName: String {
        switch self {
        case .midjourney: "Midjourney"
        case .kling: "Kling"
        case .veo: "Veo"
        case .runway: "Runway"
        case .sora: "Sora"
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        case .other: "Other"
        }
    }

    /// The sites a prompt is saved from, matched on the domain or any subdomain.
    public var domains: [String] {
        switch self {
        case .midjourney: ["midjourney.com"]
        case .kling: ["klingai.com"]
        case .veo: ["labs.google"]
        case .runway: ["runwayml.com"]
        case .sora: ["sora.com", "sora.chatgpt.com"]
        case .claude: ["claude.ai"]
        case .chatgpt: ["chatgpt.com", "chat.openai.com"]
        case .other: []
        }
    }

    /// The tool of a page's domain, or nil for any other site. Sora is checked before
    /// ChatGPT, so `sora.chatgpt.com` is Sora.
    public static func forDomain(_ domain: String) -> PromptTool? {
        var host = domain.lowercased().trimmingCharacters(in: .whitespaces)
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty else { return nil }
        return allCases.first { tool in
            tool.domains.contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }

    /// The name to show for a prompt's tool: the table's name, else `toolName`, else the raw
    /// id with its first letter in upper case. Nil when the prompt names no tool, or `other`
    /// with no name of its own.
    public static func name(of prompt: Save.PromptInfo?) -> String? {
        guard let prompt else { return nil }
        let own = prompt.toolName?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let tool = prompt.tool, !tool.isEmpty else {
            return own?.isEmpty == false ? own : nil
        }
        if let known = PromptTool(rawValue: tool), known != .other { return known.displayName }
        if let own, !own.isEmpty { return own }
        // `other` without its own name names nothing: no tool on the card or in Copy for AI.
        if tool == PromptTool.other.rawValue { return nil }
        return tool.prefix(1).uppercased() + tool.dropFirst()
    }
}
