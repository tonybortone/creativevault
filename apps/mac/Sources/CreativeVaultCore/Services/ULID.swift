import Foundation

/// Universally Unique Lexicographically Sortable Identifier.
/// 48 bit millisecond timestamp plus 80 random bits, Crockford base 32, 26 characters.
public enum ULID {
    static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    public static func make(date: Date = Date()) -> String {
        var generator = SystemRandomNumberGenerator()
        return make(date: date, using: &generator)
    }

    public static func make<G: RandomNumberGenerator>(date: Date, using generator: inout G) -> String {
        var ms = UInt64(max(0, date.timeIntervalSince1970 * 1000))
        var chars = [Character](repeating: "0", count: 26)
        for i in stride(from: 9, through: 0, by: -1) {
            chars[i] = alphabet[Int(ms & 31)]
            ms >>= 5
        }
        for i in 10..<26 {
            chars[i] = alphabet[Int(generator.next() & 31)]
        }
        return String(chars)
    }

    public static func isValid(_ string: String) -> Bool {
        string.count == 26 && string.uppercased().allSatisfy { alphabet.contains($0) }
    }
}
