import Foundation
import Testing
@testable import CreativeVaultCore

/// Every case in `schema/fixtures/*.json` through its Swift twin, compared the way
/// `packages/core/test/kinds.test.ts` compares it, so the Mac and the extension agree.
@Suite("Shared fixtures")
struct SharedFixtureTests {
    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // CreativeVaultCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // mac
        .deletingLastPathComponent() // apps
        .deletingLastPathComponent() // the repository
        .appendingPathComponent("schema/fixtures", isDirectory: true)

    struct File<Case: Decodable>: Decodable { var cases: [Case] }

    static func cases<Case: Decodable>(_ name: String, as type: Case.Type = Case.self) throws -> [Case] {
        let data = try Data(contentsOf: folder.appendingPathComponent(name))
        let cases = try JSONDecoder().decode(File<Case>.self, from: data).cases
        #expect(!cases.isEmpty, "\(name) has no cases")
        return cases
    }

    static func format(_ value: String?) -> TextFormat { value.flatMap(TextFormat.init(rawValue:)) ?? .text }

    // MARK: Variables

    struct VariableCase: Decodable {
        struct Variable: Decodable { var key: String; var name: String; var count: Int }
        struct Fill: Decodable { var values: [String: String]; var text: String }
        var name: String
        var text: String
        var format: String
        var variables: [Variable]
        var fill: Fill?
    }

    @Test("prompt-variables.json")
    func variables() throws {
        for c in try Self.cases("prompt-variables.json", as: VariableCase.self) {
            let found = PromptText.variables(in: c.text, format: Self.format(c.format))
            #expect(found.map(\.key) == c.variables.map(\.key), "\(c.name)")
            #expect(found.map(\.name) == c.variables.map(\.name), "\(c.name)")
            #expect(found.map(\.count) == c.variables.map(\.count), "\(c.name)")
            if let fill = c.fill {
                #expect(PromptText.fill(c.text, format: Self.format(c.format), values: fill.values) == fill.text, "\(c.name)")
            }
        }
    }

    // MARK: Languages

    struct LanguageCase: Decodable {
        var name: String
        var check: String
        var input: String
        var expected: JSONValue
    }

    @Test("code-language.json")
    func languages() throws {
        for c in try Self.cases("code-language.json", as: LanguageCase.self) {
            let actual: JSONValue
            switch c.check {
            case "hint": actual = CodeLanguage.languageFromHint(c.input).map(JSONValue.string) ?? .null
            case "fileName": actual = CodeLanguage.languageFromFileName(c.input).map(JSONValue.string) ?? .null
            case "detect": actual = .string(CodeLanguage.detectLanguage(c.input))
            case "looksLikeCode": actual = .bool(CodeLanguage.looksLikeCode(c.input))
            case "languageName": actual = .string(CodeLanguage.languageName(c.input))
            default:
                Issue.record("\(c.name): unknown check \(c.check)")
                continue
            }
            #expect(actual == c.expected, "\(c.name)")
        }
    }

    // MARK: Titles

    struct TitleCase: Decodable {
        var name: String
        var `for`: String
        var text: String
        var format: String?
        var language: String?
        var fileName: String?
        var title: String
    }

    @Test("text-titles.json")
    func titles() throws {
        for c in try Self.cases("text-titles.json", as: TitleCase.self) {
            let title = c.for == "prompt"
                ? PromptText.promptTitle(c.text, format: Self.format(c.format), skill: PromptText.skill(in: c.text))
                : CodeLanguage.codeTitle(c.text, language: c.language ?? CodeLanguage.plainText, fileName: c.fileName)
            #expect(title == c.title, "\(c.name)")
        }
    }

    // MARK: Front matter

    struct FrontMatterCase: Decodable {
        struct Skill: Decodable { var name: String; var description: String }
        var name: String
        var text: String
        var skill: Skill?
    }

    @Test("front-matter.json")
    func frontMatter() throws {
        for c in try Self.cases("front-matter.json", as: FrontMatterCase.self) {
            let skill = PromptText.skill(in: c.text)
            #expect(skill?.name == c.skill?.name, "\(c.name)")
            #expect(skill?.description == c.skill?.description, "\(c.name)")
        }
    }

    // MARK: Secrets

    struct SecretCase: Decodable {
        var name: String
        var text: String
        var masked: String
    }

    @Test("secrets.json")
    func secrets() throws {
        for c in try Self.cases("secrets.json", as: SecretCase.self) {
            #expect(SecretText.mask(c.text) == c.masked, "\(c.name)")
            // The spans are not part of the contract, but they never overlap.
            let spans = SecretText.spans(in: c.text)
            for (first, second) in zip(spans, spans.dropFirst()) {
                #expect(first.upperBound <= second.lowerBound, "\(c.name)")
            }
        }
    }

    // MARK: Tool names

    struct ToolCase: Decodable {
        struct Prompt: Decodable { var tool: String?; var toolName: String? }
        var name: String
        var prompt: Prompt
        var toolName: String?
    }

    @Test("tool-names.json")
    func toolNames() throws {
        for c in try Self.cases("tool-names.json", as: ToolCase.self) {
            let prompt = Save.PromptInfo(tool: c.prompt.tool, toolName: c.prompt.toolName)
            #expect(PromptTool.name(of: prompt) == c.toolName, "\(c.name)")
        }
    }

    // MARK: Addresses

    struct URLCase: Decodable {
        var name: String
        var url: String
        var unchanged: Bool?
        var params: [String]?
        var fragment: Bool?
    }

    @Test("scrub-url.json")
    func addresses() throws {
        for c in try Self.cases("scrub-url.json", as: URLCase.self) {
            let out = URLScrub.scrub(c.url)
            if c.unchanged == true {
                #expect(out == c.url, "\(c.name)")
                continue
            }
            let components = URLComponents(string: out)
            #expect(components != nil, "\(c.name): \(out) does not parse")
            #expect((components?.queryItems ?? []).map(\.name) == (c.params ?? []), "\(c.name)")
            #expect((components?.fragment.map { !$0.isEmpty } ?? false) == (c.fragment ?? false), "\(c.name)")
        }
    }
}
