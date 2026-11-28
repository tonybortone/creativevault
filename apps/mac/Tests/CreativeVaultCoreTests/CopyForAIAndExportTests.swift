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

    @Test("an animation gives its link, never its recipe or code; fences survive backticks")
    func motionAndFences() {
        let motion = Sample.save(kind: .motion, title: "Card lift", motion: .init(duration: 300, easing: "cubic-bezier(0.2, 0.8, 0.2, 1)", delay: "0ms", properties: ["transform", "box-shadow"], trigger: "hover"))
        #expect(CopyForAI.markdown(.init(save: motion, html: "<p>```</p>", hasScreenshot: true, hasVideo: true), settings: .init()) == "https://linear.app")
        let text = CopyForAI.markdown(.init(save: save, html: "<p>```</p>"), settings: .init())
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

@Suite("Builds")
struct BuildTests {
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
