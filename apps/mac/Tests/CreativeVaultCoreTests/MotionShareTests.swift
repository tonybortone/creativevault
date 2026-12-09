import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import CreativeVaultCore

/// An animation shares its recording or its code, chosen at the moment of copying
/// (`MotionShare`, docs/spec.md section 5), and everything it shows fits its card and the
/// detail (`MotionTiming`, `CardArt.wholePlacement`, `MotionStage`).
@Suite("Animations: share the video or the code, and fit")
struct MotionShareTests {
    static let timing = Save.Motion(
        duration: 420,
        easing: "cubic-bezier(0.22, 1, 0.36, 1), ease-out",
        delay: "80ms, 0ms",
        properties: ["transform", "opacity"],
        trigger: "hover"
    )

    static func save(motion: Save.Motion? = MotionShareTests.timing) -> Save {
        var save = Sample.save(kind: .motion, title: "Northwind hero reveal", motion: motion)
        save.source = .init(url: "https://northwind.example.com/features", domain: "northwind.example.com")
        return save
    }

    static func item(_ files: Save.Files, motion: Save.Motion? = MotionShareTests.timing, kind: SaveKind = .motion) -> SavedItem {
        var made = Self.save(motion: motion)
        made.kind = kind
        made.files = files
        return SavedItem(save: made, folderURL: URL(fileURLWithPath: "/tmp/cv-motion-share"), spaceFolder: "motion")
    }

    static let html = "<div class=\"hero\">Plan your week</div>"
    static let css = ".hero { transition: transform 420ms ease-out; }"

    // MARK: The choice

    @Test("an animation offers the video first, then the code, only what it has")
    func options() {
        let both = Self.item(.init(preview: "preview.webp", html: "code/index.html", css: "code/styles.css", video: "motion.mp4"))
        #expect(MotionShare.options(for: both) == [.video, .code])
        #expect(MotionShare.preferred(for: both) == .video)

        let videoOnly = Self.item(.init(video: "motion.mp4"), motion: nil)
        #expect(MotionShare.options(for: videoOnly) == [.video])

        // CSS alone, or only the timing, is still code to share.
        let cssOnly = Self.item(.init(preview: "preview.png", css: "code/styles.css"), motion: nil)
        #expect(MotionShare.options(for: cssOnly) == [.code])
        #expect(MotionShare.preferred(for: cssOnly) == .code)
        let timingOnly = Self.item(.init(preview: "preview.png"))
        #expect(MotionShare.options(for: timingOnly) == [.code])

        // Neither: Copy for AI copies the link, as before.
        let nothing = Self.item(.init(preview: "preview.png"), motion: Save.Motion())
        #expect(MotionShare.options(for: nothing).isEmpty)
        #expect(MotionShare.preferred(for: nothing) == .video)

        // Other kinds never get the choice.
        let section = Self.item(.init(html: "code/index.html", video: "motion.mp4"), kind: .section)
        #expect(MotionShare.options(for: section).isEmpty)
    }

