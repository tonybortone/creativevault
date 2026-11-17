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

    @Test("only a Polar record for this build's environment unlocks")
    func verifier() {
        let verifier = PolarRecordVerifier(config: .test)
        #expect(verifier.isValid(ActivationRecord.test()))
        #expect(verifier.isValid(ActivationRecord.test(activationID: nil)))
        #expect(!verifier.isValid(ActivationRecord.test(environment: .sandbox)))
        #expect(!verifier.isValid(ActivationRecord.test(key: "")))
        #expect(!verifier.isValid(ActivationRecord.test(activationID: "not-a-uuid")))
        var other = ActivationRecord.test()
        other.provider = "paddle"
        #expect(!verifier.isValid(other))
        #expect(!PolarRecordVerifier(config: nil).isValid(ActivationRecord.test()))
        // A record of another organization still unlocks: a build packaged with the wrong id must
        // never lock buyers out (the checker skips such records instead).
        #expect(verifier.isValid(ActivationRecord.test(organizationID: "00000000-0000-4000-8000-0000000000ff")))
    }

    @Test("the activation fingerprint formula is pinned, and never the owner fingerprint")
    func fingerprint() {
        let uuid = "12345678-1234-1234-1234-123456789ABC"
        // printf '%s' "creativevault-activation:12345678-1234-1234-1234-123456789ABC" | shasum -a 256
        #expect(MachineIdentity.fingerprint(uuid: uuid) == "9c4c23a5e36df59b48401781908da5a4566467bf422ad284971ec7aaef856987")
        #expect(MachineIdentity.fingerprint(uuid: uuid.lowercased()) == MachineIdentity.fingerprint(uuid: uuid))
        #expect(MachineIdentity.fingerprint(uuid: uuid) != OwnerBinding.fingerprint(of: uuid))
        // printf '%s' "creativevault-install:0f8fad5b-d9cb-469f-a165-70867728950e" | shasum -a 256
        #expect(MachineIdentity.fingerprint(installID: "0F8FAD5B-D9CB-469F-A165-70867728950E") == "87a647e7d56e3b9d7d84a13be78b9e04b8823bd18069b16116e63b806197cb2c")
        #expect(MachineIdentity.isFingerprint(MachineIdentity.fingerprint(uuid: uuid)))
        #expect(!MachineIdentity.isFingerprint("abc"))
        #expect(!MachineIdentity.isFingerprint(String(repeating: "g", count: 64)))
    }

    @Test("the Mac's name is trimmed, at most 100 characters, and Mac when empty")
    func machineName() {
        #expect(MachineIdentity.displayName("  Studio Mac \n") == "Studio Mac")
        #expect(MachineIdentity.displayName(nil) == "Mac")
        #expect(MachineIdentity.displayName("   ") == "Mac")
        #expect(MachineIdentity.displayName(String(repeating: "x", count: 150)).count == 100)
    }

    @Test("the key hint and the checked date read as the Licence page shows them")
    func display() throws {
        #expect(LicenceDisplay.keyHint("CV-1234-ab12e304") == "\u{2022}\u{2022}\u{2022}\u{2022}E304")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 10)))
        func daysAgo(_ days: Int, hour: Int = 9) -> Date {
            calendar.date(byAdding: .day, value: -days, to: calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now)!)!
        }
        #expect(LicenceDisplay.checked(nil, now: now, calendar: calendar) == "not checked online yet")
        #expect(LicenceDisplay.checked(daysAgo(0, hour: 0), now: now, calendar: calendar) == "checked today")
        #expect(LicenceDisplay.checked(now.addingTimeInterval(3600), now: now, calendar: calendar) == "checked today")
        #expect(LicenceDisplay.checked(daysAgo(1, hour: 23), now: now, calendar: calendar) == "checked yesterday")
        #expect(LicenceDisplay.checked(daysAgo(3), now: now, calendar: calendar) == "checked 3 days ago")
        #expect(LicenceDisplay.checked(daysAgo(6), now: now, calendar: calendar) == "checked 6 days ago")
        #expect(LicenceDisplay.checked(daysAgo(2, hour: 23), now: now, calendar: calendar) == "checked 2 days ago")
        #expect(LicenceDisplay.checked(daysAgo(7), now: now, calendar: calendar) == "checked on 9 Nov")
        let twelfth = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 8)))
        let laterNow = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 8)))
        #expect(LicenceDisplay.checked(twelfth, now: laterNow, calendar: calendar) == "checked on 12 Nov")
        let lastYear = try #require(calendar.date(from: DateComponents(year: 2025, month: 11, day: 12, hour: 8)))
        #expect(LicenceDisplay.checked(lastYear, now: now, calendar: calendar) == "checked on 12 Nov 2025")
    }
}

/// The error a call threw, or nil when it succeeded. (Closures are not inferred as typed throws in
/// the Swift 5 language mode, so the closure throws any Error and the cast checks the type.)
func polarError<T>(_ body: () async throws -> T) async -> PolarError? {
    do {
        _ = try await body()
        return nil
    } catch let error as PolarError {
        return error
    } catch {
        Issue.record("Expected a PolarError, got \(error)")
        return nil
    }
}

@Suite("Polar client")
struct PolarClientTests {
    static let key = "CV-TEST-KEY-0001"
    static let machine = String(repeating: "a", count: 64)

    func client(_ config: PolarConfig = .test, _ handler: @escaping StubURLProtocol.Handler) -> (PolarClient, StubLog) {
        let (session, log) = StubURLProtocol.session(handler)
        return (PolarClient(config: config, session: session), log)
    }

