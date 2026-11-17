import Foundation

/// A coloured run of code.
public struct CodeToken: Hashable, Sendable {
    public enum Role: String, Sendable, CaseIterable {
        case keyword, string, number, comment, type, tag, attribute, property
    }

    public var range: Range<String.Index>
    public var role: Role
}

/// A small hand written scanner per language family (C like, markup, CSS, Python, shell,
/// JSON, YAML, SQL), with no dependency. It only ever sees `TextFiles.displayPrefix`, at most
/// 2000 lines or 200 KB, so its cost is bounded. Plain text, Markdown and unknown languages
/// get no tokens.
public enum CodeHighlighter {
    enum Family { case cLike, markup, css, python, shell, json, yaml, sql }

    static func family(of language: String) -> Family? {
        switch language {
        case "javascript", "jsx", "typescript", "tsx", "swift", "go", "rust", "java", "kotlin", "c", "cpp", "csharp", "php", "dart", "glsl", "graphql":
            .cLike
        case "html", "xml", "vue", "svelte": .markup
        case "css", "scss": .css
        case "python", "ruby": .python
        case "shell": .shell
        case "json": .json
        case "yaml": .yaml
        case "sql": .sql
        default: nil
        }
    }

    public static func tokens(in text: String, language: String) -> [CodeToken] {
        guard let family = family(of: language) else { return [] }
        var scanner = Scanner(text: text)
        switch family {
        case .cLike: scanner.scanCLike(keywords: Keywords.cLike, hashComments: language == "php", slashComments: true)
        case .python: scanner.scanCLike(keywords: Keywords.python, hashComments: true, slashComments: false, tripleQuotes: true, decorators: true)
        case .shell: scanner.scanCLike(keywords: Keywords.shell, hashComments: true, slashComments: false, variables: true)
        case .sql: scanner.scanCLike(keywords: Keywords.sql, hashComments: false, slashComments: true, dashComments: true, caseInsensitiveKeywords: true, capitalTypes: false)
        case .markup: scanner.scanMarkup()
        case .css: scanner.scanCSS(scss: language == "scss")
        case .json: scanner.scanJSON()
        case .yaml: scanner.scanYAML()
        }
        return scanner.tokens
    }

    // MARK: Scanner

    struct Scanner {
        let text: String
        let scalars: String.UnicodeScalarView
        var index: String.Index
        var tokens: [CodeToken] = []

        init(text: String) {
            self.text = text
            scalars = text.unicodeScalars
            index = scalars.startIndex
        }

        var atEnd: Bool { index >= scalars.endIndex }
        var current: Unicode.Scalar? { atEnd ? nil : scalars[index] }

        func peek(_ offset: Int = 1) -> Unicode.Scalar? {
            var i = index
            for _ in 0..<offset {
                guard i < scalars.endIndex else { return nil }
                i = scalars.index(after: i)
            }
            return i < scalars.endIndex ? scalars[i] : nil
        }

        func hasPrefix(_ prefix: String) -> Bool {
            var i = index
            for scalar in prefix.unicodeScalars {
                guard i < scalars.endIndex, scalars[i] == scalar else { return false }
                i = scalars.index(after: i)
            }
            return true
        }

        mutating func advance(_ count: Int = 1) {
            for _ in 0..<count where !atEnd { index = scalars.index(after: index) }
        }

        mutating func add(_ role: CodeToken.Role, from start: String.Index) {
            guard start < index else { return }
            tokens.append(CodeToken(range: start..<index, role: role))
        }

        mutating func skipLine() {
            while let c = current, c != "\n" { advance() }
        }

        mutating func skip(until end: String) {
            while !atEnd, !hasPrefix(end) { advance() }
            advance(end.unicodeScalars.count)
        }

        /// A quoted string with backslash escapes, ending at its quote or the line's end
        /// (a template literal may run over lines).
        mutating func scanString(quote: Unicode.Scalar, multiline: Bool = false) {
            let start = index
            advance()
            while let c = current {
                if c == "\\" { advance(2); continue }
                if c == quote { advance(); break }
                if c == "\n", !multiline { break }
                advance()
            }
            add(.string, from: start)
        }

        mutating func scanNumber() {
            let start = index
            while let c = current, Self.isNumberPart(c) || ((c == "-" || c == "+") && (previous == "e" || previous == "E")) {
                advance()
            }
            add(.number, from: start)
        }

