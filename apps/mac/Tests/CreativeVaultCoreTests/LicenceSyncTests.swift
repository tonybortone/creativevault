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
}
