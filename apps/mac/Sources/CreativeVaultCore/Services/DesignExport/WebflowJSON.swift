import Foundation

/// A JSON value. The Webflow clipboard format mixes nodes of many shapes, so it is built and
/// read as plain values, and always written by `JSONEncoder`.
public enum WebflowJSON: Codable, Equatable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null
    case array([WebflowJSON])
    case object([String: WebflowJSON])

    struct CodingName: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: CodingName.self) {
            var out: [String: WebflowJSON] = [:]
            for key in c.allKeys { out[key.stringValue] = try c.decode(WebflowJSON.self, forKey: key) }
            self = .object(out)
            return
        }
        if var c = try? decoder.unkeyedContainer() {
            var out: [WebflowJSON] = []
            while !c.isAtEnd { out.append(try c.decode(WebflowJSON.self)) }
            self = .array(out)
            return
        }
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let value = try? c.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? c.decode(Int.self) {
            self = .int(value)
        } else if let value = try? c.decode(Double.self) {
            self = .double(value)
        } else {
            self = .string(try c.decode(String.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .string(let value):
            var c = encoder.singleValueContainer()
            try c.encode(value)
        case .int(let value):
            var c = encoder.singleValueContainer()
            try c.encode(value)
        case .double(let value):
            var c = encoder.singleValueContainer()
            try c.encode(value)
        case .bool(let value):
            var c = encoder.singleValueContainer()
            try c.encode(value)
        case .null:
            var c = encoder.singleValueContainer()
            try c.encodeNil()
        case .array(let values):
            var c = encoder.unkeyedContainer()
            for value in values { try c.encode(value) }
        case .object(let values):
            var c = encoder.container(keyedBy: CodingName.self)
            for (key, value) in values { try c.encode(value, forKey: CodingName(stringValue: key)) }
        }
    }

    public subscript(key: String) -> WebflowJSON? {
        if case .object(let values) = self { return values[key] }
        return nil
    }

    public var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var bool: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    public var array: [WebflowJSON]? {
        if case .array(let values) = self { return values }
        return nil
    }

    public var object: [String: WebflowJSON]? {
        if case .object(let values) = self { return values }
        return nil
    }

    /// Compact JSON with sorted keys and plain slashes, so the same input gives the same text.
    /// At the top, "type", "payload" and "meta" come first and in that order, as in the
    /// Webflow Designer's own copies, which start with `{"type":"@webflow/XscpData"`.
    public func encoded() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func text(_ data: Data) throws -> String {
            guard let text = String(data: data, encoding: .utf8) else { throw DesignExportError.invalidOutput }
            return text
        }
        guard case .object(let fields) = self else { return try text(encoder.encode(self)) }
        let first = ["type", "payload", "meta"].filter { fields[$0] != nil }
        let rest = fields.keys.filter { !first.contains($0) }.sorted()
        var parts: [String] = []
        for key in first + rest {
            guard let value = fields[key] else { continue }
            parts.append(try text(encoder.encode(key)) + ":" + text(encoder.encode(value)))
        }
        return "{" + parts.joined(separator: ",") + "}"
    }

    public static func decode(_ data: Data) -> WebflowJSON? {
        try? JSONDecoder().decode(WebflowJSON.self, from: data)
    }
}

extension WebflowJSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: WebflowJSON...) { self = .array(elements) }
    public typealias Key = String
    public typealias Value = WebflowJSON
    public typealias ArrayLiteralElement = WebflowJSON

    public init(dictionaryLiteral elements: (String, WebflowJSON)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { first, _ in first }))
    }
}