        var previous: Unicode.Scalar? {
            guard index > scalars.startIndex else { return nil }
            return scalars[scalars.index(before: index)]
        }

        mutating func scanWord() -> (start: String.Index, word: String) {
            let start = index
            while let c = current, Self.isWordPart(c) { advance() }
            return (start, String(scalars[start..<index]))
        }

        static func isWordStart(_ c: Unicode.Scalar) -> Bool {
            c == "_" || c == "$" || CharacterSet.letters.contains(c)
        }

        static func isWordPart(_ c: Unicode.Scalar) -> Bool {
            isWordStart(c) || CharacterSet.decimalDigits.contains(c)
        }

        static func isDigit(_ c: Unicode.Scalar) -> Bool { ("0"..."9").contains(c) }

        static func isNumberPart(_ c: Unicode.Scalar) -> Bool {
            isDigit(c) || ("a"..."f").contains(c) || ("A"..."F").contains(c) || "xXoO_.".unicodeScalars.contains(c)
        }

        /// The last character that is not a space, before `position`.
        func lastNonSpace(before position: String.Index) -> Unicode.Scalar? {
            var i = position
            while i > scalars.startIndex {
                i = scalars.index(before: i)
                let c = scalars[i]
                if c != " " && c != "\t" { return c }
            }
            return nil
        }

        // MARK: C like, Python, shell and SQL

        mutating func scanCLike(
            keywords: Set<String>,
            hashComments: Bool,
            slashComments: Bool,
            dashComments: Bool = false,
            tripleQuotes: Bool = false,
            decorators: Bool = false,
            variables: Bool = false,
            caseInsensitiveKeywords: Bool = false,
            capitalTypes: Bool = true
        ) {
            while let c = current {
                let start = index
                if slashComments, hasPrefix("//") {
                    skipLine(); add(.comment, from: start)
                } else if slashComments, hasPrefix("/*") {
                    skip(until: "*/"); add(.comment, from: start)
                } else if dashComments, hasPrefix("--") {
                    skipLine(); add(.comment, from: start)
                } else if hashComments, c == "#", previous.map({ $0 == " " || $0 == "\t" || $0 == "\n" }) ?? true {
                    skipLine(); add(.comment, from: start)
                } else if tripleQuotes, hasPrefix("\"\"\"") || hasPrefix("'''") {
                    let fence = hasPrefix("\"\"\"") ? "\"\"\"" : "'''"
                    advance(3); skip(until: fence); add(.string, from: start)
                } else if c == "\"" || c == "'" {
                    scanString(quote: c)
                } else if c == "`" {
                    scanString(quote: c, multiline: true)
                } else if decorators, c == "@", let next = peek(), Self.isWordStart(next) {
                    advance(); _ = scanWord(); add(.attribute, from: start)
                } else if variables, c == "$", let next = peek(), Self.isWordStart(next) || next == "{" {
                    advance()
                    if current == "{" { skip(until: "}") } else { _ = scanWord() }
                    add(.property, from: start)
                } else if Self.isDigit(c) || (c == "." && peek().map(Self.isDigit) == true), !(previous.map(Self.isWordPart) ?? false) {
                    scanNumber()
                } else if Self.isWordStart(c) {
                    let (wordStart, word) = scanWord()
                    let lookup = caseInsensitiveKeywords ? word.lowercased() : word
                    if keywords.contains(lookup) {
                        add(.keyword, from: wordStart)
                    } else if lastNonSpace(before: wordStart) == "." {
                        add(.property, from: wordStart)
                    } else if capitalTypes, let first = word.unicodeScalars.first, CharacterSet.uppercaseLetters.contains(first) {
                        add(.type, from: wordStart)
                    }
                } else {
                    advance()
                }
            }
        }

        // MARK: Markup

        mutating func scanMarkup() {
            while let c = current {
                let start = index
                if hasPrefix("<!--") {
                    skip(until: "-->"); add(.comment, from: start)
                } else if c == "<", let next = peek(), next == "/" || next == "!" || next == "?" || Self.isWordStart(next) {
                    advance()
                    if let mark = current, mark == "/" || mark == "!" || mark == "?" { advance() }
                    let nameStart = index
                    while let n = current, Self.isWordPart(n) || n == "-" || n == ":" || n == "." { advance() }
                    add(.tag, from: nameStart)
                    scanTagInside()
                } else {
                    advance()
                }
            }
        }

