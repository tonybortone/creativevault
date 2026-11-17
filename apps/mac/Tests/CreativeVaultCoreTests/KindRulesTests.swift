import Foundation
import ImageIO
import Testing
@testable import CreativeVaultCore

/// The minimum cases of `save-kinds.md` 1.5, until `SharedFixtureTests` reads the same cases
/// from `schema/fixtures/` that TypeScript reads.
@Suite("Shared rules of prompts and code")
struct KindRulesTests {
    // MARK: Variables

    func names(_ text: String, _ format: TextFormat = .text) -> [String] {
        PromptText.variables(in: text, format: format).map(\.name)
    }

    @Test("which braces are variables")
    func variables() {
        #expect(names("a {subject} portrait") == ["subject"])
        #expect(names("a {{subject}} portrait") == ["subject"])
        let both = PromptText.variables(in: "{subject} and {{subject}} and {Subject}", format: .text)
        #expect(both.count == 1)
        #expect(both.first?.key == "subject")
        #expect(both.first?.name == "subject", "the first spelling is shown")
        #expect(both.first?.count == 3)
        #expect(names("{main  colour} on {Main colour}") == ["main colour"])
        #expect(names("a fox in {red, blue} --ar {16:9, 1:1}").isEmpty, "Midjourney permutations")
        #expect(names(#"{"a": 1}"#).isEmpty, "JSON")
        #expect(names("{{#each items}}{{this}}{{/each}}") == ["this"], "Handlebars blocks stay")
        #expect(names("unmatched {{name} here").isEmpty)
        #expect(names("{1x} scale").isEmpty, "a name starts with a letter")
        #expect(names("🦊{subject}🦊") == ["subject"])
        #expect(names("{\(String(repeating: "a", count: 41))}").isEmpty, "at most 40 characters")
    }

    @Test("braces in code are variables only in plain text")
    func variablesInCode() {
        let text = "Use {tone}.\n\n```js\nconst a = {b}\n```\n\nAnd `{inline}` too."
        #expect(names(text, .markdown) == ["tone"])
        #expect(names(text, .text) == ["tone", "b", "inline"])
        #expect(names("~~~\n{x}\n~~~\n{y}", .markdown) == ["y"])
        #expect(names("```\n{open} block never closed", .markdown).isEmpty)
    }

    @Test("at most 40 variables; past that the text stays as written")
    func fortyVariables() {
        let text = (1...41).map { "{v\($0)x}" }.joined(separator: " ").replacingOccurrences(of: "{v", with: "{var")
        let found = PromptText.variables(in: text, format: .text)
        #expect(found.count == 40)
        let filled = PromptText.fill(text, format: .text, values: ["var41x": "late", "var1x": "early"])
        #expect(filled.hasPrefix("early "))
        #expect(filled.hasSuffix("{var41x}"))
    }

    @Test("fill replaces both brace styles and keeps empty ones as written")
    func fill() {
        let text = "a {subject} and {{Subject}} in {colour}"
        #expect(PromptText.fill(text, format: .text, values: ["subject": "fox", "colour": ""]) == "a fox and fox in {colour}")
        #expect(PromptText.fill(text, format: .text, values: ["Subject": "owl"]) == "a owl and owl in {colour}")
        #expect(PromptText.fill(text, format: .text, values: [:]) == text)
        #expect(PromptText.fill("🦊{subject}🦊", format: .text, values: ["subject": "fox"]) == "🦊fox🦊")
    }

    // MARK: Languages

    @Test("language from a page hint")
    func hints() {
        #expect(CodeLanguage.languageFromHint("language-ts") == "typescript")
        #expect(CodeLanguage.languageFromHint("lang-js") == "javascript")
        #expect(CodeLanguage.languageFromHint("hljs language-python") == "python")
        #expect(CodeLanguage.languageFromHint("highlight-source-swift") == "swift")
        #expect(CodeLanguage.languageFromHint("highlight-ts") == "typescript")
        #expect(CodeLanguage.languageFromHint("brush: js") == "javascript")
        #expect(CodeLanguage.languageFromHint("brush: js; gutter: false") == "javascript")
        #expect(CodeLanguage.languageFromHint("tsx") == "tsx")
        #expect(CodeLanguage.languageFromHint("code-block") == nil)
    }