    /// Headers a request must never carry. The stub's own session header is not one of them.
    func expectNoCredentials(_ request: URLRequest) {
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "Polar-Version") == nil)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    }

    @Test("activate posts exactly the key, organization, label, the Mac's code and the app version")
    func activateRequest() async throws {
        let (client, log) = client { _ in Stub.activated() }
        let activation = try await client.activate(key: Self.key, label: "Studio Mac", machine: Self.machine, appVersion: "1.0.0")
        #expect(activation == PolarActivation(activationID: "00000000-0000-4000-8000-0000000000b1", licenceKeyID: "00000000-0000-4000-8000-0000000000c1", limitActivations: 3))
        let request = try #require(log.requests.first)
        #expect(log.requests.count == 1)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://api.polar.sh/v1/customer-portal/license-keys/activate")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("CreativeVault/") == true)
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasSuffix(" (Mac)") == true)
        expectNoCredentials(request)
        let body = try #require(log.bodies.first)
        #expect(Set(body.keys) == ["key", "organization_id", "label", "conditions", "meta"])
        #expect(body["key"] as? String == Self.key)
        #expect(body["organization_id"] as? String == PolarConfig.test.organizationID)
        #expect(body["label"] as? String == "Studio Mac")
        #expect(body["conditions"] as? [String: String] == ["mac": Self.machine])
        #expect(body["meta"] as? [String: String] == ["app_version": "1.0.0"])
    }

    @Test("a sandbox config talks to the sandbox server")
    func sandbox() async throws {
        var config = PolarConfig.test
        config.environment = .sandbox
        let (client, log) = client(config) { _ in Stub.validated() }
        _ = try await client.validate(key: Self.key, activationID: nil, machine: nil)
        #expect(log.requests.first?.url?.absoluteString == "https://sandbox-api.polar.sh/v1/customer-portal/license-keys/validate")
    }

    @Test("validate sends the activation and the same conditions, or leaves both out; deactivate takes a 204")
    func validateAndDeactivate() async throws {
        let id = ActivationRecord.testActivationID
        let (client, log) = client { request in
            switch request.url?.lastPathComponent {
            case "validate":
                let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
                return Stub.validated(activationID: body?["activation_id"] as? String)
            default:
                return Stub.deactivated()
            }
        }
        let validation = try await client.validate(key: Self.key, activationID: id, machine: Self.machine)
        #expect(validation == PolarValidation(licenceKeyID: "00000000-0000-4000-8000-0000000000c1", activationID: id, status: "granted"))
        let keyOnly = try await client.validate(key: Self.key, activationID: nil, machine: nil)
        #expect(keyOnly.activationID == nil)
        try await client.deactivate(key: Self.key, activationID: id)

        let bodies = log.bodies
        #expect(log.actions == ["validate", "validate", "deactivate"])
        #expect(Set(bodies[0].keys) == ["key", "organization_id", "activation_id", "conditions"])
        #expect(bodies[0]["activation_id"] as? String == id)
        #expect(bodies[0]["conditions"] as? [String: String] == ["mac": Self.machine])
        #expect(Set(bodies[1].keys) == ["key", "organization_id"])
        #expect(Set(bodies[2].keys) == ["key", "organization_id", "activation_id"])
        #expect(bodies[2]["activation_id"] as? String == id)
        log.requests.forEach(expectNoCredentials)
    }

    /// One answer, one call, one mapped error.
    func mapped(_ reply: (HTTPURLResponse, Data), call: String = "activate") async -> PolarError? {
        let (client, _) = client { _ in reply }
        switch call {
        case "validate": return await polarError { try await client.validate(key: Self.key, activationID: ActivationRecord.testActivationID, machine: Self.machine) }
        case "deactivate": return await polarError { try await client.deactivate(key: Self.key, activationID: ActivationRecord.testActivationID) }
        default: return await polarError { try await client.activate(key: Self.key, label: "Test Mac", machine: Self.machine, appVersion: "1.0.0") }
        }
    }

    @Test("every Polar answer maps to its error")
    func errorMapping() async {
        // Activate, 403.
        #expect(await mapped(Stub.notPermitted("License key is no longer active. This license key can not be activated.")) == .keyNotActive)
        #expect(await mapped(Stub.notPermitted("License key has expired.")) == .keyExpired)
        #expect(await mapped(Stub.notPermitted("This license key does not support activations. Use the /validate endpoint instead to check license validity.")) == .activationsNotSupported)
        #expect(await mapped(Stub.notPermitted("License key activation limit already reached")) == .activationLimitReached)
        #expect(await mapped(Stub.notPermitted("Not permitted")) == .notPermitted("Not permitted"))
        #expect(await mapped(Stub.response(403)) == .notPermitted(nil))
        // Validate, 404.
        #expect(await mapped(Stub.notFound("License key is no longer active."), call: "validate") == .keyNotActive)
        #expect(await mapped(Stub.notFound("License key has expired."), call: "validate") == .keyExpired)
        #expect(await mapped(Stub.notFound("License key does not match required conditions"), call: "validate") == .conditionsMismatch)
        #expect(await mapped(Stub.notFound(), call: "validate") == .notFound("Not found"))
        #expect(await mapped(Stub.notFound("License key does not match given benefit."), call: "validate") == .notFound("License key does not match given benefit."))
        // A 404 that is not Polar's (a proxy, a captive portal) is never a definite answer.
        #expect(await mapped(Stub.text(404, "<html><body>Not Found</body></html>"), call: "validate") == .server(404))
        #expect(await mapped(Stub.response(404, json: ["detail": "Not found"]), call: "validate") == .server(404))
        #expect(await mapped(Stub.notFound(), call: "deactivate") == .notFound("Not found"))
        // Everything else.
        #expect(await mapped(Stub.polarError(422, "RequestValidationError", "invalid")) == .invalidRequest)
        #expect(await mapped(Stub.response(429, headers: ["Retry-After": "30"])) == .rateLimited(retryAfter: 30))
        #expect(await mapped(Stub.response(429)) == .rateLimited(retryAfter: nil))
        #expect(await mapped(Stub.response(500)) == .server(500))
        #expect(await mapped(Stub.text(502, "Bad gateway"), call: "validate") == .server(502))
        #expect(await mapped(Stub.response(200, json: ["label": "Test Mac"])) == .unreadableResponse)
        #expect(await mapped(Stub.text(200, "<html>Sign in to the Wi-Fi</html>"), call: "validate") == .unreadableResponse)
        #expect(await mapped(Stub.validated(activationID: "00000000-0000-4000-8000-0000000000ff"), call: "validate") == .unreadableResponse)
        #expect(await mapped(Stub.validated(), call: "validate") == .unreadableResponse)
    }

    @Test("a connection that fails is offline", arguments: [URLError.Code.notConnectedToInternet, .timedOut, .secureConnectionFailed, .cannotFindHost])
    func offline(code: URLError.Code) async {
        let (client, _) = client { _ in throw URLError(code) }
        #expect(await polarError { try await client.validate(key: Self.key, activationID: nil, machine: nil) } == .offline)
    }

    @Test("with no Polar settings nothing is sent")
    func unavailable() async {
        let service = UnavailableLicenceService()
        #expect(await polarError { try await service.activate(key: Self.key, label: "Mac", machine: Self.machine, appVersion: "1.0.0") } == .unavailable)
        #expect(await polarError { try await service.validate(key: Self.key, activationID: nil, machine: nil) } == .unavailable)
        #expect(await polarError { try await service.deactivate(key: Self.key, activationID: ActivationRecord.testActivationID) } == .unavailable)
    }

    @Test("a pasted key loses its line breaks, spaces and quotes; too short or too long is refused")
    func cleanKey() {
        #expect(LicenceKey.clean("  \"CV-1234-ABCD-EF56\"\n") == "CV-1234-ABCD-EF56")
        #expect(LicenceKey.clean("\u{201C}CV-1234-\nABCD-EF56\u{201D}") == "CV-1234-ABCD-EF56")
        #expect(LicenceKey.clean("short") == nil)
        #expect(LicenceKey.clean("        ") == nil)
        #expect(LicenceKey.clean(String(repeating: "K", count: 201)) == nil)
        #expect(LicenceKey.clean(String(repeating: "K", count: 200))?.count == 200)
    }
}

@Suite("Records")
struct LicenceRecordTests {
    static let installID = "0F8FAD5B-D9CB-469F-A165-70867728950E"

    /// A record with something in every field the checker leaves behind.
    static func seed(_ licence: LicenceStore) throws -> TurnedOff {
        let turnedOff = TurnedOff(at: Sample.date, reason: .notActive, key: "CV-OLD-KEY-0001")
        try licence.mutate { state in
            state.turnedOff = turnedOff
            state.installID = installID
        }
        return turnedOff
    }

