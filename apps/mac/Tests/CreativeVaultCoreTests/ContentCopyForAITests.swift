import AppKit
import Foundation
import Testing
@testable import CreativeVaultCore

/// Copy for AI by what a save is: code for saves with code inside, the video and its link for
/// an animation, the content itself for links, posts, videos and images
/// (`schema/fixtures/copy-for-ai-kinds.json`, docs/spec.md section 5).
@Suite("Copy for AI by kind")
struct ContentCopyForAITests {
    struct Case: Decodable {
        var name: String
        var save: Save
        var html: String?
        var css: String?
        var attached: Bool
        var markdown: String
        var json: JSONValue
        var summary: String
    }

    static func input(_ c: Case) -> CopyForAI.Input {
        let kind = c.save.kind
        return CopyForAI.Input(
            save: c.save,
            html: c.html,
            css: c.css,
            hasScreenshot: c.attached && kind != .image && kind != .motion,
            hasImage: c.attached && kind == .image,
            hasVideo: c.attached && kind == .motion
        )
    }

    @Test("copy-for-ai-kinds.json in Markdown, JSON and the toast")
    func fixture() throws {
        let cases = try SharedFixtureTests.cases("copy-for-ai-kinds.json", as: Case.self)
        var json = CopyForAISettings()
        json.format = .json
        for c in cases {
            let input = Self.input(c)
            #expect(CopyForAI.build(input, settings: CopyForAISettings()) + "\n" == c.markdown, "\(c.name)")
            let made = try JSONDecoder().decode(JSONValue.self, from: Data(CopyForAI.build(input, settings: json).utf8))
            #expect(made == c.json, "\(c.name)")
            #expect(CopyForAI.summary(input, settings: CopyForAISettings(), attached: c.attached) == c.summary, "\(c.name)")
        }
    }

    @Test("an animation never carries code, fonts, colours, its recipe or a heading, whatever the settings")
    func motionHasNoCode() throws {
        let c = try #require(try SharedFixtureTests.cases("copy-for-ai-kinds.json", as: Case.self).first { $0.save.kind == .motion })
        for format in CopyForAISettings.Format.allCases {
            let settings = CopyForAISettings(code: true, screenshot: true, fontsAndColours: true, motion: true, sourceLink: true, format: format)
            let text = CopyForAI.build(Self.input(c), settings: settings)
            for word in ["videoPlayer", "r-1oszu61", "Chirp", "#0F1419", "ease-out", "##", "Screenshot", "The easing"] {
                #expect(!text.contains(word), "\(format): \(word)")
            }
        }
        // Even with the Source link setting off, the link is what an animation is.
        let off = CopyForAISettings(code: false, screenshot: false, fontsAndColours: false, motion: false, sourceLink: false)
        #expect(CopyForAI.build(Self.input(c), settings: off) == c.save.source.url)
    }

    @Test("an animation from a file on this Mac has no link to copy, only its video")
    func motionWithoutLink() {
        var save = Sample.save(kind: .motion, title: "Screen recording")
        save.source = .init(url: "file:Screen recording.mov", domain: "This Mac")
        let input = CopyForAI.Input(save: save, hasVideo: true)
        #expect(CopyForAI.markdown(input, settings: .init()) == "")
        #expect(CopyForAI.summary(input, settings: .init(), attached: true) == "Copied for AI: the video")
        // Neither a video nor a link: nothing goes on the clipboard (the app says so instead).
        #expect(CopyForAI.clipboard(CopyForAI.Input(save: save), settings: .init(), png: nil, video: nil).entry.isEmpty)
        #expect(!CopyForAI.clipboard(input, settings: .init(), png: nil, video: URL(fileURLWithPath: "/tmp/a.mov")).entry.isEmpty)
    }

    @Test("links, posts and images without a picture, or with the link setting off")
    func contentWithoutPicture() {
        var post = Sample.save(kind: .post, title: "Northwind on X")
        post.source = .init(url: "https://x.com/northwindhq/status/1", domain: "x.com")
        #expect(CopyForAI.summary(CopyForAI.Input(save: post), settings: .init(), attached: false) == "Copied for AI: the link")
        // A link save is its link: the Source link setting is about code saves.
        let off = CopyForAISettings(code: false, screenshot: false, fontsAndColours: false, motion: false, sourceLink: false)
        #expect(CopyForAI.markdown(CopyForAI.Input(save: post), settings: off) == "Northwind on X\nhttps://x.com/northwindhq/status/1")

        var image = Sample.save(kind: .image, title: "Pasted image")
        image.source = .init(url: "file:clipboard", domain: "This Mac")
        #expect(CopyForAI.markdown(CopyForAI.Input(save: image, hasImage: true), settings: .init()) == "Pasted image")
        #expect(CopyForAI.summary(CopyForAI.Input(save: image, hasImage: true), settings: .init(), attached: true) == "Copied for AI: the image")
        #expect(CopyForAI.summary(CopyForAI.Input(save: image), settings: .init(), attached: false) == "Copied for AI: the title")
    }

