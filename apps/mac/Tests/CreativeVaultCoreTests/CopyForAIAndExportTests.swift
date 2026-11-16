import Foundation
import Security
import Testing
@testable import CreativeVaultCore

@Suite("Copy for AI")
struct CopyForAITests {
    let save = Sample.save(
        colours: [.init(hex: "#0a0a0a"), .init(hex: "#5E6AD2"), .init(hex: "#F7F8F8")],
        fonts: [.init(family: "Inter", weights: [600, 400])]
    )

    @Test("matches the format in docs/spec.md, section 5")
    func specFormat() {
        let text = CopyForAI.markdown(.init(save: save, html: "<section class=\"hero\">…</section>\n", hasScreenshot: true), settings: .init())
        #expect(text == """
        ## Linear hero (section)
        Source: https://linear.app
        Fonts: Inter 600, Inter 400
        Colours: #0A0A0A, #5E6AD2, #F7F8F8
        ```html
        <section class="hero">…</section>
        ```
        Screenshot: attached
        """)
    }

    @Test("an image save attaches its original image in place of a screenshot")
    func originalImage() throws {
        let input = CopyForAI.Input(save: save, hasScreenshot: true, hasImage: true)
        let text = CopyForAI.markdown(input, settings: .init())
        #expect(text.hasSuffix("Image: attached, the original file"))
        #expect(!text.contains("Screenshot"))
        let json = try #require(try JSONSerialization.jsonObject(with: Data(CopyForAI.json(input, settings: .init()).utf8)) as? [String: Any])
        #expect(json["image"] as? String == "attached, the original file")
        #expect(json["screenshot"] == nil)
        let off = CopyForAISettings(code: true, screenshot: false, fontsAndColours: true, motion: true, sourceLink: true)
        #expect(!CopyForAI.markdown(input, settings: off).contains("Image:"))
    }

    @Test("follows Settings › Copy for AI")
    func followsSettings() {
        let input = CopyForAI.Input(save: save, html: "<b>x</b>", css: ".x{}", hasScreenshot: true)
        let nothing = CopyForAISettings(code: false, screenshot: false, fontsAndColours: false, motion: false, sourceLink: false)
        #expect(CopyForAI.markdown(input, settings: nothing) == "## Linear hero (section)")

        let codeOnly = CopyForAISettings(code: true, screenshot: false, fontsAndColours: false, motion: false, sourceLink: false)
        let text = CopyForAI.markdown(input, settings: codeOnly)
        #expect(text.contains("```html\n<b>x</b>\n```"))
        #expect(text.contains("```css\n.x{}\n```"))
        #expect(!text.contains("Screenshot"))

        // No screenshot file: never claims one is attached.
        #expect(!CopyForAI.markdown(.init(save: save), settings: .init()).contains("Screenshot"))
    }

    @Test("motion recipe and fences that survive backticks")
    func motionAndFences() {
        let motion = Sample.save(kind: .motion, title: "Card lift", motion: .init(duration: 300, easing: "cubic-bezier(0.2, 0.8, 0.2, 1)", delay: "0ms", properties: ["transform", "box-shadow"], trigger: "hover"))
        let text = CopyForAI.markdown(.init(save: motion, html: "<p>```</p>"), settings: .init())
        #expect(text.contains("## Card lift (motion)"))
        #expect(text.contains("Motion: 300 ms, cubic-bezier(0.2, 0.8, 0.2, 1), delay 0ms, on hover, animates transform, box-shadow"))
        #expect(text.contains("````html\n<p>```</p>\n````"))
    }

    @Test("JSON format is valid JSON with the same parts")
    func jsonFormat() throws {
        var settings = CopyForAISettings()
        settings.format = .json
        let text = CopyForAI.build(.init(save: save, html: "<b></b>", hasScreenshot: true), settings: settings)
        let object = try Sample.jsonObject(Data(text.utf8))
        #expect(object["title"] as? String == "Linear hero")
        #expect(object["source"] as? String == "https://linear.app")
        #expect((object["colours"] as? [[String: Any]])?.first?["hex"] as? String == "#0A0A0A")
        #expect((object["code"] as? [String: Any])?["html"] as? String == "<b></b>")
        #expect(object["screenshot"] as? String == "attached")
    }

    @Test("an empty title falls back to the domain")
    func emptyTitle() {
        let untitled = Sample.save(title: "  ")
        #expect(CopyForAI.markdown(.init(save: untitled), settings: .init()).hasPrefix("## linear.app (section)"))
    }
}

@Suite("Exports")
struct ExportTests {
    let colours: [Save.Colour] = [
        .init(name: "Ink", hex: "#0a0a0a", role: "text"),
        .init(hex: "#5856D6", role: "accent"),
        .init(hex: "#FF2D55"),
        .init(name: "Ink", hex: "#111111"),
    ]

    @Test("CSS variables")
    func css() {
        #expect(ColourExporter.css(colours) == """
        :root {
          --ink: #0A0A0A;
          --accent: #5856D6;
          --colour-3: #FF2D55;
          --ink-2: #111111;
        }

        """)
    }

    @Test("Tailwind theme")
    func tailwind() {
        let js = ColourExporter.tailwind(colours, title: "Arc palette")
        #expect(js.hasPrefix("/** Arc palette. Exported by CreativeVault. */\nmodule.exports = {"))
        #expect(js.contains("        'accent': '#5856D6',"))
        #expect(js.hasSuffix("};\n"))
    }

    @Test("JSON tokens in the Design Tokens format")
    func jsonTokens() throws {
        let object = try Sample.jsonObject(Data(ColourExporter.jsonTokens(colours).utf8))
        let group = try #require(object["colour"] as? [String: [String: Any]])
        #expect(group["accent"]?["$type"] as? String == "color")
        #expect(group["accent"]?["$value"] as? String == "#5856D6")
        #expect(group["ink"]?["$description"] as? String == "text")
        #expect(group.count == 4)
    }

    @Test("Adobe swatches (.ase)")
    func ase() throws {
        let data = ColourExporter.ase([.init(name: "Red", hex: "#FF0000")])
        #expect(data.prefix(4) == Data("ASEF".utf8))
        #expect([UInt8](data[4..<12]) == [0, 1, 0, 0, 0, 0, 0, 1])
        #expect([UInt8](data[12..<14]) == [0, 1], "colour entry block")
        // Name "red" as UTF16 plus a null, "RGB ", 3 floats, colour type.
        let blockLength = Int(data[14]) << 24 | Int(data[15]) << 16 | Int(data[16]) << 8 | Int(data[17])
        #expect(blockLength == 2 + 4 * 2 + 4 + 12 + 2)
        #expect(data.count == 18 + blockLength)
        let rgb = data.range(of: Data("RGB ".utf8))
        #expect(rgb != nil)
        let red = data[rgb!.upperBound..<rgb!.upperBound + 4]
        #expect(Float32(bitPattern: UInt32(bigEndian: red.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })) == 1)
    }

    @Test("fonts as CSS")
    func fontsCSS() {
        let fonts: [Save.FontInfo] = [.init(family: "Geist", weights: [600], usage: "Headings"), .init(family: "Geist Mono", weights: [400])]
        let css = FontExporter.css(fonts: fonts, fontFiles: ["fonts/Geist-SemiBold.woff2", "fonts/GeistMono-400.ttf"])
        #expect(css.contains("""
        @font-face {
          font-family: "Geist";
          src: url("fonts/Geist-SemiBold.woff2") format("woff2");
          font-weight: 600;
          font-display: swap;
        }
        """))
        #expect(css.contains("font-family: \"Geist Mono\";\n  src: url(\"fonts/GeistMono-400.ttf\") format(\"truetype\");\n  font-weight: 400;"))
        #expect(css.contains(".font-geist-mono {\n  font-family: \"Geist Mono\", ui-monospace, monospace;\n}"))
        #expect(FontExporter.cssSnippet(fonts[0]) == "font-family: \"Geist\", system-ui, sans-serif;\nfont-weight: 600;")
    }
}

@Suite("Licence")
struct LicenceTests {
    @Test("20 free saves, then the trial ends and the next save is refused")
    func countsSaves() throws {
        let library = try TempLibrary(copyFixture: false)
        let licence = library.licence
        #expect(licence.status == .trial(used: 0, left: 20))
        for n in 1...19 {
            try licence.recordSave()
            #expect(licence.status == .trial(used: n, left: 20 - n))
        }
        try licence.recordSave()
        #expect(licence.status == .trialEnded)
        #expect(throws: LicenceError.trialEnded) { try licence.recordSave() }
        #expect(throws: LicenceError.trialEnded) { try licence.ensureCanSave() }
        #expect(licence.load().savesMade == 20)
    }

    @Test("a save counts only when it was written, and nothing is written after the trial")
    func performSave() throws {
        let licence = try TempLibrary(copyFixture: false).licence
        struct WriteFailed: Error {}
        #expect(throws: WriteFailed.self) { try licence.performSave { throw WriteFailed() } }
        #expect(licence.load().savesMade == 0)
        for _ in 0..<20 { try licence.performSave {} }
        var wrote = false
        #expect(throws: LicenceError.trialEnded) { try licence.performSave { wrote = true } }
        #expect(!wrote)
        #expect(licence.load().savesMade == 20)
    }

    @Test("saves racing for the last free slots never go over 20")
    func concurrentSaves() throws {
        let licence = try TempLibrary(copyFixture: false).licence
        for _ in 0..<15 { try licence.recordSave() }
        let lock = NSLock()
        var succeeded = 0
        DispatchQueue.concurrentPerform(iterations: 12) { _ in
            if (try? licence.performSave { Thread.sleep(forTimeInterval: 0.005) }) != nil {
                lock.lock(); succeeded += 1; lock.unlock()
            }
        }
        #expect(succeeded == 5)
        #expect(licence.load().savesMade == 20)
    }

    @Test("only an activation the Polar verifier accepts unlocks saving")
    func licensed() throws {
        let library = try TempLibrary(copyFixture: false)
        let licence = library.licence(verifier: PolarRecordVerifier(config: .test))
        for _ in 0..<20 { try licence.recordSave() }
        // A sandbox record never unlocks a production build.
        #expect(throws: LicenceError.invalidKey) {
            try licence.storeActivation(ActivationRecord.test(environment: .sandbox))
        }
        #expect(licence.status == .trialEnded)
        try licence.storeActivation(ActivationRecord.test())
        #expect(licence.status == .licensed)
        #expect(licence.status.freeSavesLeft == nil)
        try licence.recordSave()
        #expect(licence.load().activation?.activatedAt == Sample.date)

        // The same record means nothing without the Polar verifier (a build with no Polar settings).
        #expect(library.licence.status == .trialEnded)
        #expect(library.licence(verifier: PolarRecordVerifier(config: nil)).status == .trialEnded)
    }

    @Test("a licence key or a zero count in a plain file neither unlocks nor resets the trial")
    func plainFileCannotUnlock() throws {
        let library = try TempLibrary(copyFixture: false)
        for _ in 0..<20 { try library.licence.recordSave() }
        try Data(#"{"savesMade":0,"licenceKey":"x"}"#.utf8).write(to: library.support.appendingPathComponent("licence.json"))
        #expect(library.licence.status == .trialEnded)
        #expect(throws: LicenceError.trialEnded) { try library.licence.recordSave() }
    }

    @Test("the old licence.json count carries over, and deleting the file does not reset it")
    func legacyCountCarriesOver() throws {
        let library = try TempLibrary(copyFixture: false)
        let legacy = library.support.appendingPathComponent("licence.json")
        try Data(#"{"savesMade":12}"#.utf8).write(to: legacy)
        #expect(library.licence.status == .trial(used: 12, left: 8))
        try library.licence.recordSave()
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(library.licence.load().savesMade == 13)
    }

    @Test("a record that cannot be read is unreadable, never trial ended or a fresh trial")
    func damagedRecord() throws {
        let library = try TempLibrary(copyFixture: false)
        try Data("not json".utf8).write(to: library.support.appendingPathComponent("licence-test.json"))
        #expect(library.licence.status == .unreadable)
        #expect(!library.licence.status.canSave)
        #expect(library.licence.status.freeSavesLeft == nil)
        #expect(throws: LicenceError.self) { try library.licence.recordSave() }
    }

    /// Fails the first `failures` reads, then works.
    final class FlakyVault: LicenceVault, @unchecked Sendable {
        var failures: Int
        var stored: Data?
        init(failures: Int, stored: Data?) { self.failures = failures; self.stored = stored }
        func read() throws -> Data? {
            if failures > 0 { failures -= 1; throw LicenceError.storeUnavailable(errSecInteractionNotAllowed) }
            return stored
        }
        func write(_ data: Data) throws { stored = data }
    }

    @Test("a Keychain read that fails once is retried; failing twice shows unreadable")
    func retry() throws {
        let library = try TempLibrary(copyFixture: false)
        let lock = library.support.appendingPathComponent("licence.lock")
        let record = Data(#"{"savesMade":3}"#.utf8)
        #expect(LicenceStore(vault: FlakyVault(failures: 1, stored: record), lockURL: lock).status == .trial(used: 3, left: 17))
        #expect(LicenceStore(vault: FlakyVault(failures: 2, stored: record), lockURL: lock).status == .unreadable)
    }

    @Test("a bad counter never drops a valid licence")
    func badCounterKeepsLicence() throws {
        let library = try TempLibrary(copyFixture: false)
        let licence = library.licence(verifier: PolarRecordVerifier(config: .test))
        try licence.storeActivation(ActivationRecord.test())
        let url = library.support.appendingPathComponent("licence-test.json")
        var object = try Sample.jsonObject(Data(contentsOf: url))
        object["savesMade"] = "not a number"
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        #expect(licence.status == .licensed)
    }

    @Test("activation is not available until the build has Polar settings")
    func activation() async throws {
        let service = UnavailableLicenceService()
        await #expect(throws: PolarError.unavailable) { try await service.activate(key: "CV-0000-0000-0000", label: "Mac", machine: String(repeating: "a", count: 64), appVersion: "1.0.0") }
        await #expect(throws: PolarError.unavailable) { try await service.validate(key: "CV-0000-0000-0000", activationID: nil, machine: nil) }
        await #expect(throws: PolarError.unavailable) { try await service.deactivate(key: "CV-0000-0000-0000", activationID: ActivationRecord.testActivationID) }
        let library = try TempLibrary(copyFixture: false)
        let checker = LicenceChecker(store: library.licence, service: service, config: nil, machine: .test, appVersion: "1.0.0")
        await #expect(throws: LicenceActionError.invalidKey) { try await checker.activate(key: "short") }
        await #expect(throws: LicenceActionError.polar(.unavailable)) { try await checker.activate(key: "CV-0000-0000-0000") }
        #expect(library.licence.status == .trial(used: 0, left: 20))
    }

    @Test("ping leaves freeSavesLeft out once licensed")
    func pingWhenLicensed() throws {
        let library = try TempLibrary()
        let licence = library.licence(verifier: PolarRecordVerifier(config: .test))
        try licence.storeActivation(ActivationRecord.test())
        let host = NativeHost(environment: HostEnvironment(libraryURL: { library.root }, licence: licence, extensionStatusURL: library.support.appendingPathComponent("extension.json")))
        let reply = try Sample.jsonObject(host.handle(Sample.request(["type": "ping"])))
        #expect(reply["ok"] as? Bool == true)
        #expect(reply["freeSavesLeft"] == nil)
    }

    /// Writes to the real login Keychain under a test account, then removes it.
    /// Run with CREATIVEVAULT_KEYCHAIN_TESTS=1; skipped elsewhere (CI has no unlocked Keychain).
    @Test("the Keychain vault stores and reads the record", .enabled(if: ProcessInfo.processInfo.environment["CREATIVEVAULT_KEYCHAIN_TESTS"] == "1"))
    func keychainVault() throws {
        let vault = KeychainLicenceVault(account: "test-\(UUID().uuidString)", trustedPaths: [])
        defer { vault.delete() }
        #expect(try vault.read() == nil)
        try vault.write(Data("one".utf8))
        try vault.write(Data("two".utf8))
        #expect(try vault.read() == Data("two".utf8))
    }
}

@Suite("Builds")
struct BuildTests {
    /// The tests, like `make-app.sh`, build without CREATIVEVAULT_OWNER: the trial applies.
    @Test("a normal build is not the owner build, and the trial still ends")
    func notOwner() throws {
        #expect(!BuildInfo.isOwnerBuild)
        #expect(BuildInfo.edition == "standard build")
        let licence = try TempLibrary(copyFixture: false).licence
        for _ in 0..<20 { try licence.recordSave() }
        #expect(licence.status == .trialEnded)
    }

    /// `lipo -archs` lists architectures in no fixed order (CI printed "x86_64 arm64").
    @Test("the distribution check counts arm64 and x86_64 as universal in either order")
    func distributionArchCheck() throws {
        let script = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("scripts/check-distribution.sh")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path, "--self-test"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(process.terminationStatus == 0, "\(text)")
        #expect(text.contains("self test passed"))
    }
}

/// Security audit finding 3: the owner licence only applies on the owner's Mac.
@Suite("Owner binding")
struct OwnerBindingTests {
    @Test("the fingerprint matches what install-owner.sh computes with shasum")
    func fingerprint() {
        let expected = "2929e3c5a4f999f71e39c48b3788f83d6523e0fcea36f9223ee8d4a98d1e12f9"
        #expect(OwnerBinding.fingerprint(of: "ABC-123") == expected)
        #expect(OwnerBinding.fingerprint(of: "abc-123") == expected)
    }

    @Test("only the same Mac matches, and an empty fingerprint never does")
    func matching() throws {
        let uuid = try #require(OwnerBinding.platformUUID())
        let mine = OwnerBinding.fingerprint(of: uuid)
        #expect(OwnerBinding.matches(mine, uuid: uuid))
        #expect(!OwnerBinding.matches(mine, uuid: "00000000-0000-0000-0000-000000000000"))
        #expect(!OwnerBinding.matches("", uuid: uuid))
        #expect(!OwnerBinding.matches(mine, uuid: nil))
    }
}

@Suite("Copy for AI toast")
struct CopyForAISummaryTests {

    @Test("the toast says what was copied, in plain words")
    func summary() {
        var save = Save(id: "01SUMMARY000000000000000001", kind: .section, title: "Hero", source: .init(url: "https://linear.app", domain: "linear.app"), space: "inbox", createdAt: Date(),
                        colours: [.init(hex: "#111111"), .init(hex: "#222222"), .init(hex: "#333333"), .init(hex: "#444444")])
        let settings = CopyForAISettings()
        let input = CopyForAI.Input(save: save, html: "<section>Hi</section>", hasScreenshot: true)
        #expect(CopyForAI.summary(input, settings: settings, attached: true) == "Copied for AI: code, 4 colours and a screenshot")
        #expect(CopyForAI.summary(input, settings: settings, attached: false) == "Copied for AI: code and 4 colours")
        save.colours = [.init(hex: "#111111")]
        let image = CopyForAI.Input(save: save, hasImage: true)
        #expect(CopyForAI.summary(image, settings: settings, attached: true) == "Copied for AI: 1 colour and the image")
        var off = settings
        off.code = false
        off.fontsAndColours = false
        #expect(CopyForAI.summary(CopyForAI.Input(save: save, html: "<p></p>"), settings: off, attached: false) == "Copied for AI")
    }

}
