import Foundation

/// Chrome native messaging framing: each message is UTF8 JSON preceded by its
/// length as a 32 bit unsigned integer in native byte order (little endian on every Mac).
public enum MessageFraming {
    /// Chrome sends at most 64 MiB to a host.
    public static let maxIncomingBytes = 64 * 1024 * 1024
    /// Chrome accepts at most 1 MB from a host.
    public static let maxOutgoingBytes = 1024 * 1024

    public static func frame(_ payload: Data) -> Data {
        var length = UInt32(payload.count).littleEndian
        var data = Data(bytes: &length, count: 4)
        data.append(payload)
        return data
    }

    public static func length(fromHeader header: Data) -> Int {
        precondition(header.count == 4)
        let bytes = [UInt8](header)
        return Int(UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24)
    }
}

public enum MessageFramingError: Error, Equatable {
    /// The stream ended in the middle of a message.
    case truncated
    /// The message is bigger than `MessageFraming.maxIncomingBytes`. Carries its length.
    case tooBig(Int)
    case responseTooBig(Int)
}

/// Reads framed messages from a byte source, for example standard input.
public final class MessageReader {
    /// Returns up to `count` bytes, or empty data at the end of the stream.
    public typealias Source = (Int) throws -> Data

    private let source: Source

    public init(source: @escaping Source) {
        self.source = source
    }

    public convenience init(handle: FileHandle) {
        self.init { count in try handle.read(upToCount: count) ?? Data() }
    }

    /// The next message, or nil at a clean end of stream.
    public func next() throws -> Data? {
        guard let header = try readExactly(4, allowEOF: true) else { return nil }
        let length = MessageFraming.length(fromHeader: header)
        guard length <= MessageFraming.maxIncomingBytes else { throw MessageFramingError.tooBig(length) }
        guard length > 0 else { return Data() }
        guard let body = try readExactly(length, allowEOF: false) else { throw MessageFramingError.truncated }
        return body
    }

    /// Reads and drops `count` bytes, to stay in sync after a message that was too big.
    public func discard(_ count: Int) throws {
        var left = count
        while left > 0 {
            let chunk = try source(min(left, 1 << 20))
            if chunk.isEmpty { throw MessageFramingError.truncated }
            left -= chunk.count
        }
    }

    private func readExactly(_ count: Int, allowEOF: Bool) throws -> Data? {
        var data = Data()
        data.reserveCapacity(count)
        while data.count < count {
            let chunk = try source(count - data.count)
            if chunk.isEmpty {
                if data.isEmpty && allowEOF { return nil }
                throw MessageFramingError.truncated
            }
            data.append(chunk)
        }
        return data
    }
}

/// Writes framed messages to a sink, for example standard output.
public final class MessageWriter {
    public typealias Sink = (Data) throws -> Void
    private let sink: Sink

    public init(sink: @escaping Sink) {
        self.sink = sink
    }

    public convenience init(handle: FileHandle) {
        self.init { data in try handle.write(contentsOf: data) }
    }

    public func write(_ payload: Data) throws {
        guard payload.count <= MessageFraming.maxOutgoingBytes else { throw MessageFramingError.responseTooBig(payload.count) }
        try sink(MessageFraming.frame(payload))
    }
}