    // MARK: What the app attaches

    @Test("the picture or video each kind attaches, and the settings that decide it")
    func attachments() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cv-attach-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        func item(_ kind: SaveKind, files: Save.Files) -> SavedItem {
            var save = Sample.save(kind: kind)
            save.files = files
            return SavedItem(save: save, folderURL: folder, spaceFolder: "inspiration")
        }
        let on = CopyForAISettings()
        let off = CopyForAISettings(code: true, screenshot: false, fontsAndColours: true, motion: true, sourceLink: true)
        let motion = item(.motion, files: .init(preview: "preview.webp", screenshot: "screenshot.png", html: "code/index.html", video: "motion.mp4"))
        #expect(CopyForAI.attachment(for: motion, settings: on) == .video)
        #expect(CopyForAI.attachment(for: motion, settings: off) == .video)
        #expect(CopyForAI.attachment(for: item(.motion, files: .init(preview: "preview.webp")), settings: on) == CopyForAI.Input.Attachment.none)
        let post = item(.post, files: .init(preview: "preview.webp"))
        #expect(CopyForAI.attachment(for: post, settings: on) == .screenshot)
        #expect(CopyForAI.attachment(for: post, settings: off) == CopyForAI.Input.Attachment.none)
        // An image save's image is the content: always attached.
        let image = item(.image, files: .init(preview: "preview.webp", image: "image.jpg"))
        #expect(CopyForAI.attachment(for: image, settings: off) == .image)
        #expect(CopyForAI.attachment(for: item(.section, files: .init(preview: "preview.webp")), settings: on) == nil)
        // What Copy for AI waits for when a library is still downloading.
        #expect(CopyForAI.files(for: motion, settings: on) == [folder.appendingPathComponent("motion.mp4")])
        #expect(CopyForAI.files(for: post, settings: off) == [])
        #expect(CopyForAI.files(for: image, settings: off) == [folder.appendingPathComponent("image.jpg")])
    }

    // MARK: The clipboard

    @Test("an animation is one item: the video file and its link")
    func motionClipboard() throws {
        let c = try #require(try SharedFixtureTests.cases("copy-for-ai-kinds.json", as: Case.self).first { $0.save.kind == .motion })
        let video = URL(fileURLWithPath: "/private/tmp/cv/Mara Pod marked dev.mp4")
        let made = CopyForAI.clipboard(Self.input(c), settings: .init(), png: Sample.png, video: video)
        #expect(made.entry.types == [.fileURL, .string])
        #expect(made.entry.file == video)
        #expect(made.entry.text == "https://x.com/marapod/status/1861234567890")
        #expect(made.entry.png == nil, "the video alone, never a picture of it")
        #expect(made.summary == "Copied for AI: the video and its link")

        let pasteboard = NSPasteboard(name: .init("cv-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        made.entry.write(to: pasteboard)
        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.count == 1)
        let first = try #require(items.first)
        #expect(first.types == [.fileURL, .string])
        #expect(first.string(forType: .fileURL) == video.absoluteString)
        #expect(first.string(forType: .string) == "https://x.com/marapod/status/1861234567890")
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        #expect(urls == [video])
    }

    @Test("an animation whose video could not be read copies the link and says so")
    func motionClipboardWithoutVideo() throws {
        let c = try #require(try SharedFixtureTests.cases("copy-for-ai-kinds.json", as: Case.self).first { $0.save.kind == .motion })
        let made = CopyForAI.clipboard(Self.input(c), settings: .init(), png: nil, video: nil)
        #expect(made.entry.types == [.string])
        #expect(made.summary == "Copied for AI: the link. This animation has no video file")
        var json = CopyForAISettings()
        json.format = .json
        let object = try Sample.jsonObject(Data(CopyForAI.clipboard(Self.input(c), settings: json, png: nil, video: nil).entry.text!.utf8))
        #expect(object["video"] == nil)
    }

    @Test("a post is one item: the title and link as text, and its picture as PNG")
    func postClipboard() throws {
        let c = try #require(try SharedFixtureTests.cases("copy-for-ai-kinds.json", as: Case.self).first { $0.save.kind == .post })
        let made = CopyForAI.clipboard(Self.input(c), settings: .init(), png: Sample.png, video: nil)
        #expect(made.entry.types == [.string, .png])
        #expect(made.summary == "Copied for AI: the link and its picture")
        let pasteboard = NSPasteboard(name: .init("cv-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        made.entry.write(to: pasteboard)
        let first = try #require(pasteboard.pasteboardItems?.first)
        #expect(first.string(forType: .string) == "Northwind on X\nhttps://x.com/northwindhq/status/1861111111111\nNote: Ask how the cards are timed")
        #expect(first.data(forType: .png) == Sample.png)
        #expect(pasteboard.pasteboardItems?.count == 1)

        // No picture after all: the text alone, and the toast stays true.
        let bare = CopyForAI.clipboard(Self.input(c), settings: .init(), png: nil, video: nil)
        #expect(bare.entry.types == [.string])
        #expect(bare.summary == "Copied for AI: the link")
    }

    @Test("a section keeps its code and screenshot on one item")
    func sectionClipboard() throws {
        let c = try #require(try SharedFixtureTests.cases("copy-for-ai-kinds.json", as: Case.self).first { $0.save.kind == .section })
        let made = CopyForAI.clipboard(Self.input(c), settings: .init(), png: Sample.png, video: nil)
        #expect(made.entry.types == [.string, .png])
        #expect(made.entry.text?.contains("```html") == true)
        #expect(made.summary == "Copied for AI: code, 2 colours, 1 font and a screenshot")
        let noPicture = CopyForAI.clipboard(Self.input(c), settings: .init(), png: nil, video: nil)
        #expect(noPicture.entry.text?.contains("Screenshot") == false, "never claims a screenshot that did not go")
    }

    // MARK: The video copy

    @Test("the video is pasted as a copy named after the save, outside the library")
    func pasteCacheNamesTheCopy() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cv-paste-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("Library/spaces/inspiration/2026-11-28-play-01M8GW7KTN2A88SGPJ52DW7X9K")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        let video = library.appendingPathComponent("motion.mp4")
        try Data(repeating: 7, count: 4096).write(to: video)
        let cache = PasteCache(support: root.appendingPathComponent("Support"))

        let copy = try cache.copy(of: video, id: "01M8GW7KTN2A88SGPJ52DW7X9K", title: "Mara Pod · marked.dev")
        #expect(copy.lastPathComponent == "Mara Pod marked dev.mp4")
        #expect(copy.path.hasPrefix(root.appendingPathComponent("Support/Clipboard").path))
        #expect(try Data(contentsOf: copy) == Data(repeating: 7, count: 4096))
        // A .webm stays a .webm, and a title with nothing safe in it still names the file.
        #expect(PasteCache.fileName("../:/", extension: "webm") == "Animation.webm")
        #expect(PasteCache.fileName("Play", extension: "mp4") == "Play.mp4")
        #expect(PasteCache.fileName(String(repeating: "a", count: 300), extension: "mp4").count <= 104)
    }

    @Test("the same video is reused, a changed one copied again, and old copies are removed")
    func pasteCacheReusesAndCleans() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cv-paste-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let video = root.appendingPathComponent("motion.mp4")
        try Data(repeating: 1, count: 1000).write(to: video)
        let cache = PasteCache(support: root.appendingPathComponent("Support"))

        let first = try cache.copy(of: video, id: "A", title: "Play")
        let number = try FileManager.default.attributesOfItem(atPath: first.path)[.systemFileNumber] as? Int
        let again = try cache.copy(of: video, id: "A", title: "Play")
        #expect(again == first)
        #expect(try FileManager.default.attributesOfItem(atPath: again.path)[.systemFileNumber] as? Int == number, "reused, not copied again")

        // A new title renames the copy; the old name goes.
        let renamed = try cache.copy(of: video, id: "A", title: "Pause")
        #expect(renamed.lastPathComponent == "Pause.mp4")
        #expect(!FileManager.default.fileExists(atPath: first.path))

        // The video changed: copied again.
        try Data(repeating: 2, count: 2000).write(to: video)
        let changed = try cache.copy(of: video, id: "A", title: "Pause")
        #expect(try Data(contentsOf: changed) == Data(repeating: 2, count: 2000))

        // Never more than a few copies, the newest kept.
        for id in ["B", "C", "D", "E"] { _ = try cache.copy(of: video, id: id, title: id) }
        let folders = try FileManager.default.contentsOfDirectory(atPath: cache.folder.path).sorted()
        #expect(folders.count == PasteCache.keep)
        #expect(folders == ["C", "D", "E"])
    }
}
