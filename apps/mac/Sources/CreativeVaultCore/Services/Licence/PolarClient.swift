import Foundation

/// Polar's three licence key endpoints for public clients (activate, validate, deactivate). They
/// need no token: the key and the organization id are the whole request. `LicenceChecker` decides
/// what each answer means; the client only sends, maps errors and never retries.
public protocol LicenceService: Sendable {
    func activate(key: String, label: String, machine: String, appVersion: String) async throws(PolarError) -> PolarActivation
    /// `activationID` nil validates the key alone. `machine` nil sends no conditions.
    func validate(key: String, activationID: String?, machine: String?) async throws(PolarError) -> PolarValidation
    func deactivate(key: String, activationID: String) async throws(PolarError)
}

public struct PolarActivation: Sendable, Equatable {
    public var activationID: String
    public var licenceKeyID: String?
    public var limitActivations: Int?

    public init(activationID: String, licenceKeyID: String? = nil, limitActivations: Int? = nil) {
        self.activationID = activationID
        self.licenceKeyID = licenceKeyID
        self.limitActivations = limitActivations
    }
}

public struct PolarValidation: Sendable, Equatable {
    public var licenceKeyID: String?
    /// From `activation.id`.
    public var activationID: String?
    /// "granted" today.
    public var status: String?

    public init(licenceKeyID: String? = nil, activationID: String? = nil, status: String? = nil) {
        self.licenceKeyID = licenceKeyID
        self.activationID = activationID
        self.status = status
    }
}

public enum PolarError: Error, Equatable, Sendable {
    /// No `PolarConfig`: nothing is sent (`UnavailableLicenceService`).
    case unavailable
    /// Any `URLError`, including timeouts and TLS failures.
    case offline
    case rateLimited(retryAfter: TimeInterval?)
    /// 403, the detail mentions the activation limit.
    case activationLimitReached
    /// 403 or 404, "no longer active" (revoked, disabled, refunded).
    case keyNotActive
    /// 403 or 404, "expired".
    case keyExpired
    /// 403, the benefit has no activation limit.
    case activationsNotSupported
    /// 404, the activation's conditions differ from the ones sent: this Mac's fingerprint changed.
    case conditionsMismatch
    /// Any other 403.
    case notPermitted(String?)
    /// 404 with a `ResourceNotFound` body and any other detail ("Not found").
    case notFound(String?)
    /// 422.
    case invalidRequest
    /// 5xx, a 404 without a `ResourceNotFound` JSON body, any other status.
    case server(Int)
    /// A 2xx whose body lacks the fields the app needs.
    case unreadableResponse
}

/// Cleans a pasted licence key before anything is sent.
public enum LicenceKey {
    public static let lengths = 8...200

    /// The key without line breaks, and without spaces and quotes around it. Nil when it is
    /// shorter than 8 characters or longer than 200 after cleaning: such a key is never sent.
    public static func clean(_ raw: String) -> String? {
        let unbroken = raw.components(separatedBy: .newlines).joined()
        let trimmed = unbroken.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'\u{201C}\u{201D}\u{2018}\u{2019}`")))
        return lengths.contains(trimmed.count) ? trimmed : nil
    }
}

public struct PolarClient: LicenceService {
    public let config: PolarConfig
    let session: URLSession
    let userAgent: String

    /// No default session, so a test must pass a stubbed one and can never reach the network.
    public init(config: PolarConfig, session: URLSession) {
        self.config = config
        self.session = session
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        userAgent = "CreativeVault/\(version) (Mac)"
    }

    /// The session the app uses: ephemeral, 15 seconds a request, no waiting for a connection,
    /// no cache and no cookies.
    public static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }

    public func activate(key: String, label: String, machine: String, appVersion: String) async throws(PolarError) -> PolarActivation {
        let object = try await send("activate", [
            "key": key,
            "organization_id": config.organizationID,
            "label": label,
            "conditions": ["mac": machine],
            "meta": ["app_version": appVersion],
        ])
        guard let object, let id = object["id"] as? String, !id.isEmpty else { throw .unreadableResponse }
        let licence = object["license_key"] as? [String: Any]
        return PolarActivation(
            activationID: id,
            licenceKeyID: object["license_key_id"] as? String ?? licence?["id"] as? String,
            limitActivations: licence?["limit_activations"] as? Int
        )
    }

    public func validate(key: String, activationID: String?, machine: String?) async throws(PolarError) -> PolarValidation {
        var body: [String: Any] = ["key": key, "organization_id": config.organizationID]
        if let activationID { body["activation_id"] = activationID }
        if let machine { body["conditions"] = ["mac": machine] }
        guard let object = try await send("validate", body) else { throw .unreadableResponse }
        let returned = (object["activation"] as? [String: Any])?["id"] as? String
        if let activationID, returned != activationID { throw .unreadableResponse }
        return PolarValidation(
            licenceKeyID: object["id"] as? String,
            activationID: activationID == nil ? nil : returned,
            status: object["status"] as? String
        )
    }

    public func deactivate(key: String, activationID: String) async throws(PolarError) {
        _ = try await send("deactivate", ["key": key, "organization_id": config.organizationID, "activation_id": activationID])
    }

    /// Posts `body` to `/v1/customer-portal/license-keys/<action>`. Returns the JSON object of a
    /// 2xx answer (nil when it has none, as a 204 does) or throws the mapped error.
    private func send(_ action: String, _ body: [String: Any]) async throws(PolarError) -> [String: Any]? {
        var request = URLRequest(url: config.apiBase.appendingPathComponent("v1/customer-portal/license-keys/\(action)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw .offline
        }
        guard let http = response as? HTTPURLResponse else { throw .unreadableResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.error(status: http.statusCode, body: data, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
        }
        return data.isEmpty ? nil : (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Polar's error body is `{"error": "<ClassName>", "detail": "<text>"}`. Details are matched
    /// ignoring case, in the order of `PolarError`.
    static func error(status: Int, body: Data, retryAfter: String?) -> PolarError {
        let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let detail = object?["detail"] as? String
        let text = detail?.lowercased() ?? ""
        switch status {
        case 429:
            return .rateLimited(retryAfter: retryAfter.flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) })
        case 403:
            if text.contains("activation limit") { return .activationLimitReached }
            if text.contains("no longer active") { return .keyNotActive }
            if text.contains("expired") { return .keyExpired }
            if text.contains("does not support activations") { return .activationsNotSupported }
            return .notPermitted(detail)
        case 404:
            // Only Polar's own "not found" counts: a proxy or captive portal answers 404 in HTML.
            guard object?["error"] as? String == "ResourceNotFound" else { return .server(404) }
            if text.contains("no longer active") { return .keyNotActive }
            if text.contains("expired") { return .keyExpired }
            if text.contains("does not match required conditions") { return .conditionsMismatch }
            return .notFound(detail)
        case 422:
            return .invalidRequest
        default:
            return .server(status)
        }
    }
}

/// When there is no `PolarConfig`: every call throws `PolarError.unavailable` and sends nothing.
public struct UnavailableLicenceService: LicenceService {
    public init() {}

    public func activate(key: String, label: String, machine: String, appVersion: String) async throws(PolarError) -> PolarActivation {
        throw .unavailable
    }

    public func validate(key: String, activationID: String?, machine: String?) async throws(PolarError) -> PolarValidation {
        throw .unavailable
    }

    public func deactivate(key: String, activationID: String) async throws(PolarError) {
        throw .unavailable
    }
}
