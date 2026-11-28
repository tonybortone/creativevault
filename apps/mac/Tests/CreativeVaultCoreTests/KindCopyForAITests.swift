import Foundation
import Testing
@testable import CreativeVaultCore

/// Copy for AI for prompts, skills, code and boards (`save-kinds.md` 5.2), as core writes it.
@Suite("Copy for AI and the new kinds")
struct KindCopyForAITests {
    let settings = CopyForAISettings()
    let library: TempLibrary
    let items: [String: SavedItem]

    init() throws {
        library = try TempLibrary(fixture: TempLibrary.kindsFixture)
        items = Dictionary(uniqueKeysWithValues: library.store().load().items.map { ($0.title, $0) })
    }

    func input(_ title: String, attachment: CopyForAI.Input.Attachment = .contactSheet, text: String? = nil) throws -> CopyForAI.Input {
        let item = try #require(items[title])
        return CopyForAI.Input(save: item.save, text: text ?? library.store().readSaveText(item), attachment: attachment)
    }

    @Test("a prompt: tool, source, settings, variables, the text, results and note")
    func prompt() throws {
        let markdown = CopyForAI.markdown(try input("Neon fox portrait"), settings: settings)
        #expect(markdown == """
        ## Neon fox portrait (prompt)
        Tool: Midjourney
        Source: https://www.midjourney.com/jobs/7c1e
        Settings:
        - aspect ratio: 16:9
        - seed: 1234
        Variables: subject
        ```text
        a {subject} portrait in neon, rim light, lantern glow --ar 16:9 --v 7
        ```
        Results: 2 images, attached as one sheet
        Note: For the March campaign
        """)
        let unattached = CopyForAI.markdown(try input("Neon fox portrait", attachment: .none), settings: settings)
        #expect(unattached.contains("Results: 2 images\n"))
        var noScreenshot = settings
        noScreenshot.screenshot = false
        #expect(CopyForAI.markdown(try input("Neon fox portrait"), settings: noScreenshot).contains("Results: 2 images\n"))
    }

    @Test("a skill: (skill), a Description line and a Markdown fence")
    func skill() throws {
        let lines = CopyForAI.markdown(try input("brand-voice", attachment: .none), settings: settings).components(separatedBy: "\n")
        #expect(Array(lines.prefix(3)) == ["## brand-voice (skill)", "Tool: Claude", "Description: Writes copy in the brand voice: warm, plain and short."])
        #expect(lines.contains("```markdown"))
        #expect(lines.contains("name: brand-voice"), "a skill copies its whole file")
    }

    @Test("code: language, file name and a fence in the language, whatever the Code setting")
    func code() throws {
        var noCode = settings
        noCode.code = false
        let markdown = CopyForAI.markdown(try input("useDebounce", attachment: .none), settings: noCode)
        let lines = markdown.components(separatedBy: "\n")
        #expect(Array(lines.prefix(5)) == [
            "## useDebounce (code)", "Source: https://github.com/acme/hooks/blob/main/src/useDebounce.ts#L1-L9",
            "Language: TypeScript", "File: useDebounce.ts", "```typescript",
        ])
        #expect(lines.last == "```")
    }

    @Test("a board: numbered captions with their sites, and the line for more than 12")
    func board() throws {
        let markdown = CopyForAI.markdown(try input("Mira character sheet"), settings: settings)
        #expect(markdown == """
        ## Mira character sheet (board)
        Images: 3, attached as one sheet numbered 1 to 3
        1. Front view (artstation.com)
        2. Side view
        3. Picture from pinterest.com
        Note: Mira, 24. Always the yellow scarf.
        """)
        var save = try #require(items["Mira character sheet"]).save
        save.board?.items = (1...20).map { .init(file: "board/\($0).png") }
        let twenty = CopyForAI.markdown(.init(save: save, attachment: .contactSheet), settings: settings).components(separatedBy: "\n")
        #expect(twenty[1] == "Images: 20, the first 12 attached as one sheet numbered 1 to 12, 8 more not attached")
        #expect(twenty.contains("20. Picture"))
        #expect(!twenty.contains { $0.hasPrefix("Source:") })
        #expect(CopyForAI.summary(.init(save: save), settings: settings, attached: true) == "Copied for AI: 12 of 20 images on one sheet")
    }

    @Test("secrets are masked in the text, never in the file")
    func secrets() throws {
        let key = "sk-test-not-a-real-key-0000000000"
        let markdown = CopyForAI.markdown(try input("Neon fox portrait", text: "a fox \(key)"), settings: settings)
        #expect(markdown.contains("a fox [secret removed]"))
        #expect(!markdown.contains(key))
        let json = CopyForAI.json(try input("useDebounce", text: "const k = '\(key)'"), settings: settings)
        #expect(!json.contains(key))
    }

    @Test("the summary toasts")
    func summaries() throws {
        #expect(CopyForAI.summary(try input("Neon fox portrait"), settings: settings, attached: true) == "Copied for AI: the prompt and 2 results")
        #expect(CopyForAI.summary(try input("Neon fox portrait"), settings: settings, attached: false) == "Copied for AI: the prompt")
        #expect(CopyForAI.summary(try input("brand-voice"), settings: settings, attached: false) == "Copied for AI: the skill")
        #expect(CopyForAI.summary(try input("useDebounce"), settings: settings, attached: false) == "Copied for AI: the code")
        #expect(CopyForAI.summary(try input("Mira character sheet"), settings: settings, attached: true) == "Copied for AI: 3 images on one sheet")
    }

    @Test("JSON for the three kinds")
    func json() throws {
        func object(_ input: CopyForAI.Input) throws -> [String: Any] {
            try Sample.jsonObject(Data(CopyForAI.json(input, settings: settings).utf8))
        }
        let prompt = try object(input("Neon fox portrait"))
        #expect(prompt["kind"] as? String == "prompt")
        #expect(prompt["tool"] as? String == "Midjourney")
        let body = try #require(prompt["prompt"] as? [String: Any])
        #expect(body["format"] as? String == "text")
        #expect(body["variables"] as? [String] == ["subject"])
        #expect((body["settings"] as? [[String: String]])?.first == ["key": "aspect ratio", "value": "16:9"])
        #expect((prompt["results"] as? [String: Any])?["count"] as? Int == 2)
        #expect(prompt["note"] as? String == "For the March campaign")

        let code = try #require(try object(input("useDebounce"))["code"] as? [String: Any])
        #expect(code["language"] as? String == "typescript")
        #expect(code["fileName"] as? String == "useDebounce.ts")
        #expect((code["text"] as? String)?.hasPrefix("export function useDebounce") == true)

        let board = try object(input("Mira character sheet"))
        let images = try #require(board["images"] as? [[String: Any]])
        #expect(images.count == 3)
        #expect(images.first?["caption"] as? String == "Front view")
        #expect(images.first?["number"] as? Int == 1)
        #expect(board["attached"] as? Bool == true)
        #expect(board["source"] == nil)

        let skill = try object(input("brand-voice"))
        #expect(skill["kind"] as? String == "skill")
        #expect(skill["tool"] as? String == "Claude")
        let skillBody = try #require(skill["prompt"] as? [String: Any])
        #expect(skillBody["format"] as? String == "markdown")
        #expect(skillBody["description"] as? String == "Writes copy in the brand voice: warm, plain and short.")

        // A code save changed from a skill keeps the skill's fields, but it is code.
        var changed = try #require(items["brand-voice"]).save
        changed.kind = .code
        changed.code = .init(language: "markdown")
        #expect(try object(.init(save: changed, text: "# Voice"))["kind"] as? String == "code")
    }

    @Test("a board names its website only while every picture comes from it")
    func boardWebsite() throws {
        var save = try #require(items["Mira character sheet"]).save
        save.source = .init(url: "https://www.artstation.com/artwork/abc", domain: "artstation.com")
        save.board?.items = (1...2).map { .init(file: "board/\($0).png", sourceURL: "https://www.artstation.com/artwork/\($0)") }
        #expect(CopyForAI.markdown(.init(save: save), settings: settings).contains("Source: https://www.artstation.com/artwork/abc"))
        #expect(try Sample.jsonObject(Data(CopyForAI.json(.init(save: save), settings: settings).utf8))["source"] as? String == "https://www.artstation.com/artwork/abc")

        save.board?.items.append(.init(file: "board/3.png", sourceURL: "https://www.pinterest.com/pin/1"))
        #expect(!CopyForAI.markdown(.init(save: save), settings: settings).contains("Source:"), "a picture from another site")
        #expect(try Sample.jsonObject(Data(CopyForAI.json(.init(save: save), settings: settings).utf8))["source"] == nil)
    }

    @Test("a result this release cannot show is never counted as an image")
    func resultsThatAreNotPictures() throws {
        var save = try #require(items["Neon fox portrait"]).save
        save.files?.results = ["results/1.mp4"]
        save.files?.preview = nil
        #expect(!CopyForAI.markdown(.init(save: save, text: "a fox"), settings: settings).contains("Results:"))
    }

    @Test("a pasted or imported save names no source; a page opened from a file keeps its address")
    func noSourceForThisMac() throws {
        func object(_ input: CopyForAI.Input) throws -> [String: Any] {
            try Sample.jsonObject(Data(CopyForAI.json(input, settings: settings).utf8))
        }
        var pasted = try #require(items["Neon fox portrait"]).save
        pasted.source = .init(url: PasteSource.clipboard.url, domain: PasteSource.clipboard.domain)
        #expect(!CopyForAI.markdown(.init(save: pasted, text: "a fox"), settings: settings).contains("Source:"))
        #expect(try object(.init(save: pasted, text: "a fox"))["source"] == nil)

        var code = try #require(items["useDebounce"]).save
        code.source = .init(url: "file:clipboard", domain: "This Mac")
        #expect(!CopyForAI.markdown(.init(save: code, text: "let a = 1"), settings: settings).contains("Source:"))

        var imported = Sample.save(kind: .image, title: "Moodboard")
        imported.source = .init(url: "file:moodboard.png", domain: "This Mac")
        #expect(!CopyForAI.markdown(.init(save: imported), settings: settings).contains("Source:"))
        #expect(try object(.init(save: imported))["source"] == nil)

        // An image is its content: its title, and no stand in link.
        #expect(CopyForAI.markdown(.init(save: imported), settings: settings) == "Moodboard")

        var page = Sample.save(kind: .page, title: "Saved page")
        page.source = .init(url: "file:///Users/me/page.html", domain: "This Mac")
        #expect(CopyForAI.markdown(.init(save: page), settings: settings).contains("Source: file:///Users/me/page.html"))
    }

    @Test("1.5 MB of code goes into Copy for AI whole")
    func largeCode() throws {
        let text = String(repeating: "let value = 12345678901234567890\n", count: 46_000)
        let store = library.store()
        var save = Save(id: ULID.make(), kind: .code, title: "Big", source: .init(url: "https://a.com", domain: "a.com"), space: "snippets", createdAt: Sample.date)
        save.code = .init(language: "swift")
        let item = try store.write(save, files: SaveFilesPayload(text: text))
        let read = try #require(store.readSaveText(item))
        #expect(read == text)
        #expect(CopyForAI.markdown(.init(save: item.save, text: read), settings: settings).contains(text.trimmingCharacters(in: .newlines)))
    }

    @Test("a sheet of a board's 20 pictures holds 12 cells")
    func sheetOfTwenty() async throws {
        let item = try #require(items["Mira character sheet"])
        let twenty = Array(repeating: item.boardImageURLs, count: 7).flatMap { $0 }.prefix(20)
        #expect(twenty.count == 20)
        let data = try #require(await ContactSheet.render(images: Array(twenty), numbered: true))
        let twelve = try #require(await ContactSheet.render(images: Array(twenty.prefix(12)), numbered: true))
        let size = try #require(ContactSheetTests.size(of: data))
        #expect(size == ContactSheetTests.size(of: twelve), "the sheet that is drawn: 4 columns by 3 rows, not 5 by 4")
        #expect(ContactSheet.grid(for: min(20, ContactSheet.maxCells)) == (4, 3))
    }
}
