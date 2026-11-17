import Foundation

/// The languages of code saves, the twin of `CODE_LANGUAGES` and its functions in
/// `packages/core/src/code.ts`. Both read the cases in `schema/fixtures/code-language.json`
/// and `text-titles.json`, so the two cannot drift.
public struct CodeLanguage: Hashable, Sendable {
    /// The id kept in `code.language`.
    public var id: String
    /// The name shown: on the card chip, the detail and in Copy for AI.
    public var name: String
    /// The extension of `code/snippet.<ext>`.
    public var ext: String
    /// Page hints and file name extensions that mean this language. Not the list of files
    /// the Mac imports (that is `LibraryStore.ImportKind`).
    public var aliases: [String]

    /// The id of plain text, for a language not known.
    public static let plainText = "text"

    public static let all: [CodeLanguage] = [
        .init(id: "html", name: "HTML", ext: "html", aliases: ["html", "htm", "markup", "xhtml"]),
        .init(id: "xml", name: "XML", ext: "xml", aliases: ["xml", "svg", "plist"]),
        .init(id: "css", name: "CSS", ext: "css", aliases: ["css"]),
        .init(id: "scss", name: "SCSS", ext: "scss", aliases: ["scss", "sass", "less"]),
        .init(id: "javascript", name: "JavaScript", ext: "js", aliases: ["js", "javascript", "mjs", "cjs", "node"]),
        .init(id: "jsx", name: "JSX", ext: "jsx", aliases: ["jsx"]),
        .init(id: "typescript", name: "TypeScript", ext: "ts", aliases: ["ts", "typescript", "mts", "cts"]),
        .init(id: "tsx", name: "TSX", ext: "tsx", aliases: ["tsx"]),
        .init(id: "json", name: "JSON", ext: "json", aliases: ["json", "jsonc", "json5"]),
        .init(id: "swift", name: "Swift", ext: "swift", aliases: ["swift"]),
        .init(id: "python", name: "Python", ext: "py", aliases: ["py", "python", "python3"]),
        .init(id: "ruby", name: "Ruby", ext: "rb", aliases: ["rb", "ruby"]),
        .init(id: "go", name: "Go", ext: "go", aliases: ["go", "golang"]),
        .init(id: "rust", name: "Rust", ext: "rs", aliases: ["rs", "rust"]),
        .init(id: "java", name: "Java", ext: "java", aliases: ["java"]),
        .init(id: "kotlin", name: "Kotlin", ext: "kt", aliases: ["kt", "kts", "kotlin"]),
        .init(id: "c", name: "C", ext: "c", aliases: ["c", "h"]),
        .init(id: "cpp", name: "C++", ext: "cpp", aliases: ["cpp", "cc", "cxx", "hpp", "c++"]),
        .init(id: "csharp", name: "C#", ext: "cs", aliases: ["cs", "csharp", "c#"]),
        .init(id: "php", name: "PHP", ext: "php", aliases: ["php"]),
        .init(id: "shell", name: "Shell", ext: "sh", aliases: ["sh", "bash", "zsh", "shell", "console", "shell-session", "terminal"]),
        .init(id: "sql", name: "SQL", ext: "sql", aliases: ["sql", "postgres", "mysql", "sqlite"]),
        .init(id: "yaml", name: "YAML", ext: "yaml", aliases: ["yml", "yaml"]),
        .init(id: "markdown", name: "Markdown", ext: "md", aliases: ["md", "markdown", "mdx"]),
        .init(id: "graphql", name: "GraphQL", ext: "graphql", aliases: ["graphql", "gql"]),
        .init(id: "glsl", name: "GLSL", ext: "glsl", aliases: ["glsl", "frag", "vert", "wgsl", "shader"]),
        .init(id: "vue", name: "Vue", ext: "vue", aliases: ["vue"]),
        .init(id: "svelte", name: "Svelte", ext: "svelte", aliases: ["svelte"]),
        .init(id: "dart", name: "Dart", ext: "dart", aliases: ["dart"]),
        .init(id: "text", name: "Plain text", ext: "txt", aliases: ["txt", "text", "plain", "plaintext"]),
    ]

