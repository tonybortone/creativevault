import Foundation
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

    @Test("an activated key unlocks saving")
    func licensed() throws {
        let licence = try TempLibrary(copyFixture: false).licence
        for _ in 0..<20 { try licence.recordSave() }
        try licence.storeActivatedKey("CV-TEST-KEY-0001", at: Sample.date)
        #expect(licence.status == .licensed)
        try licence.recordSave()
        #expect(licence.load().activatedAt == Sample.date)
    }

    @Test("activation is not available until payments open")
    func activation() async {
        await #expect(throws: LicenceError.invalidKey) { try await UnavailableLicenceActivator().activate(key: "short") }
        await #expect(throws: LicenceError.activationUnavailable) { try await UnavailableLicenceActivator().activate(key: "CV-0000-0000-0000") }
    }

    @Test("a damaged licence file starts a fresh count instead of crashing")
    func damagedFile() throws {
        let library = try TempLibrary(copyFixture: false)
        try Data("not json".utf8).write(to: library.support.appendingPathComponent("licence.json"))
        #expect(library.licence.status == .trial(used: 0, left: 20))
    }
}
