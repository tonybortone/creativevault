import Foundation

/// XML helpers that never reach outside the text they are given. `XMLDocument` resolves
/// external entities with its default options (it read `/etc/hosts` in a probe), so every
/// parse here refuses a DOCTYPE or ENTITY declaration and turns external entities off.
public enum SafeXML {
    public enum ParseError: Error, Equatable {
        case declarationRefused
        case malformed
    }

    /// Parses XML text, refusing `<!DOCTYPE` and `<!ENTITY` in any case.
    public static func parse(_ string: String) throws -> XMLDocument {
        if hasDeclaration(string) { throw ParseError.declarationRefused }
        do {
            return try XMLDocument(xmlString: string, options: [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace])
        } catch {
            throw ParseError.malformed
        }
    }

    /// True when the text holds a DOCTYPE or ENTITY declaration.
    public static func hasDeclaration(_ string: String) -> Bool {
        string.range(of: "<!doctype", options: .caseInsensitive) != nil
            || string.range(of: "<!entity", options: .caseInsensitive) != nil
    }

    /// The text without a DOCTYPE that only names an outside DTD and has no internal subset,
    /// such as the SVG 1.1 one that Illustrator writes. Only a DOCTYPE in the prolog, before the
    /// first element, goes. Text with an internal subset or any ENTITY stays as it is, so
    /// `parse` still refuses it. The DTD is never read either way.
    public static func removingExternalDoctype(_ string: String) -> String {
        guard string.range(of: "<!entity", options: .caseInsensitive) == nil,
              let range = string.range(of: #"<!DOCTYPE\s+[A-Za-z_:][A-Za-z0-9_:.-]*(\s+(PUBLIC\s+("[^"<>\[\]]*"|'[^'<>\[\]]*')(\s+("[^"<>\[\]]*"|'[^'<>\[\]]*'))?|SYSTEM\s+("[^"<>\[\]]*"|'[^'<>\[\]]*')))?\s*>"#,
                                       options: [.regularExpression, .caseInsensitive]) else { return string }
        var prolog = String(string[..<range.lowerBound])
        prolog = prolog.replacingOccurrences(of: #"<\?[\s\S]*?\?>|<!--[\s\S]*?-->"#, with: "", options: .regularExpression)
        guard prolog.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))).isEmpty else { return string }
        return string.replacingCharacters(in: range, with: "")
    }

    /// Text content, escaped for XML: `& < > " '`.
    public static func escapeText(_ string: String) -> String {
        escape(stripInvalid(string))
    }

    /// An attribute value, escaped for XML: `& < > " '`, and line breaks kept as references.
    public static func escapeAttribute(_ string: String) -> String {
        escape(stripInvalid(string))
            .replacingOccurrences(of: "\n", with: "&#10;")
            .replacingOccurrences(of: "\r", with: "&#13;")
            .replacingOccurrences(of: "\t", with: "&#9;")
    }

    /// Removes the characters XML 1.0 forbids: U+0000 to U+0008, U+000B, U+000C, U+000E to
    /// U+001F, U+FFFE and U+FFFF. Lone surrogates cannot live in a Swift string.
    public static func stripInvalid(_ string: String) -> String {
        guard string.unicodeScalars.contains(where: isInvalid) else { return string }
        return String(String.UnicodeScalarView(string.unicodeScalars.filter { !isInvalid($0) }))
    }

    static func isInvalid(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x9, 0xA, 0xD: false
        case 0x0...0x1F: true
        case 0xFFFE, 0xFFFF: true
        case 0xD800...0xDFFF: true
        default: false
        }
    }

    private static func escape(_ string: String) -> String {
        var out = ""
        out.reserveCapacity(string.utf8.count)
        for scalar in string.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}
