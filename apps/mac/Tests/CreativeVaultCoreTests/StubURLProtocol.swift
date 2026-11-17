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

    /// A session that answers from `queue` in turn, and fails the test for any request more.
    static func session(_ queue: AnswerQueue) -> (URLSession, StubLog) {
        session { request in try queue.next(for: request) }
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

    /// The JSON body of each request.
    var bodies: [[String: Any]] {
        requests.map { request in
            request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        }
    }

    /// The last path component of each request: activate, validate, deactivate.
    var actions: [String] { requests.map { $0.url?.lastPathComponent ?? "" } }
}

/// Answers handed out one at a time: a response, or a `URLError` as a failed connection.
final class AnswerQueue: @unchecked Sendable {
    enum Answer {
        case reply(HTTPURLResponse, Data)
        case fail(URLError.Code)
    }

    private let lock = NSLock()
    private var answers: [Answer]

    init(_ answers: [Answer]) {
        self.answers = answers
    }

    convenience init(replies: [(HTTPURLResponse, Data)]) {
        self.init(replies.map { .reply($0.0, $0.1) })
    }

    func add(_ answer: Answer) {
        lock.lock(); defer { lock.unlock() }
        answers.append(answer)
    }

    func add(_ reply: (HTTPURLResponse, Data)) { add(.reply(reply.0, reply.1)) }

    var left: Int {
        lock.lock(); defer { lock.unlock() }
        return answers.count
    }

    func next(for request: URLRequest) throws -> (HTTPURLResponse, Data) {
        lock.lock(); defer { lock.unlock() }
        guard !answers.isEmpty else {
            Issue.record("No stub answer left for \(request.url?.lastPathComponent ?? "?")")
            throw URLError(.resourceUnavailable)
        }
        switch answers.removeFirst() {
        case .reply(let response, let data): return (response, data)
        case .fail(let code): throw URLError(code)
        }
    }
}

enum Stub {
    static let base = URL(string: "https://api.polar.sh")!

    /// A response with a JSON body (`json` nil: no body), for any URL.
    static func response(_ status: Int, json: Any? = nil, headers: [String: String] = [:]) -> (HTTPURLResponse, Data) {
        let data = json.flatMap { try? JSONSerialization.data(withJSONObject: $0) } ?? Data()
        var fields = headers
        if json != nil { fields["Content-Type"] = "application/json" }
        return (HTTPURLResponse(url: base, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields)!, data)
    }

    /// A response with a text body, such as a proxy's HTML page.
    static func text(_ status: Int, _ body: String) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: base, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/html"])!, Data(body.utf8))
    }

    /// Polar's error body.
    static func polarError(_ status: Int, _ error: String, _ detail: String) -> (HTTPURLResponse, Data) {
        response(status, json: ["error": error, "detail": detail])
    }

    static func notFound(_ detail: String = "Not found") -> (HTTPURLResponse, Data) {
        polarError(404, "ResourceNotFound", detail)
    }

    static func notPermitted(_ detail: String) -> (HTTPURLResponse, Data) {
        polarError(403, "NotPermitted", detail)
    }

    /// A 200 for activate.
    static func activated(_ id: String = "00000000-0000-4000-8000-0000000000b1", limit: Int = 3) -> (HTTPURLResponse, Data) {
        response(200, json: [
            "id": id,
            "license_key_id": "00000000-0000-4000-8000-0000000000c1",
            "label": "Test Mac",
            "license_key": ["id": "00000000-0000-4000-8000-0000000000c1", "status": "granted", "limit_activations": limit],
        ])
    }

    /// A 200 for validate, with the activation when `activationID` is given.
    static func validated(activationID: String? = nil) -> (HTTPURLResponse, Data) {
        var body: [String: Any] = ["id": "00000000-0000-4000-8000-0000000000c1", "status": "granted"]
        if let activationID { body["activation"] = ["id": activationID] }
        return response(200, json: body)
    }

    static func deactivated() -> (HTTPURLResponse, Data) { response(204) }
}
