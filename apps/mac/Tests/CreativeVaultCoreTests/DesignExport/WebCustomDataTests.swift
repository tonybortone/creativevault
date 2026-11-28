import CryptoKit
import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Web custom data")
struct WebCustomDataTests {
    static func bytes(_ hex: String) -> [UInt8] {
        let digits = hex.filter(\.isHexDigit)
        return stride(from: 0, to: digits.count, by: 2).map { i in
            let start = digits.index(digits.startIndex, offsetBy: i)
            return UInt8(digits[start..<digits.index(start, offsetBy: 2)], radix: 16)!
        }
    }

    static func utf16LE(_ string: String) -> [UInt8] {
        string.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }
    }

    @Test("the Chromium vector for {\"application/json\": \"{}\"} is 52 bytes, byte for byte")
    func chromiumVector() {
        let data = WebCustomData.chromium([("application/json", "{}")])
        let expected = Self.bytes("30000000 01000000 10000000") + Self.utf16LE("application/json") + Self.bytes("02000000 7b007d00")
        #expect(data.count == 52)
        #expect([UInt8](data) == expected)
    }

    @Test("the pickle gate G2 pasted into Chrome 158 and Chromium 159 comes out the same")
    func gatePickle() {
        let data = WebCustomData.chromium([("application/json", "{\"type\":\"@webflow/XscpData\"}")])
        let expected = Self.bytes("""
            64000000 01000000 10000000 61007000 70006c00 69006300 61007400 69006f00
            6e002f00 6a007300 6f006e00 1c000000 7b002200 74007900 70006500 22003a00
            22004000 77006500 62006600 6c006f00 77002f00 58007300 63007000 44006100
            74006100 22007d00
            """)
        #expect([UInt8](data) == expected)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #expect(digest == "09fe10e0ea045aa99b237c97290a26cd04bdf37c6cd8fd82487398a322a8ad28")
    }

    @Test("a one character value gets two zero pad bytes, and the payload size stays exact")
    func padding() {
        let data = [UInt8](WebCustomData.chromium([("application/x-cv-odd", "x")]))
        // Header, count, key length, 20 key units (40 bytes), value length, "x" and two pad bytes.
        #expect(data.count == 4 + 4 + 4 + 40 + 4 + 4)
        #expect(data.count % 4 == 0)
        #expect(Array(data.suffix(4)) == [0x78, 0x00, 0x00, 0x00])
        let payload = UInt32(data[0]) | UInt32(data[1]) << 8 | UInt32(data[2]) << 16 | UInt32(data[3]) << 24
        #expect(Int(payload) == data.count - 4)
    }

    @Test("decoding as Chromium does gives back every entry, in order, with any text")
    func roundTrip() throws {
        let json = "{\"t\":\"é 🎨 漢字 \u{2028} \t \\\"q\\\"\"}"
        let entries = [("application/json", json), ("application/x-cv-odd", "x"), ("application/x-empty", "")]
        let decoded = try #require(WebCustomData.decodeChromium(WebCustomData.chromium(entries)))
        #expect(decoded.map(\.0) == entries.map(\.0))
        #expect(decoded.map(\.1) == entries.map(\.1))
        #expect(WebCustomData.chromiumValue(WebCustomData.chromium(entries), type: "application/json") == json)
        #expect(WebCustomData.chromiumValue(WebCustomData.chromium(entries), type: "text/html") == nil)
    }

    @Test("a large payload round trips")
    func large() throws {
        let json = String(repeating: "{\"type\":\"@webflow/XscpData\",\"v\":\"Northwind\"},", count: 40_000)
        let data = WebCustomData.chromium([("application/json", json)])
        #expect(data.count == 4 + 4 + 4 + 32 + 4 + ((json.utf16.count * 2 + 3) & ~3))
        #expect(WebCustomData.chromiumValue(data, type: "application/json") == json)
    }

    @Test("standard and image types never go in the custom data")
    func standardTypes() throws {
        let data = WebCustomData.chromium([("text/plain", "a"), ("TEXT/HTML", "<b>"), ("image/png", "x"), ("application/json", "{}")])
        let decoded = try #require(WebCustomData.decodeChromium(data))
        #expect(decoded.map(\.0) == ["application/json"])
        #expect(WebCustomData.decodeFirefox(WebCustomData.firefox([("text/plain", "a"), ("application/json", "{}")]))?.map(\.0) == ["application/json"])
    }

    @Test("corrupt pickles are refused, as Chromium refuses them")
    func corrupt() {
        let good = [UInt8](WebCustomData.chromium([("application/json", "{}")]))
        #expect(WebCustomData.decodeChromium(Data()) == nil)
        #expect(WebCustomData.decodeChromium(Data([1, 0])) == nil)
        // A payload size larger than the data.
        var big = good
        big[0] = 0xFF
        #expect(WebCustomData.decodeChromium(Data(big)) == nil)
        // A header that is not a multiple of four.
        var odd = good
        odd[0] = 0x2F
        #expect(WebCustomData.decodeChromium(Data(odd)) == nil)
        // A string length past the end.
        var long = good
        long[8] = 0x7F
        #expect(WebCustomData.decodeChromium(Data(long)) == nil)
        // A negative length.
        var negative = good
        negative[8...11] = [0xFF, 0xFF, 0xFF, 0xFF]
        #expect(WebCustomData.decodeChromium(Data(negative)) == nil)
        // A count with no entries behind it.
        #expect(WebCustomData.decodeChromium(Data(Self.bytes("04000000 02000000"))) == nil)
        #expect(WebCustomData.decodeChromium(Data(Self.bytes("04000000 00000000")))?.isEmpty == true)
    }

    @Test("the Firefox vector is 52 bytes, big endian lengths around UTF-16LE text")
    func firefoxVector() throws {
        let data = WebCustomData.firefox([("application/json", "{}")])
        let expected = Self.bytes("00000001 00000020") + Self.utf16LE("application/json") + Self.bytes("00000004 7b007d00 00000000")
        #expect(data.count == 52)
        #expect([UInt8](data) == expected)
        let decoded = try #require(WebCustomData.decodeFirefox(data))
        #expect(decoded.count == 1 && decoded[0].0 == "application/json" && decoded[0].1 == "{}")
        let text = "é 🎨 漢字"
        #expect(WebCustomData.decodeFirefox(WebCustomData.firefox([("application/json", text)]))?.first?.1 == text)
        #expect(WebCustomData.decodeFirefox(Data(Self.bytes("00000001 00000003 6100"))) == nil)
        #expect(WebCustomData.decodeFirefox(Data(Self.bytes("00000001"))) == nil)
    }
}