    @Test("turnedOff and installID survive a save counted by the app, by the Chrome host, and a new activation")
    func survivesWrites() throws {
        let library = try TempLibrary()
        let licence = library.licence(verifier: PolarRecordVerifier(config: .test))
        let turnedOff = try Self.seed(licence)

        try licence.recordSave()
        #expect(licence.load().turnedOff == turnedOff)
        #expect(licence.load().installID == Self.installID)

        let reply = try Sample.jsonObject(library.host(licence: licence).handle(Sample.request(["type": "save", "save": Sample.saveObject(Sample.save(title: "Counted by Chrome"))])))
        #expect(reply["ok"] as? Bool == true, "\(reply)")
        #expect(licence.load().savesMade == 2)
        #expect(licence.load().turnedOff == turnedOff)
        #expect(licence.load().installID == Self.installID)

        // A new activation clears turnedOff only.
        try licence.storeActivation(ActivationRecord.test(key: "CV-NEW-KEY-0002"))
        let state = licence.load()
        #expect(state.turnedOff == nil)
        #expect(state.installID == Self.installID)
        #expect(state.savesMade == 2)
        #expect(state.activation?.key == "CV-NEW-KEY-0002")
    }

    @Test("a broken turnedOff or installID reads as nil and keeps the counter and the activation")
    func brokenFields() throws {
        let library = try TempLibrary(copyFixture: false)
        let licence = library.licence(verifier: PolarRecordVerifier(config: .test))
        for _ in 0..<4 { try licence.recordSave() }
        try licence.storeActivation(ActivationRecord.test())
        let url = library.support.appendingPathComponent("licence-test.json")
        var object = try Sample.jsonObject(Data(contentsOf: url))
        object["turnedOff"] = ["at": "yesterday", "reason": "unknown"]
        object["installID"] = "not a uuid"
        try JSONSerialization.data(withJSONObject: object).write(to: url)

        let state = licence.load()
        #expect(state.turnedOff == nil)
        #expect(state.installID == nil)
        #expect(state.savesMade == 4)
        #expect(state.activation == ActivationRecord.test())
        #expect(licence.status == .licensed)

        // The decoder reads each field on its own too.
        let decoded = try JSONDecoder().decode(LicenceState.self, from: Data(contentsOf: url))
        #expect(decoded.turnedOff == nil && decoded.installID == nil)
        #expect(decoded.savesMade == 4)
        #expect(decoded.activation == ActivationRecord.test())
    }

    @Test("an activation that cannot be decoded is dropped, never the counter")
    func undecodableActivation() throws {
        let library = try TempLibrary(copyFixture: false)
        let url = library.support.appendingPathComponent("licence-test.json")
        // The shape of the first builds' record, which no verifier ever accepted.
        try Data(#"{"savesMade":7,"activation":{"key":"CV-X","proof":"c2lnbmVk","activatedAt":0}}"#.utf8).write(to: url)
        let licence = library.licence(verifier: PolarRecordVerifier(config: .test))
        #expect(licence.load().activation == nil)
        #expect(licence.status == .trial(used: 7, left: 13))
    }

    @Test("with no hardware UUID, one install id is made, stored once and reused")
    func installIDIdentity() throws {
        let library = try TempLibrary(copyFixture: false)
        let licence = library.licence
        let environment: (String) -> String? = { _ in nil }
        let first = try licence.machineIdentity(platformUUID: { nil }, environment: environment, computerName: { "Studio" })
        let stored = try #require(licence.load().installID)
        let second = try licence.machineIdentity(platformUUID: { nil }, environment: environment, computerName: { "Studio" })
        let third = try licence.machineIdentity(platformUUID: { "" }, environment: environment, computerName: { nil })
        #expect(first.source == .installID)
        #expect(first.fingerprint == MachineIdentity.fingerprint(installID: stored))
        #expect(second.fingerprint == first.fingerprint && third.fingerprint == first.fingerprint)
        #expect(licence.load().installID == stored)
        #expect(first.name == "Studio")
        #expect(third.name == "Mac")
    }

    @Test("a hardware UUID gives .hardware and stores nothing; the fingerprint override needs CREATIVEVAULT_SUPPORT_DIR")
    func hardwareIdentity() throws {
        let library = try TempLibrary(copyFixture: false)
        let licence = library.licence
        let uuid = "12345678-1234-1234-1234-123456789ABC"
        let plain = try licence.machineIdentity(platformUUID: { uuid }, environment: { _ in nil }, computerName: { "Studio" })
        #expect(plain == MachineIdentity(fingerprint: MachineIdentity.fingerprint(uuid: uuid), name: "Studio", source: .hardware))
        #expect(!FileManager.default.fileExists(atPath: library.support.appendingPathComponent("licence-test.json").path))

        let override = String(repeating: "c", count: 64)
        let without = ["CREATIVEVAULT_MACHINE_FINGERPRINT": override, "CREATIVEVAULT_MACHINE_NAME": "Test Mac A"]
        let ignored = try licence.machineIdentity(platformUUID: { uuid }, environment: { without[$0] }, computerName: { "Studio" })
        #expect(ignored.source == .hardware)
        #expect(ignored.name == "Studio")

        let with = without.merging(["CREATIVEVAULT_SUPPORT_DIR": library.support.path]) { a, _ in a }
        let used = try licence.machineIdentity(platformUUID: { uuid }, environment: { with[$0] }, computerName: { "Studio" })
        #expect(used == MachineIdentity(fingerprint: override, name: "Test Mac A", source: .override))

        let bad = with.merging(["CREATIVEVAULT_MACHINE_FINGERPRINT": "short"]) { _, b in b }
        #expect(try licence.machineIdentity(platformUUID: { uuid }, environment: { bad[$0] }, computerName: { nil }).source == .hardware)
    }

    @Test("removing an activation keeps the key only when an online check turned it off")
    func removeActivation() throws {
        let library = try TempLibrary(copyFixture: false)
        let licence = library.licence(verifier: PolarRecordVerifier(config: .test))
        try licence.storeActivation(ActivationRecord.test())
        let off = TurnedOff(at: Sample.date, reason: .macsInUse, key: "CV-TEST-KEY-0001")
        try licence.removeActivation(turnedOff: off)
        #expect(licence.load().activation == nil)
        #expect(licence.load().turnedOff == off)
        try licence.storeActivation(ActivationRecord.test())
        try licence.removeActivation(turnedOff: nil)
        #expect(licence.load().activation == nil)
        #expect(licence.load().turnedOff == nil)
        #expect(licence.status == .trial(used: 0, left: 20))
    }

    @Test("the owner build is licensed from the store's own flag")
    func ownerBuild() throws {
        let library = try TempLibrary(copyFixture: false)
        for _ in 0..<20 { try library.licence.recordSave() }
        #expect(library.licence.status == .trialEnded)
        #expect(library.licence(ownerBuild: true).status == .licensed)
    }

    /// Counts every call, and refuses it: what a Keychain the binary is no longer trusted by does.
    final class RecordingVault: LicenceVault, @unchecked Sendable {
        struct Asked: Error {}
        private let lock = NSLock()
        private var count = 0
        var calls: Int { lock.lock(); defer { lock.unlock() }; return count }
        func read() throws -> Data? { lock.lock(); count += 1; lock.unlock(); throw Asked() }
        func write(_ data: Data) throws { lock.lock(); count += 1; lock.unlock(); throw Asked() }
    }

    @Test("the owner build never reads or writes the vault, in the app or the Chrome host, so it never asks for the Keychain")
    func ownerBuildNeverTouchesTheVault() throws {
        let library = try TempLibrary()
        let vault = RecordingVault()
        let owner = LicenceStore(vault: vault, verifier: PolarRecordVerifier(config: .test), lockURL: library.support.appendingPathComponent("licence.lock"), ownerBuild: true)

        #expect(owner.status == .licensed)
        #expect(owner.load() == LicenceState())
        try owner.recordSave()
        try owner.ensureCanSave()
        #expect(try owner.performSave { 42 } == 42)
        try owner.storeActivation(ActivationRecord.test())
        try owner.mutate { $0.savesMade = 3 }
        try owner.removeActivation(turnedOff: nil)
        _ = try owner.machineIdentity(platformUUID: { nil }, environment: { _ in nil }, computerName: { "Owner Mac" })

        // The Chrome host: a ping and a save, as Chrome sends them.
        let host = library.host(licence: owner)
        let ping = try Sample.jsonObject(host.handle(Sample.request(["type": "ping"])))
        #expect(ping["ok"] as? Bool == true)
        #expect(ping["freeSavesLeft"] == nil)
        let saved = try Sample.jsonObject(host.handle(Sample.request(["type": "save", "save": Sample.saveObject(Sample.save(title: "Owner save"))])))
        #expect(saved["ok"] as? Bool == true, "\(saved)")

        #expect(vault.calls == 0)
    }

    @Test("live() gives the owner build a vault that never touches the Keychain, and other builds the Keychain or the test file")
    func liveVaults() throws {
        let library = try TempLibrary(copyFixture: false)
        let owner = LicenceStore.live(ownerBuild: true, support: library.support, testFile: false, config: .test)
        #expect(owner.ownerBuild)
        #expect(owner.vault is OwnerBuildVault)
        #expect(LicenceStore.live(ownerBuild: false, support: library.support, testFile: true, config: .test).vault is FileLicenceVault)
        // Constructing the Keychain vault reads nothing.
        let standard = LicenceStore.live(ownerBuild: false, support: library.support, testFile: false, config: .test)
        #expect(standard.vault is KeychainLicenceVault)
        #expect(!standard.ownerBuild)
    }
}

// MARK: The checker

/// A clock the test moves by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = Sample.date) { current = start }

    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func advance(hours: Double) {
        lock.lock(); defer { lock.unlock() }
        current = current.addingTimeInterval(hours * 3600)
    }