    private static let byID: [String: CodeLanguage] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    private static let byAlias: [String: String] = {
        var map: [String: String] = [:]
        for language in all {
            for alias in language.aliases where map[alias] == nil { map[alias] = language.id }
        }
        return map
    }()

    /// The language of an id, or nil for an id the table does not know.
    public static func language(_ id: String) -> CodeLanguage? { byID[id] }

    /// The name shown for a language id. An id the table does not know is plain text, as the
    /// schema reads it.
    public static func languageName(_ id: String) -> String {
        byID[id]?.name ?? byID[plainText]!.name
    }

    /// The extension of `code/snippet.<ext>`: `txt` for a language not known.
    public static func extensionFor(_ id: String) -> String {
        byID[id]?.ext ?? "txt"
    }

    // MARK: From a page or a file

    /// The language a page names for a block: a class or attribute value such as
    /// `language-ts`, `lang-js`, `hljs language-python`, `highlight-source-swift`,
    /// `highlight-ts`, `brush: js`, or a bare alias such as `tsx`.
    public static func languageFromHint(_ hint: String) -> String? {
        let tokens = hint.lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0 == ";" || $0 == "," })
            .map(String.init)
        // Prefixed tokens first, so `js language-python` is Python.
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            if token == "brush:", index + 1 < tokens.count, let id = byAlias[tokens[index + 1]] { return id }
            for prefix in ["language-", "lang-", "highlight-source-", "highlight-", "brush:"] where token.hasPrefix(prefix) {
                if let id = byAlias[String(token.dropFirst(prefix.count))] { return id }
            }
            index += 1
        }
        for token in tokens {
            if let id = byAlias[token] { return id }
        }
        return nil
    }

    /// The language of a file name, by its extension. Nil for a name without one
    /// (`Makefile`) or an extension the table does not know.
    public static func languageFromFileName(_ name: String) -> String? {
        let ext = (name as NSString).pathExtension.lowercased()
        guard !ext.isEmpty else { return nil }
        return byAlias[ext]
    }

    // MARK: From the text

    /// The language of a text by its content. The rules run in order and the first that
    /// holds wins; `text` when none does.
    public static func detectLanguage(_ text: String) -> String {
        let normal = TextFiles.normaliseLineEnds(text)
        let trimmed = normal.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = normal.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        // 1. JSON object or array.
        if isJSON(trimmed) { return "json" }
        // 2. XML.
        if trimmed.hasPrefix("<?xml") { return "xml" }
        // 3. HTML: starts with a tag and closes one.
        if trimmed.hasPrefix("<"), Patterns.closingTag.matches(trimmed) || trimmed.contains("/>") { return "html" }
        // 4. YAML.
        if isYAML(lines) { return "yaml" }
        // 5. CSS, or SCSS.
        if trimmed.contains("{"), lines.contains(where: { Patterns.cssDeclaration.matches($0) }),
           !["function", "=>", "const ", "let ", "return"].contains(where: trimmed.contains) {
            let scss = Patterns.scssVariable.matches(trimmed) || trimmed.contains("@mixin") || trimmed.contains("@include")
                || lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("&") }
            return scss ? "scss" : "css"
        }
        // 6. Swift.
        if ["import SwiftUI", "import Foundation", "import UIKit", "import AppKit", "@State", "@Observable"].contains(where: trimmed.contains)
            || Patterns.swiftView.matches(trimmed) || Patterns.swiftFunc.matches(trimmed) {
            return "swift"
        }
        // 7. Go.
        let firstCodeLine = lines.first { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        if let firstCodeLine, Patterns.goPackage.matches(firstCodeLine) { return "go" }
        if trimmed.contains("func "), trimmed.contains(":=") { return "go" }
        // 8. Rust.
        if Patterns.rustFn.matches(trimmed) || Patterns.rustImpl.matches(trimmed) || ["let mut ", "pub fn ", "use std::"].contains(where: trimmed.contains) {
            return "rust"
        }
        // 9. GLSL and WGSL.
        if ["gl_FragColor", "gl_Position", "@fragment", "@vertex"].contains(where: trimmed.contains) || Patterns.glslUniform.matches(trimmed) {
            return "glsl"
        }
        // 10. Python.
        if Patterns.pythonDef.matches(normal) || Patterns.pythonFrom.matches(normal) || Patterns.pythonClass.matches(normal)
            || trimmed.contains("if __name__ ==") {
            return "python"
        }
        // 11. Shell.
        if let first = lines.first, Patterns.shebang.matches(first) { return "shell" }
        let commands = ["$ ", "npm ", "npx ", "pnpm ", "yarn ", "brew ", "git ", "cd ", "curl "]
        if lines.contains(where: { line in
            let start = line.drop(while: { $0 == " " || $0 == "\t" })
            return commands.contains { start.hasPrefix($0) }
        }) {
            return "shell"
        }
        // 12. TypeScript, or TSX.
        let returnsMarkup = Patterns.returnsMarkup.matches(trimmed)
        if Patterns.tsInterface.matches(trimmed) || Patterns.tsType.matches(trimmed)
            || Patterns.tsAnnotation.matches(trimmed) || trimmed.contains("as const") {
            return returnsMarkup ? "tsx" : "typescript"
        }
        // 13. JavaScript, or JSX.
        if Patterns.jsDeclaration.matches(normal) || Patterns.jsFunction.matches(trimmed) || trimmed.contains("=>")
            || Patterns.jsImport.matches(trimmed) || trimmed.contains("require(")
            || ["export default", "export const", "export function"].contains(where: trimmed.contains) {
            return returnsMarkup ? "jsx" : "javascript"
        }
        // 14. SQL.
        if Patterns.sql.matches(trimmed) { return "sql" }
        // 15.
        return plainText
    }

    /// Whether a text reads as code rather than a prompt or prose: JSON always; otherwise at
    /// least two of four signals, unless most lines are sentences. Midjourney parameters
    /// (`--ar 16:9`, `--v 7`) are removed first, so a prompt with them stays a prompt.
    public static func looksLikeCode(_ text: String) -> Bool {
        let normal = TextFiles.normaliseLineEnds(text)
        if isJSON(normal.trimmingCharacters(in: .whitespacesAndNewlines)) { return true }
        let cleaned = Patterns.midjourneyParameter.replacing(in: normal, with: "")
        let lines = cleaned.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !lines.isEmpty else { return false }
        let count = Double(lines.count)

        let endings: Set<Character> = [";", "{", "}", ")", ","]
        let ending = lines.filter { line in
            line.trimmingCharacters(in: .whitespaces).last.map(endings.contains) ?? false
        }.count
        let signalA = Double(ending) >= count / 3

        let signalB = ["=>", "===", "::", "</", "#include", "func ", "def ", "const ", "import "].contains(where: cleaned.contains)

        let symbols = Set("{}[]();=<>".unicodeScalars)
        var visible = 0
        var symbolCount = 0
        for scalar in cleaned.unicodeScalars where !CharacterSet.whitespacesAndNewlines.contains(scalar) {
            visible += 1
            if symbols.contains(scalar) { symbolCount += 1 }
        }
        let signalC = visible > 0 && Double(symbolCount) / Double(visible) >= 0.06

        let indented = lines.filter { $0.hasPrefix("  ") || $0.hasPrefix("\t") }.count
        let signalD = Double(indented) >= count / 3

        let sentences = lines.filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let last = trimmed.last, [".", "!", "?"].contains(last) else { return false }
            return trimmed.split(whereSeparator: { $0.isWhitespace }).count >= 6
        }.count
        let prose = Double(sentences) > count / 2

        let signals = [signalA, signalB, signalC, signalD].filter { $0 }.count
        return signals >= 2 && !prose
    }

    /// The title of a code save: the file name; else the first name the code declares; else
    /// `<Language> snippet` (`Code snippet` for plain text).
    public static func codeTitle(_ text: String, language: String, fileName: String? = nil) -> String {
        if let fileName = fileName?.trimmingCharacters(in: .whitespacesAndNewlines), !fileName.isEmpty { return fileName }
        let normal = TextFiles.normaliseLineEnds(text)
        if language == "css" || language == "scss", let selector = firstSelector(normal) { return selector }
        var best: (location: Int, name: String)?
        for pattern in Patterns.declarations {
            guard let match = pattern.firstMatch(in: normal), let name = match.group(1), !name.isEmpty else { continue }
            if match.location < (best?.location ?? .max) { best = (match.location, name) }
        }
        if let best { return best.name }
        return language == plainText || byID[language] == nil ? "Code snippet" : "\(languageName(language)) snippet"
    }

    // MARK: Helpers

    static func isJSON(_ trimmed: String) -> Bool {
        guard let first = trimmed.first, first == "{" || first == "[" else { return false }
        guard let object = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) else { return false }
        return object is [Any] || object is [String: Any]
    }

    /// Two lines or more, each `key: value`, `key:`, `- item` or a `#` comment, none ending
    /// in `{`, `;` or `)`.
    static func isYAML(_ lines: [String]) -> Bool {
        guard lines.count >= 2 else { return false }
        return lines.allSatisfy { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let last = trimmed.last, ["{", ";", ")"].contains(last) { return false }
            if trimmed.hasPrefix("#") { return true }
            if trimmed == "-" || trimmed.hasPrefix("- ") { return true }
            return Patterns.yamlKey.matches(trimmed)
        }
    }

    /// The first CSS selector: the text before the first `{` on its line.
    static func firstSelector(_ text: String) -> String? {
        for line in text.split(separator: "\n") {
            guard let brace = line.firstIndex(of: "{") else { continue }
            let selector = line[..<brace].trimmingCharacters(in: .whitespaces)
            if !selector.isEmpty, !selector.hasPrefix("@") { return selector }
        }
        return nil
    }
}

