import Foundation
import Testing
@testable import CreativeVaultCore

// Licence, Part A of licence-sync.md: Polar settings, records, the Polar client, the checker.
// Every licence store is a file vault in TempLibrary.support, never the Keychain, and every
// Polar call goes through StubURLProtocol, never the network.

@Suite("Verifier and config")
struct VerifierAndConfigTests {
    static let org = "00000000-0000-4000-8000-000000000001"

    static func info(
        environment: String? = "production",
        org: String? = VerifierAndConfigTests.org,
        portal: String? = "https://polar.sh/test/portal",
        checkout: String? = ""
    ) -> [String: Any] {
        var info: [String: Any] = [:]
        info[PolarConfig.InfoKey.environment] = environment
        info[PolarConfig.InfoKey.organizationID] = org
        info[PolarConfig.InfoKey.portalURL] = portal
        info[PolarConfig.InfoKey.checkoutURL] = checkout
        return info
    }

    @Test("empty, malformed and http settings give no config")
    func badSettings() {
        #expect(PolarConfig.load(info: nil) == nil)
        #expect(PolarConfig.load(info: [:]) == nil)
        // What package-app.sh writes while Config/polar-production.env is empty.
        #expect(PolarConfig.load(info: Self.info(org: "", portal: "", checkout: "")) == nil)
        #expect(PolarConfig.load(info: Self.info(org: "not-a-uuid")) == nil)
        #expect(PolarConfig.load(info: Self.info(org: "00000000-0000-4000-8000-00000000000")) == nil)
        #expect(PolarConfig.load(info: Self.info(environment: nil)) == nil)
        #expect(PolarConfig.load(info: Self.info(environment: "staging")) == nil)
        #expect(PolarConfig.load(info: Self.info(portal: nil)) == nil)
        #expect(PolarConfig.load(info: Self.info(portal: "http://polar.sh/test/portal")) == nil)
        #expect(PolarConfig.load(info: Self.info(portal: "polar.sh/test/portal")) == nil)
        #expect(PolarConfig.load(info: Self.info(checkout: "http://buy.polar.sh/polar_cl_x")) == nil)
        #expect(PolarConfig.load(info: [PolarConfig.InfoKey.environment: 1, PolarConfig.InfoKey.organizationID: Self.org]) == nil)
    }

    @Test("good settings give the right API base")
    func goodSettings() throws {
        let production = try #require(PolarConfig.load(info: Self.info()))
        #expect(production.environment == .production)
        #expect(production.organizationID == Self.org)
        #expect(production.portalURL == URL(string: "https://polar.sh/test/portal"))
        #expect(production.checkoutURL == nil)
        #expect(production.apiBase == URL(string: "https://api.polar.sh"))

        let sandbox = try #require(PolarConfig.load(info: Self.info(environment: "sandbox", checkout: "https://sandbox.polar.sh/checkout/polar_cl_x")))
        #expect(sandbox.environment == .sandbox)
        #expect(sandbox.checkoutURL == URL(string: "https://sandbox.polar.sh/checkout/polar_cl_x"))
        #expect(sandbox.apiBase == URL(string: "https://sandbox-api.polar.sh"))
    }

    @Test("the build line says polar off, production or sandbox")
    func buildLine() throws {
        #expect(PolarConfig.line(for: nil) == "polar off")
        #expect(PolarConfig.line(for: PolarConfig.load(info: Self.info())) == "polar production")
        #expect(PolarConfig.line(for: PolarConfig.load(info: Self.info(environment: "sandbox"))) == "polar sandbox")
        // The tests run without Polar settings, like a swift run.
        #expect(PolarConfig.buildLine == "polar off")
    }

    @Test("the debug variables win over the plist only with CREATIVEVAULT_SUPPORT_DIR")
    func overrides() throws {
        let variables = [
            "CREATIVEVAULT_POLAR_ENV": "sandbox",
            "CREATIVEVAULT_POLAR_ORG": "00000000-0000-4000-8000-000000000002",
            "CREATIVEVAULT_POLAR_PORTAL": "https://sandbox.polar.sh/test/portal",
        ]
        let withoutSupport = PolarConfig.resolve(info: Self.info()) { variables[$0] }
        #expect(withoutSupport?.environment == .production)
        #expect(withoutSupport?.organizationID == Self.org)

        let withSupport = variables.merging(["CREATIVEVAULT_SUPPORT_DIR": "/tmp/cv-test"]) { a, _ in a }
        let overridden = try #require(PolarConfig.resolve(info: Self.info()) { withSupport[$0] })
        #expect(overridden.environment == .sandbox)
        #expect(overridden.organizationID == "00000000-0000-4000-8000-000000000002")
        #expect(overridden.portalURL == URL(string: "https://sandbox.polar.sh/test/portal"))

        // A swift run has no plist keys: the variables alone make a config.
        #expect(PolarConfig.resolve(info: nil) { withSupport[$0] }?.environment == .sandbox)
        #expect(PolarConfig.resolve(info: nil) { variables[$0] } == nil)
    }

    @Test("the checked in Config files are either all empty or all valid", arguments: ["production", "sandbox"])
    func checkedInConfig(environment: String) throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Config/polar-\(environment).env")
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: true)
        var values: [String: String] = [:]
        for line in lines {
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            try #require(parts.count == 2, "\(url.lastPathComponent): \(line)")
            #expect(values[String(parts[0])] == nil, "\(parts[0]) appears twice")
            values[String(parts[0])] = String(parts[1])
        }
        #expect(Set(values.keys) == ["POLAR_ORGANIZATION_ID", "POLAR_PORTAL_URL", "POLAR_CHECKOUT_URL"])
        if values.values.allSatisfy(\.isEmpty) { return }
        let info: [String: Any] = [
            PolarConfig.InfoKey.environment: environment,
            PolarConfig.InfoKey.organizationID: values["POLAR_ORGANIZATION_ID"] ?? "",
            PolarConfig.InfoKey.portalURL: values["POLAR_PORTAL_URL"] ?? "",
            PolarConfig.InfoKey.checkoutURL: values["POLAR_CHECKOUT_URL"] ?? "",
        ]
        #expect(PolarConfig.load(info: info) != nil, "\(url.lastPathComponent) is partly filled or holds a bad value")
    }
}