    var read: @Sendable () -> Date { { [self] in now } }
}

/// A checker on a file vault in a temporary folder, a stubbed Polar and a clock moved by hand.
struct CheckerRig {
    static let newActivation = "00000000-0000-4000-8000-0000000000b1"

    let library: TempLibrary
    let store: LicenceStore
    let clock = TestClock()
    let sleeps = SleepRecorder()
    let queue: AnswerQueue
    let log: StubLog
    let checker: LicenceChecker

    init(
        machine: MachineIdentity = .test,
        config: PolarConfig? = .test,
        ownerBuild: Bool = false,
        vault: (any LicenceVault)? = nil,
        handler: StubURLProtocol.Handler? = nil
    ) throws {
        library = try TempLibrary(copyFixture: false)
        let verifier = PolarRecordVerifier(config: .test)
        if let vault {
            store = LicenceStore(vault: vault, verifier: verifier, lockURL: library.support.appendingPathComponent("licence.lock"), ownerBuild: ownerBuild)
        } else {
            store = library.licence(verifier: verifier, ownerBuild: ownerBuild)
        }
        let queue = AnswerQueue([])
        self.queue = queue
        let (session, log) = handler.map { StubURLProtocol.session($0) } ?? StubURLProtocol.session(queue)
        self.log = log
        checker = LicenceChecker(
            store: store,
            service: PolarClient(config: config ?? .test, session: session),
            config: config,
            machine: machine,
            appVersion: "1.0.0",
            now: clock.read,
            sleep: sleeps.sleep
        )
    }

    /// Stores `record` as this Mac's activation, checked now unless it says otherwise.
    @discardableResult
    func seed(_ record: ActivationRecord = .test(), checkedNow: Bool = true) throws -> ActivationRecord {
        var record = record
        if checkedNow, record.lastAttemptAt == nil {
            record.lastAttemptAt = clock.now
            record.lastValidatedAt = clock.now
        }
        try store.storeActivation(record)
        return record
    }

    func answer(_ reply: (HTTPURLResponse, Data)) { queue.add(reply) }
    func answer(failing code: URLError.Code) { queue.add(.fail(code)) }

    var record: ActivationRecord? { store.load().activation }
}

@Suite("Activation")
struct ActivationTests {
    @Test("a 200 stores this Mac's activation and unlocks, and the Chrome host sees it")
    func activates() async throws {
        let rig = try CheckerRig()
        rig.answer(Stub.activated())
        let record = try await rig.checker.activate(key: "CV-TEST-KEY-0001")
        #expect(record.activationID == CheckerRig.newActivation)
        #expect(record.label == "Test Mac")
        #expect(record.machine == MachineIdentity.test.fingerprint)
        #expect(record.environment == .production)
        #expect(record.organizationID == PolarConfig.test.organizationID)
        #expect(record.lastValidatedAt == rig.clock.now)
        #expect(rig.record == record)
        #expect(rig.store.status == .licensed)
        let ping = try Sample.jsonObject(rig.library.host(licence: rig.store).handle(Sample.request(["type": "ping"])))
        #expect(ping["ok"] as? Bool == true)
        #expect(ping["freeSavesLeft"] == nil)
    }

    @Test("a key too short or only spaces is refused and nothing is sent; a pasted key is cleaned first")
    func cleansKeys() async throws {
        let rig = try CheckerRig()
        await #expect(throws: LicenceActionError.invalidKey) { try await rig.checker.activate(key: "CV-12") }
        await #expect(throws: LicenceActionError.invalidKey) { try await rig.checker.activate(key: "          ") }
        #expect(rig.log.requests.isEmpty)
        rig.answer(Stub.activated())
        _ = try await rig.checker.activate(key: "  \"CV-1234-ABCD-EF56\"\n")
        #expect(rig.log.bodies.first?["key"] as? String == "CV-1234-ABCD-EF56")
    }

    @Test("all 3 Macs in use is thrown and nothing is stored")
    func limitReached() async throws {
        let rig = try CheckerRig()
        rig.answer(Stub.notPermitted("License key activation limit already reached"))
        await #expect(throws: LicenceActionError.polar(.activationLimitReached)) { try await rig.checker.activate(key: "CV-TEST-KEY-0001") }
        #expect(rig.record == nil)
        #expect(rig.store.status == .trial(used: 0, left: 20))
    }

    @Test("the same key already active on this Mac is validated, never activated again")
    func sameKeyHere() async throws {
        let rig = try CheckerRig()
        let old = try rig.seed()
        rig.clock.advance(hours: 2)
        rig.answer(Stub.validated(activationID: old.activationID))
        let record = try await rig.checker.activate(key: old.key)
        #expect(rig.log.actions == ["validate"])
        #expect(rig.log.bodies.first?["activation_id"] as? String == old.activationID)
        #expect(record.activationID == old.activationID)
        #expect(record.lastValidatedAt == rig.clock.now)
    }