    @Test("language from a file name")
    func fileNames() {
        #expect(CodeLanguage.languageFromFileName("useDebounce.ts") == "typescript")
        #expect(CodeLanguage.languageFromFileName("App.tsx") == "tsx")
        #expect(CodeLanguage.languageFromFileName("main.rs") == "rust")
        #expect(CodeLanguage.languageFromFileName("Card.vue") == "vue")
        #expect(CodeLanguage.languageFromFileName("query.sql") == "sql")
        #expect(CodeLanguage.languageFromFileName("Makefile") == nil)
        #expect(CodeLanguage.extensionFor("typescript") == "ts")
        #expect(CodeLanguage.extensionFor("nope") == "txt")
        #expect(CodeLanguage.languageName("csharp") == "C#")
    }

    @Test("language from the text", arguments: [
        (#"{"a": 1, "b": [true]}"#, "json"),
        ("[1, 2, 3]", "json"),
        (#"<?xml version="1.0"?><a/>"#, "xml"),
        (#"<section class="hero"><h1>Hi</h1></section>"#, "html"),
        ("<template>\n  <div>{{ msg }}</div>\n</template>\n<script setup>\nconst msg = 'hi'\n</script>", "html"),
        (".hero {\n  color: #5E6AD2;\n  padding: 24px;\n}", "css"),
        ("$brand: #5E6AD2;\n.hero {\n  color: $brand;\n  &:hover { opacity: 0.8; }\n}", "scss"),
        ("name: creativevault\nversion: 1\nprivate: true", "yaml"),
        ("steps:\n  - checkout\n  - build", "yaml"),
        ("server:\n  ports:\n    http:", "yaml"),
        ("def greet(name):\n    return f'Hi {name}'", "python"),
        ("import SwiftUI\n\nstruct Card: View {\n    var body: some View { Text(\"Hi\") }\n}", "swift"),
        ("package main\n\nfunc main() {\n\tx := 1\n}", "go"),
        ("fn main() {\n    let mut x = 1;\n}", "rust"),
        ("void main() {\n  gl_FragColor = vec4(1.0);\n}", "glsl"),
        ("$ npm install creativevault", "shell"),
        ("#!/usr/bin/env bash\nset -e", "shell"),
        ("interface Props {\n  title: string\n}", "typescript"),
        ("export function Card({ title }: { title: string }) {\n  return <h1>{title}</h1>\n}", "tsx"),
        ("const add = (a, b) => a + b;", "javascript"),
        ("export default function Card() {\n  return (<div>Hi</div>)\n}", "jsx"),
        ("SELECT id, title FROM saves WHERE starred = 1", "sql"),
        ("A calm morning over the sea, soft light.", "text"),
    ])
    func detect(text: String, language: String) {
        #expect(CodeLanguage.detectLanguage(text) == language)
    }

    @Test("looks like code or not")
    func looksLikeCode() {
        #expect(CodeLanguage.looksLikeCode(ClipboardSaveTests.typeScript))
        #expect(CodeLanguage.looksLikeCode(#"{"a": 1}"#))
        #expect(!CodeLanguage.looksLikeCode("I walked to the shop this morning and bought some bread for the week."))
        #expect(!CodeLanguage.looksLikeCode("- apples\n- pears\n- bread"))
        #expect(!CodeLanguage.looksLikeCode("a neon fox portrait, rim light --ar 16:9 --v 7"))
        let mostlyProse = """
        Write a short guide for new users of the app, in a warm and plain voice.
        Explain how saving a part of a page works, step by step, for a designer.
        Keep every sentence short and never use jargon that a beginner would not know.
        Show this example where it fits best in the text for the reader.
        ```js
        const save = await vault.save(part);
        ```
        End with one line that tells them where to find their saves later on.
        """
        #expect(!CodeLanguage.looksLikeCode(mostlyProse))
    }

    @Test("code titles")
    func codeTitles() {
        #expect(CodeLanguage.codeTitle("x", language: "typescript", fileName: "useDebounce.ts") == "useDebounce.ts")
        #expect(CodeLanguage.codeTitle("export function useDebounce() {}", language: "typescript") == "useDebounce")
        #expect(CodeLanguage.codeTitle("class Card {}", language: "javascript") == "Card")
        #expect(CodeLanguage.codeTitle("const theme = {}", language: "javascript") == "theme")
        #expect(CodeLanguage.codeTitle("export default function Hero() {}", language: "jsx") == "Hero")
        #expect(CodeLanguage.codeTitle("def greet(name):", language: "python") == "greet")
        #expect(CodeLanguage.codeTitle("func load() {}", language: "swift") == "load")
        #expect(CodeLanguage.codeTitle("struct Card: View {}", language: "swift") == "Card")
        #expect(CodeLanguage.codeTitle("fn main() {}", language: "rust") == "main")
        #expect(CodeLanguage.codeTitle(".hero h1 {\n  color: red;\n}", language: "css") == ".hero h1")
        #expect(CodeLanguage.codeTitle("x = 1", language: "typescript") == "TypeScript snippet")
        #expect(CodeLanguage.codeTitle("hello", language: "text") == "Code snippet")
    }

    // MARK: Titles and front matter

    @Test("prompt titles")
    func promptTitles() {
        #expect(PromptText.promptTitle("anything", format: .text, skill: .init(name: "pdf", description: "x")) == "pdf")
        #expect(PromptText.promptTitle("Intro line\n# Real title\nbody", format: .markdown) == "Real title")
        #expect(PromptText.promptTitle("```\n# not a title\n```\n# Title", format: .markdown) == "Title")
        #expect(PromptText.promptTitle("/imagine prompt: a neon fox", format: .text) == "a neon fox")
        #expect(PromptText.promptTitle("**Bold** start", format: .text) == "Bold start")
        #expect(PromptText.promptTitle("\n\n  spaced   out  \n", format: .text) == "spaced out")
        let long = "A portrait of a small red fox in a neon city at night with soft rim light and fog"
        let cut = PromptText.promptTitle(long, format: .text)
        #expect(cut == "A portrait of a small red fox in a neon city at night with…")
        #expect(cut.unicodeScalars.count <= 61)
        let word = String(repeating: "x", count: 70)
        #expect(PromptText.promptTitle(word, format: .text) == String(repeating: "x", count: 60) + "…")
        let family = String(repeating: "a", count: 58) + "👨‍👩‍👧"
        let emoji = PromptText.promptTitle(family, format: .text)
        #expect(emoji == String(repeating: "a", count: 58) + "…", "a family emoji is never split")
        #expect(PromptText.promptTitle("", format: .text) == "Untitled prompt")
        #expect(PromptText.promptTitle("---\nname: x\n---\n", format: .markdown) == "Untitled prompt")
    }

    @Test("front matter: plain, quoted, folded and literal values")
    func frontMatter() {
        let text = """
        ---
        name: "pdf"
        tags:
          - docs
          - forms
        title: 'Reader'
        description: >
          Reads PDF files
          and fills forms.

          Second paragraph.
        notes: |-
          line one
          line two
        ---
        Body
        """
        let values = PromptText.readFrontMatter(text)
        #expect(values?["name"] == "pdf")
        #expect(values?["title"] == "Reader")
        #expect(values?["tags"] == nil, "a list is skipped, the rest still read")
        #expect(values?["description"] == "Reads PDF files and fills forms.\nSecond paragraph.")
        #expect(values?["notes"] == "line one\nline two")
        #expect(PromptText.skill(in: text) == .init(name: "pdf", description: "Reads PDF files and fills forms.\nSecond paragraph."))
    }

    @Test("front matter: not a skill without a description or a closing line")
    func notASkill() {
        #expect(PromptText.skill(in: "---\nname: pdf\n---\nBody") == nil)
        #expect(PromptText.readFrontMatter("---\nname: pdf\ndescription: x\nBody") == nil)
        #expect(PromptText.readFrontMatter("No front matter") == nil)
        #expect(PromptText.skill(in: "---\r\nname: pdf\r\ndescription: Reads PDFs\r\n---\r\n") == .init(name: "pdf", description: "Reads PDFs"))
        let long = PromptText.skill(in: "---\nname: \(String(repeating: "n", count: 150))\ndescription: \(String(repeating: "d", count: 1100))\n---\n")
        #expect(long?.name?.unicodeScalars.count == 100)
        #expect(long?.description?.unicodeScalars.count == 1024)
    }

    @Test("format follows the text one way only")
    func formatAfterEdit() {
        let skill = "---\nname: pdf\ndescription: Reads PDFs\n---\n"
        #expect(PromptText.formatAfterEdit(current: .text, text: skill) == .markdown)
        #expect(PromptText.formatAfterEdit(current: .text, text: "plain") == .text)
        #expect(PromptText.formatAfterEdit(current: .markdown, text: "plain") == .markdown)
    }

    // MARK: Secrets

    @Test("secrets are masked")
    func secrets() {
        let openAI = "sk-" + String(repeating: "a1B2", count: 6)
        #expect(SecretText.mask("key \(openAI) here") == "key [secret removed] here")
        #expect(SecretText.mask("sk-short") == "sk-short")
        #expect(SecretText.mask("ghp_" + String(repeating: "a", count: 36)) == "[secret removed]")
        #expect(SecretText.mask("AKIA" + String(repeating: "A", count: 16)) == "[secret removed]")
        #expect(SecretText.mask("xoxb-1234567890-abc") == "[secret removed]")
        #expect(SecretText.mask("AIza" + String(repeating: "b", count: 35)) == "[secret removed]")
        #expect(SecretText.mask(#"api_key = "abcdefghijkl""#) == #"api_key = "[secret removed]""#)
        #expect(SecretText.mask(#"api_key = "abcdefgh""#) == #"api_key = "abcdefgh""#)
        #expect(SecretText.mask(#"password: 'correct horse battery'"#) == #"password: '[secret removed]'"#)
        let pem = "-----BEGIN RSA PRIVATE KEY-----\nMIIE\nabc\n-----END RSA PRIVATE KEY-----"
        #expect(SecretText.mask("before\n\(pem)\nafter") == "before\n[secret removed]\nafter")
        #expect(SecretText.mask("eyJhbGciOi.eyJzdWIiOi.SflKxwRJSM") == "[secret removed]")
        #expect(SecretText.mask("🔑 \(openAI)") == "🔑 [secret removed]")
        #expect(SecretText.mask("\(openAI) and \(openAI)") == "[secret removed] and [secret removed]")
        #expect(SecretText.containsSecret(openAI))
        #expect(!SecretText.containsSecret("nothing secret"))
    }

    // MARK: Addresses

    @Test("addresses with nothing to remove come back byte for byte")
    func scrubUnchanged() {
        for url in ["https://linear.app/features", "https://stripe.com/#pricing", "https://shop.com/?q=shoes", "https://LINEAR.app/Features", "not a url"] {
            #expect(URLScrub.scrub(url) == url)
        }
    }

    @Test("secret parameters and parameter fragments are removed")
    func scrubChanged() throws {
        func parts(_ url: String) -> (names: [String], fragment: String?) {
            let components = URLComponents(string: URLScrub.scrub(url))
            return (components?.queryItems?.map(\.name) ?? [], components?.fragment)
        }
        #expect(parts("https://a.com/x?token=abc&q=1").names == ["q"])
        #expect(parts("https://a.com/cb#access_token=abc&state=1").fragment == nil)
        #expect(parts("https://s3.amazonaws.com/f.png?X-Amz-Signature=abc&X-Amz-Date=1&v=2").names == ["v"])
        #expect(parts("https://a.com/oauth?code=abc&state=xyz").names.isEmpty)
        #expect(URLScrub.scrub("https://a.com/oauth?code=abc&state=xyz") == "https://a.com/oauth")
        #expect(parts("https://a.com/invite?email=a@b.co&ref=x").names == ["ref"])
        #expect(parts("https://a.com/?keyword=fox&codec=h264").names == ["keyword", "codec"], "whole words only")
        #expect(URLScrub.domain(of: "https://www.GitHub.com/acme") == "github.com")
    }
}

@Suite("Search in prompts, code and boards")
struct KindBodySearchTests {
    static func item(_ id: String, kind: SaveKind, title: String, note: String? = nil, configure: (inout Save) -> Void = { _ in }) -> SavedItem {
        var save = Sample.save(kind: kind, title: title)
        save.id = id
        save.note = note
        configure(&save)
        return SavedItem(save: save, folderURL: URL(fileURLWithPath: "/tmp/\(id)"), spaceFolder: "inspiration")
    }

    static let items: [SavedItem] = [
        item("prompt", kind: .prompt, title: "Neon fox") { $0.prompt = .init(tool: "midjourney", settings: [.init(key: "seed", value: "1234")]) },
        item("skill", kind: .prompt, title: "PDF reader") { $0.prompt = .init(tool: "claude", format: "markdown", skill: .init(name: "pdf", description: "Reads PDFs")) },
        item("code", kind: .code, title: "useDebounce") { $0.code = .init(language: "swift") },
        item("board", kind: .board, title: "Mira") { $0.board = .init(items: [.init(file: "board/1.png", caption: "Yellow scarf")]) },
        item("noted", kind: .prompt, title: "Owl", note: "lantern for March"),
    ]

    static let bodies: [String: String] = [
        "prompt": "a fox in a lantern lit alley\nseed 1234",
        "skill": "Use this skill for invoices",
        "code": "func debounce() { lantern() }",
        "board": "Yellow scarf",
        "noted": "an owl with a lantern",
    ]

    let index = SearchIndex(snapshot: LibrarySnapshot(items: items), bodyText: { bodies[$0.id] })

    @Test("a word in the text finds its save, with the reason")
    func bodyReasons() {
        let hits = index.search("lantern")
        let byID = Dictionary(uniqueKeysWithValues: hits.map { ($0.id, $0) })
        #expect(byID["prompt"]?.reason == .inPrompt)
        #expect(byID["prompt"]?.score == 16)
        #expect(byID["code"]?.reason == .code)
        #expect(index.search("scarf").first?.reason == .inCaption)
        #expect(SearchReason.inPrompt.label == "in prompt")
        #expect(SearchReason.inCaption.label == "in caption")
    }

    @Test("a note keeps its 20 when the text holds the word too")
    func noteFirst() {
        let hit = index.search("lantern").first { $0.id == "noted" }
        #expect(hit?.score == 20)
        #expect(hit?.reason == .note)
    }

    @Test("tool, language and skill find their saves at the kind score")
    func kindWords() {
        #expect(index.search("midjourney").map(\.id) == ["prompt"])
        #expect(index.search("swift").map(\.id) == ["code"])
        #expect(index.search("skill").map(\.id).contains("skill"))
        #expect(index.search("1234").map(\.id) == ["prompt"], "a seed finds its prompt")
        #expect(index.search("invo").first?.score == 16)
        #expect(index.search("voices").first?.score == 12, "inside a word, 3 letters or more")
    }
}

@Suite("Contact sheet and board cover")
struct ContactSheetTests {
    static func pictures(_ count: Int) throws -> [URL] {
        let folder = try TempLibrary(copyFixture: false).root
        return try (1...count).map { index in
            let url = folder.appendingPathComponent("\(index).png")
            try Sample.png.write(to: url)
            return url
        }
    }

    static func size(of data: Data?) -> CGSize? {
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGSize(width: width, height: height)
    }

    @Test("six pictures make a PNG within 2048 px; twenty make twelve cells")
    func sheet() async throws {
        let six = await ContactSheet.render(images: try Self.pictures(6), numbered: true)
        let size = try #require(Self.size(of: six))
        #expect(max(size.width, size.height) <= 2048)
        #expect(size.width > size.height, "three columns, two rows")
        #expect(ContactSheet.grid(for: 12) == (4, 3))
        // The sheet render draws for twenty is the 4 by 3 sheet of twelve, not a 5 by 4 grid.
        let twentySheet = await ContactSheet.render(images: try Self.pictures(20), numbered: true)
        let twelveSheet = await ContactSheet.render(images: try Self.pictures(12), numbered: true)
        let twenty = try #require(Self.size(of: twentySheet))
        #expect(twenty == Self.size(of: twelveSheet))
        #expect(await ContactSheet.render(images: [], numbered: true) == nil)
    }

    @Test("the cover is a 16:10 JPEG in the card's collage")
    func cover() throws {
        let data = BoardCover.render(images: try Self.pictures(3))
        #expect(Self.size(of: data) == CGSize(width: 1600, height: 1000))
        let canvas = CGSize(width: 1600, height: 1000)
        #expect(BoardCover.frames(count: 1, in: canvas, gap: 12) == [CGRect(origin: .zero, size: canvas)])
        #expect(BoardCover.frames(count: 2, in: canvas, gap: 12).map(\.height) == [1000, 1000])
        let three = BoardCover.frames(count: 3, in: canvas, gap: 12)
        #expect(three[0].height == 1000 && three[1].height == three[2].height && three[1].minX == three[2].minX)
        #expect(BoardCover.frames(count: 9, in: canvas, gap: 12).count == 4)
        #expect(BoardCover.render(images: []) == nil)
    }
}

@Suite("Code highlighter")
struct CodeHighlighterTests {
    static let samples: [(String, String)] = [
        ("typescript", ClipboardSaveTests.typeScript + "\n// done\n/* block */ const n = 0x1F + 1.5e-3; `tpl ${n}`"),
        ("swift", "import SwiftUI\n@State var count = 0\nstruct Card: View { let title: String = \"Hi\" }"),
        ("python", "@dataclass\nclass Fox:\n    \"\"\"Doc\nstring\"\"\"\n    def run(self): return 1 # note"),
        ("shell", "#!/bin/zsh\nexport NAME=\"fox\"\necho $NAME ${HOME} # comment"),
        ("sql", "SELECT id FROM saves -- comment\nWHERE title = 'fox' AND n > 2"),
        ("html", "<!-- c --><section class=\"hero\" data-x='1'><h1>Hi</h1><br/></section>"),
        ("css", ".hero, a:hover {\n  color: #5E6AD2;\n  margin: -4px 0 !important;\n}\n@media (max-width: 600px) { .a { padding: 2rem } }"),
        ("scss", "$brand: #fff;\n.a { &:hover { color: $brand; } // line\n}"),
        ("json", #"{"name": "fox", "n": -1.5e3, "ok": true, "list": [null, 2]}"#),
        ("yaml", "# top\nname: fox\nlist:\n  - one\n  - \"two\"\nok: true\nport: 8080"),
    ]

    @Test("tokens stay inside the text, in order, never overlapping")
    func tokensAreSane() {
        for (language, text) in Self.samples {
            let tokens = CodeHighlighter.tokens(in: text, language: language)
            #expect(!tokens.isEmpty, "\(language)")
            var end = text.startIndex
            for token in tokens {
                #expect(token.range.lowerBound >= end, "\(language) overlaps at \(text[token.range])")
                #expect(token.range.upperBound <= text.endIndex)
                end = token.range.upperBound
            }
        }
    }

    @Test("roles where they belong")
    func roles() {
        func role(_ word: String, in text: String, _ language: String) -> CodeToken.Role? {
            CodeHighlighter.tokens(in: text, language: language).first { text[$0.range] == word }?.role
        }
        let ts = "export const n: number = 42 // done\nconst s = \"fox\"\nuser.name"
        #expect(role("export", in: ts, "typescript") == .keyword)
        #expect(role("42", in: ts, "typescript") == .number)
        #expect(role("// done", in: ts, "typescript") == .comment)
        #expect(role("\"fox\"", in: ts, "typescript") == .string)
        #expect(role("name", in: ts, "typescript") == .property)
        let html = "<a href=\"/x\">Hi</a>"
        #expect(role("a", in: html, "html") == .tag)
        #expect(role("href", in: html, "html") == .attribute)
        #expect(role("\"/x\"", in: html, "html") == .string)
        let css = ".hero {\n  color: #5E6AD2;\n}"
        #expect(role(".hero", in: css, "css") == .tag)
        #expect(role("color", in: css, "css") == .property)
        #expect(role("#5E6AD2", in: css, "css") == .number)
        let json = #"{"name": "fox"}"#
        #expect(role("\"name\"", in: json, "json") == .property)
        #expect(role("\"fox\"", in: json, "json") == .string)
        #expect(role("name", in: "name: fox", "yaml") == .property)
        #expect(CodeHighlighter.tokens(in: "plain words", language: "text").isEmpty)
        #expect(CodeHighlighter.tokens(in: "", language: "typescript").isEmpty)
    }

    @Test("unfinished strings and comments end with the text")
    func unfinished() {
        for (language, text) in [("typescript", "const a = \"open"), ("typescript", "/* open"), ("html", "<a href=\"x"), ("css", "/* x"), ("python", "\"\"\"open"), ("json", "{\"a\": -")] {
            let tokens = CodeHighlighter.tokens(in: text, language: language)
            #expect(tokens.allSatisfy { $0.range.upperBound <= text.endIndex }, "\(language): \(text)")
        }
    }
}