        /// Attributes and their values, up to the tag's `>`.
        mutating func scanTagInside() {
            while let c = current, c != ">" {
                let start = index
                if c == "\"" || c == "'" {
                    scanString(quote: c, multiline: true)
                } else if Self.isWordStart(c) || c == "@" || c == ":" {
                    while let n = current, Self.isWordPart(n) || "-:@.".unicodeScalars.contains(n) { advance() }
                    add(.attribute, from: start)
                } else {
                    advance()
                }
            }
            advance()
        }

        // MARK: CSS

        mutating func scanCSS(scss: Bool) {
            var depth = 0
            var expectingProperty = true
            while let c = current {
                let start = index
                if hasPrefix("/*") {
                    skip(until: "*/"); add(.comment, from: start)
                } else if scss, hasPrefix("//") {
                    skipLine(); add(.comment, from: start)
                } else if c == "\"" || c == "'" {
                    scanString(quote: c)
                } else if c == "@" {
                    advance(); while let n = current, Self.isWordPart(n) || n == "-" { advance() }
                    add(.keyword, from: start)
                } else if c == "$", scss {
                    advance(); while let n = current, Self.isWordPart(n) || n == "-" { advance() }
                    add(.attribute, from: start)
                } else if c == "#", depth > 0, !expectingProperty {
                    advance(); while let n = current, Self.isWordPart(n) { advance() }
                    add(.number, from: start)
                } else if c == "{" {
                    depth += 1; expectingProperty = true; advance()
                } else if c == "}" {
                    depth = max(0, depth - 1); expectingProperty = true; advance()
                } else if c == ";" {
                    expectingProperty = true; advance()
                } else if c == ":", depth > 0, expectingProperty {
                    expectingProperty = false; advance()
                } else if Self.isDigit(c) || (c == "." && peek().map(Self.isDigit) == true) || (c == "-" && peek().map(Self.isDigit) == true && !expectingProperty) {
                    advance()
                    while let n = current, Self.isDigit(n) || n == "." || CharacterSet.letters.contains(n) || n == "%" { advance() }
                    add(.number, from: start)
                } else if hasPrefix("!important") {
                    advance(10); add(.keyword, from: start)
                } else if Self.isWordStart(c) || c == "-" || c == "." || c == "&" || c == "*" {
                    while let n = current, Self.isWordPart(n) || "-.&*#".unicodeScalars.contains(n) { advance() }
                    if depth == 0 {
                        add(.tag, from: start)
                    } else if expectingProperty {
                        // A property before its colon, or a nested selector before its brace.
                        add(followedByColon() ? .property : .tag, from: start)
                    }
                } else {
                    advance()
                }
            }
        }

        /// Whether the next character that is not a space is a colon followed by a space or a
        /// value (a property), rather than a pseudo class such as `:hover` before a brace.
        func followedByColon() -> Bool {
            var i = index
            while i < scalars.endIndex, scalars[i] == " " || scalars[i] == "\t" { i = scalars.index(after: i) }
            guard i < scalars.endIndex, scalars[i] == ":" else { return false }
            var j = scalars.index(after: i)
            while j < scalars.endIndex, scalars[j] != ";", scalars[j] != "{", scalars[j] != "}", scalars[j] != "\n" { j = scalars.index(after: j) }
            return j >= scalars.endIndex || scalars[j] != "{"
        }

        // MARK: JSON

        mutating func scanJSON() {
            while let c = current {
                let start = index
                if c == "\"" {
                    scanString(quote: c)
                    var i = index
                    while i < scalars.endIndex, CharacterSet.whitespacesAndNewlines.contains(scalars[i]) { i = scalars.index(after: i) }
                    if i < scalars.endIndex, scalars[i] == ":" { tokens[tokens.count - 1].role = .property }
                } else if Self.isDigit(c) || (c == "-" && peek().map(Self.isDigit) == true) {
                    advance()
                    while let n = current, Self.isDigit(n) || "eE.+-".unicodeScalars.contains(n) { advance() }
                    add(.number, from: start)
                } else if Self.isWordStart(c) {
                    let (wordStart, word) = scanWord()
                    if ["true", "false", "null"].contains(word) { add(.keyword, from: wordStart) }
                } else {
                    advance()
                }
            }
        }