    @Test("a benefit with no activation limit falls back to validating the key alone")
    func noActivations() async throws {
        let rig = try CheckerRig()
        rig.answer(Stub.notPermitted("This license key does not support activations. Use the /validate endpoint instead to check license validity."))
        rig.answer(Stub.validated())
        let record = try await rig.checker.activate(key: "CV-TEST-KEY-0001")
        #expect(record.activationID == nil)
        #expect(rig.log.actions == ["activate", "validate"])
        #expect(Set(rig.log.bodies[1].keys) == ["key", "organization_id"])
        #expect(rig.store.status == .licensed)
    }

    @Test("a Keychain write that fails twice gives the new activation back and says so")
    func storeFails() async throws {
        let rig = try CheckerRig(vault: FailingVault())
        rig.answer(Stub.activated())
        rig.answer(Stub.deactivated())
        await #expect(throws: LicenceActionError.storeUnavailable) { try await rig.checker.activate(key: "CV-TEST-KEY-0001") }
        #expect(rig.log.actions == ["activate", "deactivate"])
        #expect(rig.log.bodies[1]["activation_id"] as? String == CheckerRig.newActivation)
        #expect(rig.sleeps.durations.contains(.milliseconds(200)))
    }

    @Test("a failed write while restoring the same key never gives back the activation this Mac uses")
    func storeFailsSameKey() async throws {
        let record = ActivationRecord.test(lastAttemptAt: Sample.date)
        let stored = try JSONEncoder().encode(LicenceState(savesMade: 3, activation: record))
        let rig = try CheckerRig(vault: FailingVault(stored: stored))
        // Later than the stored check, so the refreshed record must be written (and the write fails).
        rig.clock.advance(hours: 2)
        rig.answer(Stub.validated(activationID: record.activationID))
        await #expect(throws: LicenceActionError.storeUnavailable) { try await rig.checker.activate(key: record.key) }
        #expect(rig.log.actions == ["validate"])
        #expect(rig.record == record)
        #expect(rig.store.status == .licensed)
    }

    @Test("a new key frees the old activation made on this Mac, one second later, and never another Mac's")
    func replacesKey() async throws {
        let here = try CheckerRig()
        let old = try here.seed(.test(key: "CV-OLD-KEY-0001"))
        here.answer(Stub.activated())
        here.answer(Stub.deactivated())
        let record = try await here.checker.activate(key: "CV-NEW-KEY-0002")
        #expect(record.key == "CV-NEW-KEY-0002")
        #expect(here.log.actions == ["activate", "deactivate"])
        #expect(here.log.bodies[1]["key"] as? String == "CV-OLD-KEY-0001")
        #expect(here.log.bodies[1]["activation_id"] as? String == old.activationID)
        #expect(here.sleeps.durations.contains { $0 >= .seconds(1) })

        let copied = try CheckerRig()
        try copied.seed(.test(key: "CV-OLD-KEY-0001", machine: MachineIdentity.otherMac.fingerprint))
        copied.answer(Stub.activated())
        _ = try await copied.checker.activate(key: "CV-NEW-KEY-0002")
        #expect(copied.log.actions == ["activate"])
    }

    @Test("a short 429 waits and tries once more; a long one is thrown after one request")
    func rateLimited() async throws {
        let short = try CheckerRig()
        short.answer(Stub.response(429, headers: ["Retry-After": "2"]))
        short.answer(Stub.activated())
        _ = try await short.checker.activate(key: "CV-TEST-KEY-0001")
        #expect(short.log.actions == ["activate", "activate"])
        #expect(short.sleeps.durations == [.seconds(2)])

        let long = try CheckerRig()
        long.answer(Stub.response(429, headers: ["Retry-After": "30"]))
        await #expect(throws: LicenceActionError.polar(.rateLimited(retryAfter: 30))) { try await long.checker.activate(key: "CV-TEST-KEY-0001") }
        #expect(long.log.actions == ["activate"])
        #expect(long.sleeps.durations.isEmpty)
    }

    @Test("with no Polar settings, activation sends nothing")
    func noConfig() async throws {
        let rig = try CheckerRig(config: nil)
        await #expect(throws: LicenceActionError.polar(.unavailable)) { try await rig.checker.activate(key: "CV-0000-0000-0000") }
        #expect(rig.log.requests.isEmpty)
    }
}

@Suite("Daily check and offline grace")
struct DailyCheckTests {
    @Test("not due before 24 hours, due at 24 hours, and due when the clock moved back")
    func due() async throws {
        let rig = try CheckerRig()
        let record = try rig.seed()
        #expect(rig.checker.nextCheck(for: rig.store.load()) == rig.clock.now.addingTimeInterval(24 * 3600))
        rig.clock.advance(hours: 23)
        #expect(await rig.checker.checkIfDue() == .notDue)
        rig.clock.advance(hours: 1)
        rig.answer(Stub.validated(activationID: record.activationID))
        #expect(await rig.checker.checkIfDue() == .confirmed)
        #expect(rig.record?.lastValidatedAt == rig.clock.now)

        let back = try CheckerRig()
        try back.seed(.test(lastAttemptAt: back.clock.now.addingTimeInterval(3600)))
        #expect(back.checker.nextCheck(for: back.store.load()) == back.clock.now)
        back.answer(Stub.validated(activationID: ActivationRecord.testActivationID))
        #expect(await back.checker.checkIfDue() == .confirmed)
    }

    @Test("400 days offline: still licensed, and only lastAttemptAt moves")
    func offlineForever() async throws {
        let rig = try CheckerRig()
        let record = try rig.seed()
        for _ in 0..<400 {
            rig.clock.advance(hours: 24)
            rig.answer(failing: .notConnectedToInternet)
            #expect(await rig.checker.checkIfDue() == .unreachable)
        }
        var expected = record
        expected.lastAttemptAt = rig.clock.now
        #expect(rig.record == expected)
        #expect(rig.store.status == .licensed)
    }

    @Test("busy, broken or odd answers never count against the licence")
    func oddAnswers() async throws {
        let rig = try CheckerRig()
        try rig.seed()
        let answers = [
            Stub.response(429, headers: ["Retry-After": "30"]),
            Stub.response(500),
            Stub.text(404, "<html>Not Found</html>"),
            Stub.text(200, "<html>Sign in to the Wi-Fi</html>"),
            Stub.validated(activationID: "00000000-0000-4000-8000-0000000000ff"),
            Stub.polarError(422, "RequestValidationError", "invalid"),
            Stub.notPermitted("Not permitted"),
        ]
        for reply in answers {
            rig.clock.advance(hours: 24)
            rig.answer(reply)
            #expect(await rig.checker.checkIfDue() == .unreachable)
            #expect(rig.record?.pendingRejection == nil)
        }
        #expect(rig.store.status == .licensed)
    }

