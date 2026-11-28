import Foundation
import Testing

/// Answers every request of a stubbed session from a handler, so no test reaches the network.
/// Each session gets its own handler and request log, picked by the `X-Stub-Session` header the
/// session adds, so suites can run in parallel.
final class StubURLProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    static let sessionHeader = "X-Stub-Session"

    /// Handlers and logs by session token, under a lock.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    nonisolated(unsafe) private static var logs: [String: StubLog] = [:]

    /// A fresh ephemeral session whose requests go to `handler` only. A handler that throws a
    /// `URLError` fails the request with it, as a real connection would.
    static func session(_ handler: @escaping Handler) -> (URLSession, StubLog) {
        let token = UUID().uuidString
        let log = StubLog()
        lock.lock()
        handlers[token] = handler
        logs[token] = log
        lock.unlock()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        configuration.httpAdditionalHeaders = [sessionHeader: token]
        configuration.urlCache = nil
        return (URLSession(configuration: configuration), log)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let token = request.value(forHTTPHeaderField: Self.sessionHeader) ?? ""
        var logged = request
        if logged.httpBody == nil, let stream = request.httpBodyStream {
            logged.httpBody = Self.read(stream)
        }
        Self.lock.lock()
        let handler = Self.handlers[token]
        let log = Self.logs[token]
        Self.lock.unlock()
        log?.append(logged)
        guard let handler else {
            Issue.record("A request went out of a session with no stub handler: \(request.url?.absoluteString ?? "?")")
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            let (response, data) = try handler(logged)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !data.isEmpty { client?.urlProtocol(self, didLoad: data) }
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        var data = Data()
        stream.open()
        defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

/// The requests one stubbed session sent, bodies read into `httpBody`.
final class StubLog: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [URLRequest] = []

    var requests: [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return all
    }

    func append(_ request: URLRequest) {
        lock.lock(); defer { lock.unlock() }
        all.append(request)
    }
}
