import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("⌘V: what the clipboard becomes")
struct ClipboardSaveTests {
    static let typeScript = """
    export function useDebounce<T>(value: T, ms: number): T {
      const [debounced, setDebounced] = useState(value);
      useEffect(() => {
        const timer = setTimeout(() => setDebounced(value), ms);
        return () => clearTimeout(timer);
      }, [value, ms]);
      return debounced;
    }
    """

    static let skill = """
    ---
    name: pdf
    description: >
      Reads PDF files and fills
      their forms.
    ---
    # PDF

    Use this skill when the user shares a PDF.
    """

    @Test("files copied in the Finder are imported like a drop")
    func files() {
        let urls = [URL(fileURLWithPath: "/tmp/a.png"), URL(fileURLWithPath: "/tmp/notes.md")]
        #expect(ClipboardSave.plan(PasteInput(fileURLs: urls, string: "a.png")) == .files(urls))
    }

    @Test("TypeScript text becomes a code save, from this Mac")
    func typeScriptIsCode() {
        guard case let .code(text, language, source) = ClipboardSave.plan(PasteInput(string: Self.typeScript)) else {
            Issue.record("expected code"); return
        }
        #expect(text == Self.typeScript)
        #expect(language == "typescript")
        #expect(source == .clipboard)
        #expect(source.url == "file:clipboard" && source.domain == "This Mac")
    }

    @Test("a Midjourney prompt with its parameters stays a prompt")
    func midjourneyIsPrompt() {
        let text = "a neon fox portrait, rim light, soft fog --ar 16:9 --v 7 --no text"
        guard case let .prompt(saved, format, skill, source) = ClipboardSave.plan(PasteInput(string: text)) else {
            Issue.record("expected a prompt"); return
        }
        #expect(saved == text)
        #expect(format == .text)
        #expect(skill == nil)
        #expect(source.tool == nil)
    }

    @Test("JSON is code")
    func jsonIsCode() {
        guard case let .code(_, language, _) = ClipboardSave.plan(PasteInput(string: #"{"name": "creativevault", "version": 1}"#)) else {
            Issue.record("expected code"); return
        }
        #expect(language == "json")
    }

    @Test("a skill is a Markdown prompt for Claude, with its name and description")
    func skillIsPrompt() {
        guard case let .prompt(_, format, skill, source) = ClipboardSave.plan(PasteInput(string: Self.skill)) else {
            Issue.record("expected a prompt"); return
        }
        #expect(format == .markdown)
        #expect(skill?.name == "pdf")
        #expect(skill?.description == "Reads PDF files and fills their forms.")
        #expect(source.tool == "claude")
    }

    @Test("nothing, a picture, a lone address and too much text are refused")
    func refusals() {
        #expect(ClipboardSave.plan(PasteInput()) == .refuse(.nothing))
        #expect(ClipboardSave.plan(PasteInput(string: "  \n ")) == .refuse(.nothing))
        #expect(ClipboardSave.plan(PasteInput(imageCount: 1)) == .refuse(.picture))
        #expect(ClipboardSave.plan(PasteInput(string: "https://linear.app/team/issue/1")) == .refuse(.webAddress))
        #expect(ClipboardSave.plan(PasteInput(string: " https://linear.app/team/issue/1\n")) == .refuse(.webAddress))
        #expect(ClipboardSave.plan(PasteInput(webAddress: "https://linear.app")) == .refuse(.webAddress))
        let prose = String(repeating: "A calm prompt about light and fog. ", count: 60_000) // 2 MB
        #expect(ClipboardSave.plan(PasteInput(string: prose)) == .refuse(.tooLong(.prompt)))
    }

    @Test("text with an address next to it is still text")
    func addressInText() {
        guard case .prompt = ClipboardSave.plan(PasteInput(string: "Look at https://linear.app for the hero")) else {
            Issue.record("expected a prompt"); return
        }
    }

    @Test("Chrome's page address is the source, scrubbed, and names the tool")
    func chromeSource() {
        let input = PasteInput(string: "Write a haiku about the sea", sourceURL: "https://claude.ai/chat/1?token=abc")
        guard case let .prompt(_, _, _, source) = ClipboardSave.plan(input) else {
            Issue.record("expected a prompt"); return
        }
        #expect(source.url == "https://claude.ai/chat/1")
        #expect(source.domain == "claude.ai")
        #expect(source.tool == "claude")

        let code = PasteInput(string: Self.typeScript, sourceURL: "https://www.github.com/acme/hooks")
        guard case let .code(_, _, codeSource) = ClipboardSave.plan(code) else {
            Issue.record("expected code"); return
        }
        #expect(codeSource.domain == "github.com")
        #expect(codeSource.tool == nil)
    }

    @Test("CR LF from the clipboard becomes LF")
    func lineEnds() {
        guard case let .prompt(text, _, _, _) = ClipboardSave.plan(PasteInput(string: "line one\r\nline two")) else {
            Issue.record("expected a prompt"); return
        }
        #expect(text == "line one\nline two")
    }
}