    @Test("definite answers turn the licence off only at 3 over at least 72 hours, keeping the key")
    func strikes() async throws {
        let rig = try CheckerRig()
        try rig.seed()
        rig.answer(Stub.notFound())
        #expect(await rig.checker.checkNow() == .strike(count: 1))
        rig.clock.advance(hours: 1)
        rig.answer(Stub.notFound("License key is no longer active."))
        #expect(await rig.checker.checkNow() == .strike(count: 2))
        #expect(rig.record?.pendingRejection?.count == 2)
        #expect(rig.store.status == .licensed)

        // Three over 71 hours: still licensed.
        rig.clock.advance(hours: 70)
        rig.answer(Stub.notFound("License key has expired."))
        #expect(await rig.checker.checkNow() == .strike(count: 3))
        #expect(rig.store.status == .licensed)

        // The next one makes 4, spread over 72 hours: turned off.
        rig.clock.advance(hours: 1)
        rig.answer(Stub.notFound())
        #expect(await rig.checker.checkNow() == .turnedOff(.notActive))
        let state = rig.store.load()
        #expect(state.activation == nil)
        #expect(state.turnedOff == TurnedOff(at: rig.clock.now, reason: .notActive, key: "CV-TEST-KEY-0001"))
    }

    @Test("turned off falls back to the free save counter", arguments: [(25, LicenceStatus.trialEnded), (5, .trial(used: 5, left: 15))])
    func fallsBack(saves: Int, status: LicenceStatus) async throws {
        let rig = try CheckerRig()
        try rig.seed()
        for _ in 0..<saves { try rig.store.recordSave() }
        for hours in [0.0, 36, 36] {
            rig.clock.advance(hours: hours)
            rig.answer(Stub.notFound())
            _ = await rig.checker.checkNow()
        }
        #expect(rig.store.load().turnedOff != nil)
        #expect(rig.store.status == status)
    }

    @Test("while an answer is pending, the next check is due 12 hours after it, not sooner")
    func pendingInterval() async throws {
        let rig = try CheckerRig()
        try rig.seed()
        rig.answer(Stub.notFound())
        #expect(await rig.checker.checkNow() == .strike(count: 1))
        let answeredAt = rig.clock.now
        #expect(rig.checker.nextCheck(for: rig.store.load()) == answeredAt.addingTimeInterval(12 * 3600))
        rig.clock.advance(hours: 11)
        #expect(await rig.checker.checkIfDue() == .notDue)
        rig.clock.advance(hours: 1)
        rig.answer(Stub.notFound())
        #expect(await rig.checker.checkIfDue() == .strike(count: 2))
    }

    @Test("a 200 between definite answers clears them, and the count starts again")
    func confirmationClears() async throws {
        let rig = try CheckerRig()
        let record = try rig.seed()
        rig.answer(Stub.notFound())
        rig.answer(Stub.notFound())
        rig.answer(Stub.validated(activationID: record.activationID))
        rig.answer(Stub.notFound())
        #expect(await rig.checker.checkNow() == .strike(count: 1))
        rig.clock.advance(hours: 40)
        #expect(await rig.checker.checkNow() == .strike(count: 2))
        rig.clock.advance(hours: 40)
        #expect(await rig.checker.checkNow() == .confirmed)
        #expect(rig.record?.pendingRejection == nil)
        rig.clock.advance(hours: 40)
        #expect(await rig.checker.checkNow() == .strike(count: 1))
    }

    @Test("does not match required conditions never adds a strike")
    func conditionsNeverStrike() async throws {
        let rig = try CheckerRig()
        try rig.seed()
        rig.answer(Stub.notFound("License key does not match required conditions"))
        rig.answer(Stub.activated())
        rig.answer(Stub.deactivated())
        #expect(await rig.checker.checkNow() == .confirmed)
        #expect(rig.record?.pendingRejection == nil)
        #expect(rig.record?.activationID == CheckerRig.newActivation)
        #expect(rig.store.status == .licensed)
    }

    @Test("a record with no activation is checked by its key alone, and turned off like any other")
    func keyOnly() async throws {
        let rig = try CheckerRig()
        try rig.seed(.test(activationID: nil))
        rig.answer(Stub.validated())
        #expect(await rig.checker.checkNow() == .confirmed)
        #expect(Set(rig.log.bodies[0].keys) == ["key", "organization_id"])
        for hours in [0.0, 36, 36] {
            rig.clock.advance(hours: hours)
            rig.answer(Stub.notFound())
            _ = await rig.checker.checkNow()
        }
        #expect(rig.store.load().turnedOff?.reason == .notActive)
        #expect(rig.record == nil)
    }

    @Test("a record of another organization is never checked and never changed")
    func otherOrganization() async throws {
        let rig = try CheckerRig()
        let record = try rig.seed(.test(organizationID: "00000000-0000-4000-8000-0000000000ff"))
        rig.clock.advance(hours: 48)
        #expect(rig.checker.nextCheck(for: rig.store.load()) == nil)
        #expect(await rig.checker.checkIfDue() == .skipped)
        #expect(rig.log.requests.isEmpty)
        #expect(rig.record == record)
        #expect(rig.store.status == .licensed)
    }

    @Test("an answer is dropped when the activation changed while the request ran")
    func dropped() async throws {
        let holder = StoreHolder()
        let replacement = ActivationRecord.test(key: "CV-OTHER-KEY-0009", activationID: "00000000-0000-4000-8000-0000000000d1")
        let rig = try CheckerRig { _ in
            // The person restored another key while the check was on its way.
            try holder.store?.storeActivation(replacement)
            return Stub.notFound()
        }
        holder.store = rig.store
        try rig.seed()
        #expect(await rig.checker.checkNow() == .skipped)
        #expect(rig.record == replacement)
    }

    @Test("the owner build never checks")
    func ownerBuild() async throws {
        let rig = try CheckerRig(ownerBuild: true)
        try rig.seed()
        rig.clock.advance(hours: 48)
        #expect(rig.checker.nextCheck(for: rig.store.load()) == nil)
        #expect(await rig.checker.checkIfDue() == .skipped)
        #expect(rig.log.requests.isEmpty)
    }
}

/// Lets a stub handler reach the store of the rig it belongs to.
final class StoreHolder: @unchecked Sendable {
    var store: LicenceStore?
}

@Suite("Check gate")
struct CheckGateTests {
    @Test("becoming active or waking before the launch check is refused; then at most once in 10 minutes")
    func gate() {
        var gate = LicenceCheckGate()
        let start = Sample.date
        let steps: [(LicenceCheckTrigger, TimeInterval)] = [
            (.becameActive, 0), (.wake, 0), // before the launch check
            (.launch, 30), (.launch, 3600), // launch passes once
            (.becameActive, 60), // 30 seconds after the launch pass
            (.becameActive, 630), (.wake, 930), (.wake, 1230),
        ]
        let passed = steps.map { gate.allows($0.0, now: start.addingTimeInterval($0.1)) }
        #expect(passed == [false, false, true, false, false, true, false, true])
    }
}

@Suite("Moved Mac")
struct MovedMacTests {
    @Test("a record from another Mac is licensed offline, then added as this Mac without touching the other")
    func moves() async throws {
        let rig = try CheckerRig()
        let copied = try rig.seed(.test(machine: MachineIdentity.otherMac.fingerprint))
        #expect(rig.store.status == .licensed)
        #expect(rig.checker.nextCheck(for: rig.store.load()) == rig.clock.now.addingTimeInterval(6 * 3600))
        rig.answer(Stub.activated())
        #expect(await rig.checker.checkNow() == .movedHere)
        #expect(rig.log.actions == ["activate"])
        #expect(rig.log.bodies[0]["key"] as? String == copied.key)
        #expect(rig.log.bodies[0]["label"] as? String == "Test Mac")
        #expect(rig.log.bodies[0]["conditions"] as? [String: String] == ["mac": MachineIdentity.test.fingerprint])
        #expect(rig.record?.activationID == CheckerRig.newActivation)
        #expect(rig.record?.machine == MachineIdentity.test.fingerprint)
        #expect(rig.checker.canDeactivateThisMac(rig.store.load()))
    }