        // MARK: YAML

        mutating func scanYAML() {
            var lineStart = true
            while let c = current {
                let start = index
                if c == "\n" {
                    lineStart = true; advance(); continue
                }
                if c == " " || c == "\t" || (c == "-" && peek() == " " && lineStart) {
                    advance(); continue
                }
                if c == "#", previous.map({ $0 == " " || $0 == "\t" || $0 == "\n" }) ?? true {
                    skipLine(); add(.comment, from: start); continue
                }
                if lineStart, let colon = keyEnd() {
                    while index < colon { advance() }
                    add(.property, from: start)
                    lineStart = false
                    continue
                }
                lineStart = false
                if c == "\"" || c == "'" {
                    scanString(quote: c)
                } else if Self.isDigit(c) {
                    scanNumber()
                } else if Self.isWordStart(c) {
                    let (wordStart, word) = scanWord()
                    if ["true", "false", "null", "yes", "no", "on", "off"].contains(word.lowercased()) { add(.keyword, from: wordStart) }
                } else {
                    advance()
                }
            }
        }

        /// Where a `key:` at this point of the line ends, before its colon.
        func keyEnd() -> String.Index? {
            var i = index
            while i < scalars.endIndex {
                let c = scalars[i]
                if c == ":" {
                    let next = scalars.index(after: i)
                    guard i > index, next >= scalars.endIndex || scalars[next] == " " || scalars[next] == "\n" else { return nil }
                    return i
                }
                if c == " " || c == "\n" || c == "{" || c == "[" || c == "#" { return nil }
                i = scalars.index(after: i)
            }
            return nil
        }
    }

    enum Keywords {
        static let cLike: Set<String> = [
            // JavaScript and TypeScript
            "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete", "do", "else", "export",
            "extends", "finally", "for", "function", "if", "import", "in", "instanceof", "let", "new", "return", "super",
            "switch", "this", "throw", "try", "typeof", "var", "void", "while", "with", "yield", "async", "await", "of",
            "static", "from", "as", "type", "interface", "enum", "implements", "private", "protected", "public", "readonly",
            "declare", "namespace", "abstract", "keyof", "satisfies", "null", "undefined", "true", "false",
            // Swift
            "func", "struct", "extension", "protocol", "init", "deinit", "guard", "defer", "repeat", "where", "nil", "self",
            "Self", "throws", "rethrows", "some", "any", "actor", "inout", "mutating", "override", "final", "lazy", "weak",
            "fileprivate", "internal", "open", "typealias", "associatedtype", "subscript", "is",
            // Go and Rust
            "package", "chan", "go", "goto", "map", "range", "select", "fallthrough", "fn", "impl", "trait", "mod", "pub",
            "use", "mut", "match", "loop", "move", "ref", "crate", "dyn", "unsafe", "extern",
            // Java, Kotlin, C, C++, C#, Dart, PHP, GLSL
            "fun", "val", "when", "object", "int", "char", "float", "double", "long", "short", "bool", "boolean", "unsigned",
            "signed", "sizeof", "typedef", "union", "volatile", "virtual", "template", "typename", "using", "nullptr",
            "echo", "elseif", "foreach", "uniform", "varying", "attribute", "precision", "highp", "mediump", "lowp",
            "query", "mutation", "fragment", "on",
        ]
        static let python: Set<String> = [
            "and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except",
            "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise",
            "return", "try", "while", "with", "yield", "None", "True", "False", "self",
            // Ruby
            "begin", "end", "module", "require", "unless", "until", "then", "do", "puts", "nil", "true", "false",
        ]
        static let shell: Set<String> = [
            "if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "until", "case", "esac", "function",
            "return", "export", "local", "readonly", "set", "unset", "echo", "exit", "source", "sudo",
        ]
        static let sql: Set<String> = [
            "select", "from", "where", "and", "or", "not", "insert", "into", "values", "update", "set", "delete", "create",
            "table", "drop", "alter", "add", "index", "primary", "key", "foreign", "references", "join", "left", "right",
            "inner", "outer", "on", "group", "by", "order", "having", "limit", "offset", "as", "distinct", "null", "is",
            "in", "like", "between", "case", "when", "then", "else", "end", "union", "all", "default", "unique", "with",
            "returning", "asc", "desc", "true", "false",
        ]
    }
}