    @Test("the buttons and menu items say what they copy")
    func titles() {
        #expect(MotionShare.video.buttonTitle == "Copy video")
        #expect(MotionShare.code.buttonTitle == "Copy code")
        #expect(MotionShare.video.menuTitle == "Copy Video")
        #expect(MotionShare.code.menuTitle == "Copy Code")
        #expect(MotionShare.video.icon == .play)
        #expect(MotionShare.code.icon == .code)
        for share in MotionShare.allCases { #expect(!share.help.contains("\u{2014}") && !share.help.contains("\u{2013}")) }
    }

    // MARK: The code

    @Test("the code pastes the HTML, CSS and timing as Markdown, with a frame as the screenshot")
    func codeMarkdown() {
        let input = CopyForAI.Input(save: Self.save(), html: Self.html, css: Self.css, hasScreenshot: true, motionShare: .code)
        let expected = """
        ## Northwind hero reveal (animation)
        Source: https://northwind.example.com/features
        Motion: 420 ms, cubic-bezier(0.22, 1, 0.36, 1), ease-out, delay 80ms, 0ms, on hover, animates transform, opacity
        ```html
        \(Self.html)
        ```
        ```css
        \(Self.css)
        ```
        Screenshot: attached
        """
        #expect(CopyForAI.build(input, settings: CopyForAISettings()) == expected)
        #expect(CopyForAI.summary(input, settings: CopyForAISettings(), attached: true) == "Copied for AI: the code, its timing and a screenshot")
    }

    @Test("the code was asked for, so it comes whatever the Code setting; the source and screenshot follow theirs")
    func codeSettings() {
        let input = CopyForAI.Input(save: Self.save(), html: Self.html, css: nil, hasScreenshot: true, motionShare: .code)
        let off = CopyForAISettings(code: false, screenshot: false, fontsAndColours: false, motion: false, sourceLink: false)
        let text = CopyForAI.build(input, settings: off)
        #expect(text.contains(Self.html))
        #expect(text.contains("Motion: 420 ms"))
        #expect(!text.contains("Source:"))
        #expect(!text.contains("Screenshot"))
        #expect(CopyForAI.summary(input, settings: off, attached: false) == "Copied for AI: the code and its timing")
        // Only the timing.
        let timing = CopyForAI.Input(save: Self.save(), motionShare: .code)
        #expect(CopyForAI.summary(timing, settings: .init(), attached: false) == "Copied for AI: its timing")
    }

    @Test("the code as JSON: the timing, the code and no video")
    func codeJSON() throws {
        var settings = CopyForAISettings()
        settings.format = .json
        let input = CopyForAI.Input(save: Self.save(), html: Self.html, css: Self.css, hasScreenshot: true, motionShare: .code)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(CopyForAI.build(input, settings: settings).utf8)) as? [String: Any])
        #expect(object["kind"] as? String == "motion")
        #expect(object["source"] as? String == "https://northwind.example.com/features")
        #expect(object["video"] == nil)
        let code = try #require(object["code"] as? [String: String])
        #expect(code == ["html": Self.html, "css": Self.css])
        let motion = try #require(object["motion"] as? [String: Any])
        #expect(motion["durationMs"] as? Double == 420)
        #expect(motion["trigger"] as? String == "hover")
        #expect(motion["properties"] as? [String] == ["transform", "opacity"])
        #expect(object["screenshot"] as? String == "attached")
    }

    @Test("the video stays as it was: the file and the link, no code")
    func videoUnchanged() {
        let input = CopyForAI.Input(save: Self.save(), html: Self.html, css: Self.css, hasVideo: true)
        #expect(input.motionShare == .video)
        #expect(CopyForAI.build(input, settings: CopyForAISettings()) == "https://northwind.example.com/features")
        #expect(CopyForAI.summary(input, settings: CopyForAISettings(), attached: true) == "Copied for AI: the video and its link")
    }

    // MARK: The clipboard

    @Test("one clipboard item: the video file for the video, the text and a frame for the code")
    func clipboard() throws {
        let video = URL(fileURLWithPath: "/tmp/Northwind hero reveal.mp4")
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let settings = CopyForAISettings()

        let shared = CopyForAI.clipboard(CopyForAI.Input(save: Self.save(), motionShare: .video), settings: settings, png: png, video: video)
        #expect(shared.entry.file == video)
        #expect(shared.entry.png == nil)
        #expect(shared.entry.text == "https://northwind.example.com/features")

        let codeInput = CopyForAI.Input(save: Self.save(), html: Self.html, css: Self.css, motionShare: .code)
        let code = CopyForAI.clipboard(codeInput, settings: settings, png: png, video: video)
        #expect(code.entry.file == nil, "the code never carries the video")
        #expect(code.entry.png == png)
        #expect(code.entry.text?.contains("```html") == true)
        #expect(code.entry.text?.hasSuffix("Screenshot: attached") == true)
        #expect(code.summary == "Copied for AI: the code, its timing and a screenshot")
        #expect(code.entry.types == [.string, .png])

        // No picture could be read: the text claims none.
        let bare = CopyForAI.clipboard(codeInput, settings: settings, png: nil, video: video)
        #expect(bare.entry.png == nil)
        #expect(bare.entry.text?.contains("Screenshot") == false)
        #expect(bare.summary == "Copied for AI: the code and its timing")

        let pasteboard = NSPasteboard(name: .init("cv-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        code.entry.write(to: pasteboard)
        #expect(pasteboard.pasteboardItems?.count == 1)
        #expect(pasteboard.string(forType: .string)?.contains(Self.css) == true)
    }

    @Test("Copy code waits for the code and picture, Copy video for the video")
    func files() {
        let folder = URL(fileURLWithPath: "/tmp/cv-motion-share")
        let item = Self.item(.init(preview: "preview.webp", html: "code/index.html", css: "code/styles.css", video: "motion.mp4"))
        #expect(CopyForAI.files(for: item, settings: .init()) == [folder.appendingPathComponent("motion.mp4")])
        #expect(CopyForAI.files(for: item, settings: .init(), share: .code) == [
            folder.appendingPathComponent("code/index.html"),
            folder.appendingPathComponent("code/styles.css"),
            folder.appendingPathComponent("preview.webp"),
        ])
        let noPicture = CopyForAISettings(code: true, screenshot: false, fontsAndColours: true, motion: true, sourceLink: true)
        #expect(CopyForAI.files(for: item, settings: noPicture, share: .code).count == 2)
    }

    // MARK: Timing in the inspector

    @Test("timing lists split at the commas outside brackets")
    func items() {
        #expect(MotionTiming.items("cubic-bezier(0.22, 1, 0.36, 1), ease-out") == ["cubic-bezier(0.22, 1, 0.36, 1)", "ease-out"])
        #expect(MotionTiming.items(" 80ms ,0ms, ") == ["80ms", "0ms"])
        #expect(MotionTiming.items("steps(4, end)") == ["steps(4, end)"])
        #expect(MotionTiming.items("") == [])
    }

    @Test("a short value sits beside its label, a long list goes under it, one item per line")
    func rows() {
        let rows = MotionTiming.rows(Self.timing)
        #expect(rows.map(\.label) == ["Duration", "Easing", "Delay", "Trigger", "Properties"])
        let byLabel = Dictionary(uniqueKeysWithValues: rows.map { ($0.label, $0) })
        #expect(byLabel["Duration"]?.values == ["420 ms"])
        #expect(byLabel["Duration"]?.isInline == true)
        #expect(byLabel["Delay"]?.inlineText == "80ms, 0ms")
        #expect(byLabel["Delay"]?.isInline == true)
        #expect(byLabel["Easing"]?.values == ["cubic-bezier(0.22, 1, 0.36, 1)", "ease-out"])
        #expect(byLabel["Easing"]?.isInline == false)
        #expect(byLabel["Properties"]?.isInline == false)
        #expect(MotionTiming.rows(nil).isEmpty)
        #expect(MotionTiming.rows(Save.Motion(duration: 12.5)).first?.values == ["12.5 ms"])
    }

    // MARK: Fit

    @Test("on a card, a recording sits whole: tall, square, wide or tiny, never past the edges")
    func cardFit() {
        let area = CGSize(width: 320, height: 200)
        for natural in [CGSize(width: 210, height: 450), CGSize(width: 160, height: 160), CGSize(width: 900, height: 140), CGSize(width: 640, height: 360)] {
            let place = CardArt.wholePlacement(natural: natural, in: area)
            #expect(!place.cutByBottom)
            #expect(place.frame.minX >= 0 && place.frame.maxX <= area.width, "\(natural)")
            #expect(place.frame.minY >= CardArt.topInset - 1 && place.frame.maxY <= area.height - CardArt.topInset + 1, "\(natural)")
            #expect(abs(place.frame.width / place.frame.height - natural.width / natural.height) < 0.05, "keeps its shape: \(natural)")
            #expect(abs(place.frame.midX - area.width / 2) <= 1 && abs(place.frame.midY - area.height / 2) <= 1)
        }
        // A tiny recording never grows past one video pixel per point.
        let tiny = CardArt.wholePlacement(natural: CGSize(width: 40, height: 20), in: area)
        #expect(tiny.frame.size == CGSize(width: 80, height: 40))
        #expect(CardArt.wholePlacement(natural: .zero, in: area).frame == .zero)
    }

    @Test("in the detail, a recording keeps its shape inside whatever room the stage has")
    func stageFit() {
        for stage in [CGSize(width: 440, height: 160), CGSize(width: 640, height: 360), CGSize(width: 1200, height: 800)] {
            for pixels in [CGSize(width: 420, height: 900), CGSize(width: 1800, height: 280), CGSize(width: 1280, height: 720)] {
                let size = MotionStage.videoSize(pixels: pixels, in: stage)
                let inset = MotionStage.inset(for: stage)
                #expect(size.width <= stage.width - 2 * inset + 0.5 && size.height <= stage.height - 2 * inset + 0.5, "\(pixels) in \(stage)")
                #expect(size.width <= pixels.width && size.height <= pixels.height, "never past its own pixels")
                #expect(abs(size.width / size.height - pixels.width / pixels.height) < 0.05, "keeps its shape")
            }
        }
        #expect(MotionStage.inset(for: CGSize(width: 1200, height: 800)) == MotionStage.inset)
        #expect(MotionStage.inset(for: CGSize(width: 300, height: 160)) == MotionStage.minInset)
        #expect(MotionStage.expectedPixels(box: Save.Box(width: 518, height: 283)) == CGSize(width: 1036, height: 566))
        #expect(MotionStage.expectedPixels(box: nil) == CGSize(width: 1600, height: 1000))
    }
}
