import Foundation

/// The results New Book shows, with the one chosen. Results belong to the words they answer:
/// once the words change, nothing is picked until their own results come, so Return never adds
/// the book of an older search.
public struct BookResults: Equatable, Sendable {
    public private(set) var query = ""
    public private(set) var results: [BookSearchResult] = []
    public private(set) var index: Int?

    public init() {}

    /// The words as a search sends them.
    public static func key(_ typed: String) -> String {
        typed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// New results for what was typed, the first one chosen.
    public mutating func show(_ found: [BookSearchResult], for typed: String) {
        query = Self.key(typed)
        results = found
        index = found.isEmpty ? nil : 0
    }

    public mutating func clear() {
        self = BookResults()
    }

    /// The arrow keys: down is 1, up is -1. The first and last stay where they are.
    public mutating func move(_ delta: Int) {
        guard !results.isEmpty else { return }
        index = min(max(0, (index ?? -1) + delta), results.count - 1)
    }

    public mutating func select(_ result: BookSearchResult) {
        if let found = results.firstIndex(of: result) { index = found }
    }

    public var selected: BookSearchResult? {
        index.flatMap { results.indices.contains($0) ? results[$0] : nil }
    }

    /// The result to add for what is typed now, or nil while those words have no results yet.
    public func pick(for typed: String) -> BookSearchResult? {
        Self.key(typed) == query ? selected : nil
    }
}

public enum Deadline {
    /// The value of `operation`, or nil when it takes longer than `seconds`: then it is
    /// cancelled. A slow cover never keeps New Book waiting.
    public static func value<Value: Sendable>(within seconds: Double, _ operation: @escaping @Sendable () async -> Value?) async -> Value? {
        await withTaskGroup(of: Value??.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return .some(nil)
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? nil
        }
    }
}