    @Test("only a record of this build's organization counts as moved here")
    func movedHereNeedsOrganization() throws {
        let rig = try CheckerRig()
        try rig.seed(.test(machine: MachineIdentity.otherMac.fingerprint))
        #expect(rig.checker.isMovedHere(rig.store.load()))
        try rig.seed(.test(machine: MachineIdentity.otherMac.fingerprint, organizationID: "00000000-0000-4000-8000-0000000000ff"))
        #expect(!rig.checker.isMovedHere(rig.store.load()))
        try rig.seed(.test(machine: MachineIdentity.test.fingerprint))
        #expect(!rig.checker.isMovedHere(rig.store.load()))
    }

    @Test("all 3 Macs in use keeps the licence, retries after 12 hours, and turns off only after 3 answers over 7 days")
    func macsInUse() async throws {
        let rig = try CheckerRig()
        try rig.seed(.test(machine: MachineIdentity.otherMac.fingerprint))
        for _ in 0..<4 { rig.answer(Stub.notPermitted("License key activation limit already reached")) }
        #expect(await rig.checker.checkNow() == .macsInUse)
        #expect(rig.record?.pendingRejection?.reason == .macsInUse)
        #expect(rig.checker.nextCheck(for: rig.store.load()) == rig.clock.now.addingTimeInterval(12 * 3600))
        rig.clock.advance(hours: 12)
        #expect(await rig.checker.checkIfDue() == .macsInUse)
        rig.clock.advance(hours: 12)
        #expect(await rig.checker.checkIfDue() == .macsInUse)
        #expect(rig.record?.pendingRejection?.count == 3)
        #expect(rig.store.status == .licensed)
        rig.clock.advance(hours: 24 * 7 - 24)
        #expect(await rig.checker.checkIfDue() == .turnedOff(.macsInUse))
        #expect(rig.store.load().turnedOff?.reason == .macsInUse)
    }

    @Test("an install id identity validates with the record's own Mac and never activates")
    func installID() async throws {
        let identity = MachineIdentity(fingerprint: String(repeating: "d", count: 64), name: "Test Mac", source: .installID)
        let rig = try CheckerRig(machine: identity)
        let record = try rig.seed(.test(machine: MachineIdentity.otherMac.fingerprint))
        #expect(rig.checker.nextCheck(for: rig.store.load()) == rig.clock.now.addingTimeInterval(24 * 3600))
        rig.answer(Stub.notFound("License key does not match required conditions"))
        #expect(await rig.checker.checkNow() == .unreachable)
        #expect(rig.log.actions == ["validate"])
        #expect(rig.log.bodies[0]["conditions"] as? [String: String] == ["mac": record.machine])
        #expect(!rig.checker.canDeactivateThisMac(rig.store.load()))
    }

    @Test("a changed fingerprint on this Mac's own record activates anew, then frees the old activation")
    func changedFingerprint() async throws {
        let rig = try CheckerRig()
        let old = try rig.seed()
        rig.answer(Stub.notFound("License key does not match required conditions"))
        rig.answer(Stub.activated())
        rig.answer(Stub.deactivated())
        _ = await rig.checker.checkNow()
        #expect(rig.log.actions == ["validate", "activate", "deactivate"])
        #expect(rig.log.bodies[2]["activation_id"] as? String == old.activationID)
        #expect(rig.sleeps.durations.contains { $0 >= .seconds(1) })
        #expect(rig.record?.activationID == CheckerRig.newActivation)
    }

    @Test("a moved activate that timed out is not tried again before 6 hours")
    func timeout() async throws {
        let rig = try CheckerRig()
        try rig.seed(.test(machine: MachineIdentity.otherMac.fingerprint))
        rig.answer(failing: .timedOut)
        #expect(await rig.checker.checkNow() == .unreachable)
        #expect(rig.checker.nextCheck(for: rig.store.load()) == rig.clock.now.addingTimeInterval(6 * 3600))
        rig.clock.advance(hours: 5)
        #expect(await rig.checker.checkIfDue() == .notDue)
        #expect(rig.log.requests.count == 1)
        #expect(rig.record?.machine == MachineIdentity.otherMac.fingerprint)
    }
}

@Suite("Deactivate")
struct DeactivateTests {
    @Test("a 204 or a plain 404 removes the activation and the key, with no turned off notice", arguments: [204, 404])
    func removes(status: Int) async throws {
        let rig = try CheckerRig()
        try rig.seed()
        rig.answer(status == 204 ? Stub.deactivated() : Stub.notFound())
        try await rig.checker.deactivateThisMac()
        let state = rig.store.load()
        #expect(state.activation == nil)
        #expect(state.turnedOff == nil)
        #expect(rig.store.status == .trial(used: 0, left: 20))
        #expect(rig.log.bodies[0]["activation_id"] as? String == ActivationRecord.testActivationID)
    }

    @Test("offline keeps everything, and the Mac stays active")
    func offline() async throws {
        let rig = try CheckerRig()
        let record = try rig.seed()
        rig.answer(failing: .notConnectedToInternet)
        await #expect(throws: LicenceActionError.polar(.offline)) { try await rig.checker.deactivateThisMac() }
        #expect(rig.record == record)
        #expect(rig.store.status == .licensed)
    }

    @Test("another Mac's activation cannot be deactivated from here, and nothing is sent")
    func notThisMac() async throws {
        let rig = try CheckerRig()
        try rig.seed(.test(machine: MachineIdentity.otherMac.fingerprint))
        #expect(!rig.checker.canDeactivateThisMac(rig.store.load()))
        await #expect(throws: LicenceActionError.notThisMac) { try await rig.checker.deactivateThisMac() }
        #expect(rig.log.requests.isEmpty)
        #expect(rig.store.status == .licensed)
    }

    @Test("a record of another organization cannot be deactivated from here, and nothing is sent")
    func otherOrganization() async throws {
        let rig = try CheckerRig()
        let record = try rig.seed(.test(organizationID: "00000000-0000-4000-8000-0000000000ff"))
        #expect(!rig.checker.canDeactivateThisMac(rig.store.load()))
        await #expect(throws: LicenceActionError.notThisMac) { try await rig.checker.deactivateThisMac() }
        #expect(rig.log.requests.isEmpty)
        #expect(rig.record == record)
        #expect(rig.store.status == .licensed)

        // A record of the other environment, or a build with no Polar settings: no Deactivate either.
        let sandbox = try CheckerRig()
        var config = PolarConfig.test
        config.environment = .sandbox
        try sandbox.seed()
        let other = LicenceChecker(store: sandbox.store, service: UnavailableLicenceService(), config: config, machine: .test, appVersion: "1.0.0")
        #expect(!other.canDeactivateThisMac(sandbox.store.load()))
        #expect(!LicenceChecker(store: sandbox.store, service: UnavailableLicenceService(), config: nil, machine: .test, appVersion: "1.0.0").canDeactivateThisMac(sandbox.store.load()))
    }

