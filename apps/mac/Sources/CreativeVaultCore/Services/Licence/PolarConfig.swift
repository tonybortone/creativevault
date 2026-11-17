import Foundation

/// The Polar settings of this build, public values only and never a token (docs/spec.md,
/// section 7). `scripts/package-app.sh` writes them into Info.plist from
/// `Config/polar-<environment>.env`. With no settings (a `swift run`, or before the Polar account
/// exists) `current` is nil: activation answers `LicenceError.activationUnavailable` and nothing
/// unlocks.
public struct PolarConfig: Equatable, Sendable {
    public enum Environment: String, Codable, Sendable { case production, sandbox }

    public var environment: Environment
    /// The organization's UUID, public by design: Polar's licence endpoints need it.
    public var organizationID: String
    /// The customer portal, `https://polar.sh/<slug>/portal`, where a buyer finds their key and
    /// frees a Mac.
    public var portalURL: URL
    /// A Polar checkout link. Nil hides the browser step of Unlock.
    public var checkoutURL: URL?

    public var apiBase: URL {
        environment == .sandbox ? URL(string: "https://sandbox-api.polar.sh")! : URL(string: "https://api.polar.sh")!
    }

    public init(environment: Environment, organizationID: String, portalURL: URL, checkoutURL: URL?) {
        self.environment = environment
        self.organizationID = organizationID
        self.portalURL = portalURL
        self.checkoutURL = checkoutURL
    }

    /// The Info.plist keys `package-app.sh` writes.
    public enum InfoKey {
        public static let environment = "CVPolarEnvironment"
        public static let organizationID = "CVPolarOrganizationID"
        public static let portalURL = "CVPolarPortalURL"
        public static let checkoutURL = "CVPolarCheckoutURL"
    }

    /// Reads CVPolarEnvironment, CVPolarOrganizationID, CVPolarPortalURL and CVPolarCheckoutURL.
    /// Nil when the environment is missing or unknown, the organization id is empty or not a UUID,
    /// the portal URL is missing, or a URL is not https. An empty checkout URL means none.
    public static func load(info: [String: Any]?) -> PolarConfig? {
        guard let info,
              let environment = text(info[InfoKey.environment]).flatMap(Environment.init(rawValue:)),
              let organizationID = text(info[InfoKey.organizationID]), UUID(uuidString: organizationID) != nil,
              let portal = text(info[InfoKey.portalURL]).flatMap(httpsURL) else { return nil }
        var checkout: URL?
        if let value = text(info[InfoKey.checkoutURL]) {
            guard let url = httpsURL(value) else { return nil }
            checkout = url
        }
        return PolarConfig(environment: environment, organizationID: organizationID, portalURL: portal, checkoutURL: checkout)
    }

    /// The settings of the running build. Debug builds started with `CREATIVEVAULT_SUPPORT_DIR`
    /// read `CREATIVEVAULT_POLAR_ENV`, `CREATIVEVAULT_POLAR_ORG`, `CREATIVEVAULT_POLAR_PORTAL` and
    /// `CREATIVEVAULT_POLAR_CHECKOUT`, which win over the plist one by one. Release builds ignore
    /// them (`DevEnvironment`), and so does a debug build without `CREATIVEVAULT_SUPPORT_DIR`.
    public static let current: PolarConfig? = resolve(info: Bundle.main.infoDictionary, environment: DevEnvironment.value)

    /// "polar production", "polar sandbox" or "polar off", for `--version` and `--build-info`.
    /// `scripts/check-distribution.sh` reads the word after "polar".
    public static var buildLine: String { line(for: current) }

    static func line(for config: PolarConfig?) -> String {
        config.map { "polar \($0.environment.rawValue)" } ?? "polar off"
    }

    /// `current`, with the environment passed in so tests never read the real one.
    static func resolve(info: [String: Any]?, environment: (String) -> String?) -> PolarConfig? {
        var merged = info ?? [:]
        if environment("CREATIVEVAULT_SUPPORT_DIR") != nil {
            let overrides = [
                "CREATIVEVAULT_POLAR_ENV": InfoKey.environment,
                "CREATIVEVAULT_POLAR_ORG": InfoKey.organizationID,
                "CREATIVEVAULT_POLAR_PORTAL": InfoKey.portalURL,
                "CREATIVEVAULT_POLAR_CHECKOUT": InfoKey.checkoutURL,
            ]
            for (variable, key) in overrides {
                if let value = environment(variable) { merged[key] = value }
            }
        }
        return load(info: merged)
    }

    /// A trimmed string, or nil when the value is missing, not a string or empty.
    private static func text(_ value: Any?) -> String? {
        guard let string = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty else { return nil }
        return string
    }

    private static func httpsURL(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}