/// The patterns of the shared rules, compiled once.
/// `\w` is spelled `[A-Za-z0-9_]`, as JavaScript reads it, so core and Swift agree.
enum Patterns {
    static let closingTag = TextPattern(#"</[A-Za-z][A-Za-z0-9:-]*\s*>"#)
    static let yamlKey = TextPattern(#"^[\p{L}\p{N}_.\-"']+:(\s.*)?$"#)
    static let cssDeclaration = TextPattern(#"^\s*[-A-Za-z]+\s*:\s*[^;]+;\s*$"#)
    static let scssVariable = TextPattern(#"\$[A-Za-z0-9_-]+\s*:"#)
    static let swiftView = TextPattern(#"struct\s+[A-Za-z0-9_]+\s*:\s*View\b"#)
    static let swiftFunc = TextPattern(#"func\s+[A-Za-z0-9_]+\s*(<[^>]*>)?\s*\([^)]*\)\s*(async\s+)?(throws\s+)?->"#)
    static let goPackage = TextPattern(#"^\s*package\s+[A-Za-z0-9_]+\s*$"#)
    static let rustFn = TextPattern(#"\bfn\s+[A-Za-z0-9_]+\s*[(<]"#)
    static let rustImpl = TextPattern(#"^\s*impl\b"#, options: [.anchorsMatchLines])
    static let tsAnnotation = TextPattern(#":\s*(string|number|boolean)\b"#)
    static let glslUniform = TextPattern(#"\buniform\s+(vec|float|mat|sampler)"#)
    static let pythonDef = TextPattern(#"^\s*(async\s+)?def\s+[A-Za-z0-9_]+\s*\(.*\)\s*(->\s*[^:\n]+)?:\s*$"#, options: [.anchorsMatchLines])
    static let pythonFrom = TextPattern(#"^\s*from\s+[A-Za-z0-9_.]+\s+import\s+\S"#, options: [.anchorsMatchLines])
    static let pythonClass = TextPattern(#"^\s*class\s+[A-Za-z0-9_]+\s*(\([^)\n]*\))?\s*:\s*$"#, options: [.anchorsMatchLines])
    static let shebang = TextPattern(#"^#!\s*/(bin/|usr/bin/env\s+)(ba|z)?sh\b"#)
    static let returnsMarkup = TextPattern(#"(\breturn\s*\(?\s*|=>\s*\(?\s*)<[A-Za-z]"#)
    static let tsInterface = TextPattern(#"\binterface\s+[A-Za-z0-9_]+(\s*<[^>]*>)?(\s+extends\s+[^{]+)?\s*\{"#)
    static let tsType = TextPattern(#"\btype\s+[A-Za-z0-9_]+(\s*<[^>]*>)?\s*="#)
    static let jsDeclaration = TextPattern(#"^\s*(export\s+)?(const|let|var)\s+[A-Za-z0-9_$]+\s*="#, options: [.anchorsMatchLines])
    static let jsFunction = TextPattern(#"\bfunction\s*\*?\s*[A-Za-z0-9_$]+\s*\("#)
    static let jsImport = TextPattern(#"\bimport\s+[^;\n]+\s+from\s+['"]"#)
    static let sql = TextPattern(#"\bselect\b[\s\S]+?\bfrom\b|\bcreate\s+table\b|\binsert\s+into\b|\bupdate\s+[A-Za-z0-9_]+\s+set\b"#, options: [.caseInsensitive])
    static let midjourneyParameter = TextPattern(#"(?<!\S)--[A-Za-z]+(?:[ \t]+(?!--)\S+)?"#)
    /// Declared names, in the order of `codeTitle`; the earliest in the text wins.
    static let declarations: [TextPattern] = [
        TextPattern(#"\bexport\s+default\s+function\s+([A-Za-z_$][A-Za-z0-9_$]*)"#),
        TextPattern(#"\bfunction\s*\*?\s*([A-Za-z_$][A-Za-z0-9_$]*)\s*[(<]"#),
        TextPattern(#"\bclass\s+([A-Za-z_$][A-Za-z0-9_$]*)"#),
        TextPattern(#"\b(?:const|let|var)\s+([A-Za-z_$][A-Za-z0-9_$]*)\s*(?::[^=\n]+)?="#),
        TextPattern(#"\bdef\s+([A-Za-z_][A-Za-z0-9_]*)"#),
        TextPattern(#"\bfunc\s+([A-Za-z_][A-Za-z0-9_]*)"#),
        TextPattern(#"\bstruct\s+([A-Za-z_][A-Za-z0-9_]*)"#),
        TextPattern(#"\bfn\s+([A-Za-z_][A-Za-z0-9_]*)"#),
    ]
}

/// A compiled regular expression. `NSRegularExpression` is immutable once made, so sharing
/// one between threads is safe.
struct TextPattern: @unchecked Sendable {
    let regex: NSRegularExpression

    init(_ pattern: String, options: NSRegularExpression.Options = []) {
        // The patterns are fixed in the source, so a bad one is a programming error.
        regex = try! NSRegularExpression(pattern: pattern, options: options)
    }

    func matches(_ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    struct Match {
        let result: NSTextCheckingResult
        let text: String
        /// The start of the match, in UTF 16 units.
        var location: Int { result.range.location }
        var range: Range<String.Index>? { Range(result.range, in: text) }

        func group(_ index: Int) -> String? {
            guard index < result.numberOfRanges, let range = Range(result.range(at: index), in: text) else { return nil }
            return String(text[range])
        }
    }

    func firstMatch(in text: String) -> Match? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).map { Match(result: $0, text: text) }
    }

    func allMatches(in text: String) -> [Match] {
        allMatches(in: text, within: text.startIndex..<text.endIndex)
    }

    /// Matches inside one part of the text; their ranges index the whole text.
    func allMatches(in text: String, within part: Range<String.Index>) -> [Match] {
        regex.matches(in: text, range: NSRange(part, in: text)).map { Match(result: $0, text: text) }
    }

    func replacing(in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }
}