    @Test("a record with no activation is removed here, with no call")
    func keyOnly() async throws {
        let rig = try CheckerRig()
        try rig.seed(.test(activationID: nil))
        try await rig.checker.deactivateThisMac()
        #expect(rig.record == nil)
        #expect(rig.log.requests.isEmpty)
    }

    @Test("the owner build offers no Deactivate")
    func ownerBuild() throws {
        let rig = try CheckerRig(ownerBuild: true)
        try rig.seed()
        #expect(!rig.checker.canDeactivateThisMac(rig.store.load()))
    }
}

/// The words of licence-sync.md A12, exactly.
@Suite("Licence copy")
struct LicenceCopyTests {
    @Test("each activation error has its own words")
    func activationErrors() {
        let invalid = "That doesn\u{2019}t look like a licence key. Copy it again from your purchase page, then click Activate."
        #expect(LicenceDisplay.activationMessage(.invalidKey) == invalid)
        #expect(LicenceDisplay.activationMessage(.polar(.invalidRequest)) == invalid)
        #expect(LicenceError.invalidKey.errorDescription == invalid)
        #expect(LicenceDisplay.activationMessage(.polar(.notFound("Not found"))) == "CreativeVault couldn\u{2019}t find that key. Copy it again from your purchase page, then click Activate.")
        #expect(LicenceDisplay.activationMessage(.polar(.keyNotActive)) == "This key is no longer active. Click Find my key to check your purchase.")
        #expect(LicenceDisplay.activationMessage(.polar(.keyExpired)) == "This key has expired. Click Find my key to check your purchase.")
        #expect(LicenceDisplay.activationMessage(.polar(.offline)) == "Couldn\u{2019}t check your key. Check your internet connection, then click Activate again.")
        #expect(LicenceDisplay.activationMessage(.polar(.rateLimited(retryAfter: 30))) == "Polar is busy right now. Wait a minute, then click Activate again.")
        let later = "Couldn\u{2019}t check your key just now. Click Activate again in a few minutes."
        for error: PolarError in [.server(500), .unreadableResponse, .notPermitted(nil), .conditionsMismatch, .activationsNotSupported] {
            #expect(LicenceDisplay.activationMessage(.polar(error)) == later, "\(error)")
        }
        #expect(LicenceDisplay.activationMessage(.storeUnavailable) == "Couldn\u{2019}t save your licence on this Mac. Quit and reopen CreativeVault, then click Activate again.")
        #expect(LicenceDisplay.activationMessage(.polar(.unavailable)) == "Unlocking opens with version 1. Until then, everything you saved stays yours to open and copy.")
    }

    @Test("Restore purchase, all 3 Macs in use and Deactivate say what A12 says")
    func dialogs() {
        #expect(LicenceDisplay.restoreAfterUnlock == "After you pay, your key is on your purchase page. Click Find my key, then paste it here.")
        #expect(LicenceDisplay.restoreBody(macName: "Studio Mac") == "Paste your licence key. It works on up to 3 Macs, and this one appears as \u{201C}Studio Mac\u{201D} on your purchase page.")
        #expect(LicenceDisplay.findMyKeyCaption == "Opens your purchase page at Polar. Sign in with the email you paid with to see your key.")
        #expect(LicenceDisplay.privacyCaption == "To check your key, CreativeVault sends it, this Mac\u{2019}s name, a code made from this Mac and the app version to Polar when you click Activate, then about once a day. Nothing about your saves is sent.")
        #expect(LicenceDisplay.macsInUseTitle == "All 3 Macs are in use")
        #expect(LicenceDisplay.macsInUseBody == "Your key is already active on 3 Macs. Open your purchase page, sign in with the email you paid with, and deactivate a Mac you no longer use. Then click Try again.")
        #expect(LicenceDisplay.macsInUseCaption == "Still have that Mac? Open CreativeVault there and click Deactivate this Mac in Settings \u{203A} Licence. If this Mac is listed twice, deactivate the older one.")
        #expect(LicenceDisplay.deactivateBody == "This frees one of your 3 Macs. Your library stays here, ready to open, search and copy. To unlock this Mac again later, click Restore purchase.")
        #expect(LicenceDisplay.deactivatedToast == "This Mac is deactivated. Your key is free to use on another Mac.")
        #expect(LicenceDisplay.deactivationMessage(.polar(.offline)) == "Couldn\u{2019}t deactivate this Mac. Check your internet connection, then click Deactivate again.")
        #expect(LicenceDisplay.deactivationMessage(.polar(.server(503))) == "Couldn\u{2019}t deactivate this Mac just now. Click Deactivate again in a few minutes.")
    }

    @Test("the Licence page and the turned off notice say what A12 says")
    func page() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 10)))
        #expect(LicenceDisplay.thisMacLicensed(key: "CV-1234-ab12e304", lastValidatedAt: now.addingTimeInterval(-86_400), now: now, calendar: calendar) == "Licence key \u{2022}\u{2022}\u{2022}\u{2022}E304 \u{00B7} checked yesterday")
        #expect(LicenceDisplay.thisMacLicensed(key: "CV-1234-ab12e304", lastValidatedAt: nil, now: now, calendar: calendar) == "Licence key \u{2022}\u{2022}\u{2022}\u{2022}E304 \u{00B7} not checked online yet")
        #expect(LicenceDisplay.thisMacTrial == "Your licence can be used on up to 3 Macs")
        #expect(LicenceDisplay.thisMacMoved == "CreativeVault adds this Mac to your licence the next time it\u{2019}s online.")
        #expect(LicenceDisplay.thisMacOwner == "This build is tied to this Mac. No key needed.")
        #expect(LicenceDisplay.allMacsCaption == "Your licence works on up to 3 Macs. To see them all, click Open purchase page.")
        #expect(LicenceDisplay.macsInUseBannerTitle == "All 3 Macs are in use")
        #expect(LicenceDisplay.macsInUseBannerMessage == "This Mac can\u{2019}t join your licence yet. Deactivate a Mac you no longer use on your purchase page.")
        #expect(LicenceDisplay.turnedOffTitle == "This Mac\u{2019}s licence was turned off")
        #expect(LicenceDisplay.turnedOffBannerMessage(.notActive) == "It was deactivated on your purchase page, or the purchase is no longer active.")
        #expect(LicenceDisplay.turnedOffBannerMessage(.macsInUse) == "All 3 Macs were in use, so this Mac couldn\u{2019}t join your licence.")
        #expect(LicenceDisplay.turnedOffDialogBody(.notActive) == "It was deactivated on your purchase page, or the purchase is no longer active. Everything you saved stays here to open, search and copy.")
        #expect(LicenceDisplay.turnedOffDialogBody(.macsInUse) == "All 3 Macs were in use, so this Mac couldn\u{2019}t join your licence. Everything you saved stays here to open, search and copy.")
        #expect(LicenceDisplay.freeSavesLine(1) == "You have 1 free save left.")
        #expect(LicenceDisplay.freeSavesLine(5) == "You have 5 free saves left.")
        #expect(LicenceDisplay.freeSavesLine(0) == nil)
    }
}
