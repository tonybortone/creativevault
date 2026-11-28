import Foundation

/// The byte formats browsers use on the Mac pasteboard for a web page's own clipboard types,
/// such as `application/json`. Writing one lets a paste handler in a web app read
/// `getData('application/json')`, which is how the Webflow Designer reads its own copies.
///
/// - Chromium (Chrome, Arc, Dia, Edge, Brave, Electron) stores them under
///   `org.chromium.web-custom-data` as a `base::Pickle`. A live paste of this exact layout
///   was tested in Chrome 158 and Chromium 159.
/// - Firefox stores them under `org.mozilla.custom-clipdata`. Firefox was not installed when
///   this was built, so that format is untested.
/// - Safari shows a web page only the custom data its own origin wrote, so no format here
///   reaches it.
public enum WebCustomData {
    /// Types a browser already reads from the standard pasteboard types. They never go in the
    /// custom data, or a page would see them twice.
    public static let standardTypes: Set<String> = ["text/plain", "text/html", "text/uri-list"]

    // MARK: Chromium

    /// A `base::Pickle`, little endian: a `u32` payload size (the whole length minus this
    /// header), a `u32` entry count, then the key and the value of each entry. Each string is a
    /// `u32` length in UTF16 code units, its UTF-16LE bytes, and zero bytes up to a multiple of
    /// four. Standard and image types are left out.
    public static func chromium(_ entries: [(String, String)]) -> Data {
        let kept = entries.filter { allowed($0.0) }
        var bytes = [UInt8]()
        bytes.reserveCapacity(8 + kept.reduce(0) { $0 + 16 + 2 * ($1.0.utf16.count + $1.1.utf16.count) })
        appendLE(0, to: &bytes) // the payload size, set at the end
        appendLE(UInt32(kept.count), to: &bytes)
        for (key, value) in kept {
            appendString16(key, to: &bytes)
            appendString16(value, to: &bytes)
        }
        let payload = UInt32(bytes.count - 4)
        bytes[0] = UInt8(payload & 0xFF)
        bytes[1] = UInt8((payload >> 8) & 0xFF)
        bytes[2] = UInt8((payload >> 16) & 0xFF)
        bytes[3] = UInt8((payload >> 24) & 0xFF)
        return Data(bytes)
    }

    /// The entries of a Chromium pickle in their written order, or nil when it is corrupt. It
    /// reads the way Chromium's `ReadCustomDataIntoMap` does: the header size is the length
    /// minus the payload size and must be a multiple of four, every length must fit, and after
    /// each string the reader skips the padding that is there.
    public static func decodeChromium(_ data: Data) -> [(String, String)]? {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { return nil }
        let payloadSize = Int(readLE(bytes, at: 0))
        guard payloadSize <= bytes.count - 4 else { return nil }
        let headerSize = bytes.count - payloadSize
        guard headerSize % 4 == 0 else { return nil }
        var offset = headerSize
        guard offset + 4 <= bytes.count else { return nil }
        let count = readLE(bytes, at: offset)
        offset += 4

        func string16() -> String? {
            guard offset + 4 <= bytes.count else { return nil }
            let length = Int32(bitPattern: readLE(bytes, at: offset))
            offset += 4
            guard length >= 0 else { return nil }
            let byteCount = Int(length) * 2
            guard byteCount <= bytes.count - offset else { return nil }
            var units = [UInt16]()
            units.reserveCapacity(Int(length))
            var i = offset
            while i < offset + byteCount {
                units.append(UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8)
                i += 2
            }
            offset += byteCount
            offset += min((4 - byteCount % 4) % 4, bytes.count - offset)
            return String(decoding: units, as: UTF16.self)
        }

        var out: [(String, String)] = []
        var index: UInt32 = 0
        while index < count {
            guard let key = string16(), let value = string16() else { return nil }
            out.append((key, value))
            index += 1
        }
        return out
    }

    /// The value for one type, as Chromium serves `getData(type)`: the first entry with that key.
    public static func chromiumValue(_ data: Data, type: String) -> String? {
        decodeChromium(data)?.first { $0.0 == type }?.1
    }

    // MARK: Firefox

    /// Firefox's custom clipboard data: for each entry, a big endian `u32` 1, the type's byte
    /// length and its UTF-16LE bytes, then the value's byte length and its UTF-16LE bytes. A big
    /// endian `u32` 0 ends the list. Untested in a live Firefox.
    public static func firefox(_ entries: [(String, String)]) -> Data {
        let kept = entries.filter { allowed($0.0) }
        var bytes = [UInt8]()
        bytes.reserveCapacity(4 + kept.reduce(0) { $0 + 12 + 2 * ($1.0.utf16.count + $1.1.utf16.count) })
        for (key, value) in kept {
            appendBE(1, to: &bytes)
            appendBE(UInt32(key.utf16.count * 2), to: &bytes)
            appendUTF16LE(key, to: &bytes)
            appendBE(UInt32(value.utf16.count * 2), to: &bytes)
            appendUTF16LE(value, to: &bytes)
        }
        appendBE(0, to: &bytes)
        return Data(bytes)
    }

    /// The entries of Firefox custom data, or nil when it is corrupt.
    public static func decodeFirefox(_ data: Data) -> [(String, String)]? {
        let bytes = [UInt8](data)
        var offset = 0
        func u32() -> UInt32? {
            guard offset + 4 <= bytes.count else { return nil }
            let value = UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16 | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
            offset += 4
            return value
        }
        func string(_ byteCount: UInt32) -> String? {
            let n = Int(byteCount)
            guard n % 2 == 0, n <= bytes.count - offset else { return nil }
            var units = [UInt16]()
            units.reserveCapacity(n / 2)
            var i = offset
            while i < offset + n {
                units.append(UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8)
                i += 2
            }
            offset += n
            return String(decoding: units, as: UTF16.self)
        }
        var out: [(String, String)] = []
        while true {
            guard let kind = u32() else { return nil }
            if kind == 0 { return out }
            guard kind == 1, let keyLength = u32(), let key = string(keyLength),
                  let valueLength = u32(), let value = string(valueLength) else { return nil }
            out.append((key, value))
        }
    }

    // MARK: Bytes

    private static func allowed(_ type: String) -> Bool {
        let lower = type.lowercased()
        return !standardTypes.contains(lower) && !lower.hasPrefix("image/")
    }

    private static func appendLE(_ value: UInt32, to bytes: inout [UInt8]) {
        bytes.append(UInt8(value & 0xFF))
        bytes.append(UInt8((value >> 8) & 0xFF))
        bytes.append(UInt8((value >> 16) & 0xFF))
        bytes.append(UInt8((value >> 24) & 0xFF))
    }

    private static func appendBE(_ value: UInt32, to bytes: inout [UInt8]) {
        bytes.append(UInt8((value >> 24) & 0xFF))
        bytes.append(UInt8((value >> 16) & 0xFF))
        bytes.append(UInt8((value >> 8) & 0xFF))
        bytes.append(UInt8(value & 0xFF))
    }

    private static func appendUTF16LE(_ string: String, to bytes: inout [UInt8]) {
        for unit in string.utf16 {
            bytes.append(UInt8(unit & 0xFF))
            bytes.append(UInt8(unit >> 8))
        }
    }

    private static func appendString16(_ string: String, to bytes: inout [UInt8]) {
        let count = string.utf16.count
        appendLE(UInt32(count), to: &bytes)
        appendUTF16LE(string, to: &bytes)
        while bytes.count % 4 != 0 { bytes.append(0) }
    }

    private static func readLE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
    }
}
