import Foundation
import Testing
@testable import CreativeVaultCore

/// Every test works in a temporary home with a fake app and a fake Claude Code, so nothing here
/// reads or writes the real settings of any AI app.
@Suite("AI app connections")
struct AIConnectionsTests {
    /// A temporary home, an Applications folder, a support folder and a fake app with its helper.
    struct Setup {
        let base: URL
        let home: URL
        let apps: URL
        let support: URL
        let app: URL

        init(appFolder: String = "Applications/CreativeVault.app") throws {
            let library = try TempLibrary(copyFixture: false)
            base = library.base
            home = base.appendingPathComponent("home", isDirectory: true)
            apps = base.appendingPathComponent("Apps", isDirectory: true)
            support = library.support
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
            app = try Self.fakeApp(in: base, named: appFolder)
        }

        /// A fake `CreativeVault.app/Contents/MacOS` with the app and the MCP helper in it.
        static func fakeApp(in base: URL, named name: String) throws -> URL {
            let macOS = base.appendingPathComponent("\(name)/Contents/MacOS", isDirectory: true)
            try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
            for file in ["CreativeVault", AIConnections.helperName] {
                let url = macOS.appendingPathComponent(file)
                try Data("#!/bin/sh\n".utf8).write(to: url)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
            return macOS.appendingPathComponent("CreativeVault")
        }

        func connections(app: URL? = nil, claudeCode: ClaudeCodeCLI = FakeClaudeCode().cli) -> AIConnections {
            AIConnections(appExecutable: app ?? self.app, home: home, applications: [apps], support: support, claudeCode: claudeCode)
        }

        func file(_ relative: String) -> URL { home.appendingPathComponent(relative) }

        func write(_ text: String, to relative: String, permissions: Int? = nil) throws {
            let url = file(relative)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
            if let permissions { try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path) }
        }

        func makeFolder(_ relative: String) throws {
            try FileManager.default.createDirectory(at: file(relative), withIntermediateDirectories: true)
        }

        func installApp(_ bundle: String) throws {
            try FileManager.default.createDirectory(at: apps.appendingPathComponent(bundle), withIntermediateDirectories: true)
        }

        func json(_ relative: String) throws -> [String: Any] {
            try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file(relative))) as? [String: Any])
        }

        var backups: URL { support.appendingPathComponent("AI app backups", isDirectory: true) }
    }

    /// Records every run and answers with canned results.
    final class FakeClaudeCode: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [[String]] = []
        let tool: URL?
        let answer: @Sendable ([String]) -> (status: Int32, output: String)

        init(tool: URL? = URL(fileURLWithPath: "/fake/bin/claude"),
             answer: @escaping @Sendable ([String]) -> (status: Int32, output: String) = { _ in (0, "") }) {
            self.tool = tool
            self.answer = answer
        }

        var runs: [[String]] {
            lock.lock()
            defer { lock.unlock() }
            return calls
        }

        var cli: ClaudeCodeCLI {
            ClaudeCodeCLI(
                locate: { self.tool },
                run: { executable, arguments in
                    self.lock.lock()
                    self.calls.append([executable.path] + arguments)
                    self.lock.unlock()
                    return self.answer(arguments)
                }
            )
        }
    }

    static func modificationDate(_ url: URL) throws -> Date {
        try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
    }

    static func permissions(_ url: URL) throws -> Int {
        try #require((try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue)
    }

    static let old = Date(timeIntervalSince1970: 1_700_000_000)

    static func age(_ url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
    }

    // MARK: Names and texts

    @Test("names and what to do after connecting")
    func names() {
        #expect(AIApp.allCases.map(\.name) == ["Claude", "Claude Code", "Cursor", "VS Code", "Windsurf", "Gemini CLI"])
        #expect(AIApp.allCases.map(\.id) == ["claude", "claudeCode", "cursor", "vsCode", "windsurf", "geminiCLI"])
        #expect(AIApp.claude.afterConnecting == "Quit and reopen Claude to start using it.")
        #expect(AIApp.claudeCode.afterConnecting == "Start a new Claude Code session to use it.")
        #expect(AIApp.cursor.afterConnecting == "Reopen Cursor to start using it.")
        #expect(AIApp.vsCode.afterConnecting == "Reopen VS Code to start using it.")
        #expect(AIApp.windsurf.afterConnecting == "Reopen Windsurf to start using it.")
        #expect(AIApp.geminiCLI.afterConnecting == "Start a new Gemini CLI session to use it.")
    }

    @Test("error texts")
    func errorTexts() {
        #expect(AIConnectionError.temporaryLocation.localizedDescription
            == "Move CreativeVault to your Applications folder, then open it again. AI apps can\u{2019}t reach it while it runs from a disk image or a temporary copy.")
        #expect(AIConnectionError.helperMissing.localizedDescription
            == "This copy of CreativeVault is incomplete. Download the app again to connect AI apps.")
        #expect(AIConnectionError.unreadableSettings(app: "Claude", path: "/x").localizedDescription
            == "Couldn\u{2019}t add CreativeVault to Claude. Its settings file has text CreativeVault can\u{2019}t edit safely. Use Copy settings and add it by hand.")
        #expect(AIConnectionError.writeFailed(app: "Cursor").localizedDescription
            == "Couldn\u{2019}t save Cursor\u{2019}s settings. Check that you can write to that folder, then try again.")
        #expect(AIConnectionError.claudeCodeNotFound.localizedDescription
            == "Couldn\u{2019}t find Claude Code on this Mac. Use Copy command and run it in Terminal.")
        #expect(AIConnectionError.claudeCodeNotFoundToRemove.localizedDescription
            == "Couldn\u{2019}t find Claude Code on this Mac. To remove CreativeVault from it, run this in Terminal: claude mcp remove --scope user creativevault")
        #expect(AIConnectionError.claudeCodeFailed("Permission denied").localizedDescription
            == "Claude Code couldn\u{2019}t change its settings: Permission denied")
        #expect(AIConnectionError.claudeCodeCannotRun("env: node: No such file or directory").localizedDescription
            == "Claude Code couldn\u{2019}t start from CreativeVault (env: node: No such file or directory). Use Copy command and run it in Terminal.")
        #expect(AIConnectionError.claudeCodeCannotRunToRemove("env: node: No such file or directory").localizedDescription
            == "Claude Code couldn\u{2019}t start from CreativeVault (env: node: No such file or directory). To remove CreativeVault from it, run this in Terminal: claude mcp remove --scope user creativevault")
    }

    // MARK: Helper

    @Test("the helper is the sibling of the app's executable, symlinks resolved")
    func helperPath() throws {
        let setup = try Setup()
        let link = setup.base.appendingPathComponent("linked-app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: setup.app)
        let expected = setup.app.resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("creativevault-mcp")
        #expect(AIConnections.helperURL(appExecutable: link).path == expected.path)
        #expect(setup.connections(app: link).helper.path == expected.path)
        #expect(AIConnections.serverName == "creativevault")
        #expect(AIConnections.helperName == "creativevault-mcp")
    }

    @Test("settings for other apps are pretty JSON with the helper")
    func settingsJSON() throws {
        let setup = try Setup(appFolder: "My \"Apps\"/CreativeVault.app")
        let connections = setup.connections()
        let text = connections.settingsJSON
        let parsed = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let entry = try #require((parsed["mcpServers"] as? [String: Any])?["creativevault"] as? [String: Any])
        #expect(entry["command"] as? String == connections.helper.path)
        #expect((entry["args"] as? [Any])?.isEmpty == true)
        #expect(entry.count == 2)
        #expect(text.hasPrefix("{\n  \"mcpServers\": {\n    \"creativevault\": {\n      \"command\": \""))
        #expect(!text.contains("\\/"))
    }

    @Test("the Claude Code command removes any entry, then adds the helper, its path quoted for the shell")
    func claudeCodeCommand() async throws {
        let setup = try Setup(appFolder: "It's mine/Creative Vault.app")
        let connections = setup.connections()
        let command = connections.claudeCodeCommand
        let quoted = "'" + connections.helper.path.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
        #expect(command == "claude mcp remove --scope user creativevault 2>/dev/null; claude mcp add --scope user creativevault -- \(quoted)")
        #expect(command.contains(#"/It'\''s mine/Creative Vault.app/"#))

        // A fake claude that logs its arguments and, like the real one, fails to remove a
        // missing entry on stderr. zsh, the Terminal default, and sh run the line the same way.
        let tools = setup.base.appendingPathComponent("fake-bin")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        let log = setup.base.appendingPathComponent("claude.log")
        let script = """
        #!/bin/sh
        for argument in "$@"; do printf '%s\\n' "$argument" >> "\(log.path)"; done
        echo --- >> "\(log.path)"
        if [ "$2" = remove ]; then echo "No user-scoped MCP server found with name: creativevault" >&2; exit 1; fi
        echo "Added stdio MCP server creativevault"
        """
        try Data(script.utf8).write(to: tools.appendingPathComponent("claude"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tools.appendingPathComponent("claude").path)
        let environment = ["PATH": tools.path + ":/usr/bin:/bin", "HOME": setup.home.path]
        for shell in ["/bin/zsh", "/bin/sh"] {
            try? FileManager.default.removeItem(at: log)
            let result = try #require(try await OffPool.run {
                ProcessRunner.run(URL(fileURLWithPath: shell), ["-c", command], environment: environment, directory: nil, timeout: 10)
            })
            #expect(result.status == 0, "\(shell)")
            #expect(result.output == "Added stdio MCP server creativevault\n", "the failed remove is quiet")
            let runs = try String(contentsOf: log, encoding: .utf8).components(separatedBy: "---\n").filter { !$0.isEmpty }
            #expect(runs.map { $0.split(separator: "\n").map(String.init) } == [
                ["mcp", "remove", "--scope", "user", "creativevault"],
                ["mcp", "add", "--scope", "user", "creativevault", "--", connections.helper.path],
            ], "\(shell)")
        }
    }

    @Test("Copy settings and Copy command check the helper as Connect does")
    func checkReady() throws {
        let setup = try Setup()
        #expect(throws: Never.self) { try setup.connections().checkReady() }
        let translocated = try Setup(appFolder: "AppTranslocation/0A1B2C/d/CreativeVault.app")
        #expect(throws: AIConnectionError.temporaryLocation) { try translocated.connections().checkReady() }
        try FileManager.default.removeItem(at: setup.connections().helper)
        #expect(throws: AIConnectionError.helperMissing) { try setup.connections().checkReady() }
    }

    // MARK: Which apps are installed

    @Test("nothing is installed in an empty home")
    func nothingInstalled() throws {
        let setup = try Setup()
        let connections = setup.connections(claudeCode: FakeClaudeCode(tool: nil).cli)
        for app in AIApp.allCases { #expect(connections.state(of: app) == .notInstalled) }
    }

    @Test("an app counts as installed by its bundle or by its settings folder")
    func installedDetection() throws {
        let setup = try Setup()
        try setup.installApp("Claude.app")
        try setup.installApp("Visual Studio Code.app")
        try setup.makeFolder(".cursor")
        try setup.makeFolder(".codeium/windsurf")
        try setup.makeFolder(".gemini")
        let connections = setup.connections(claudeCode: FakeClaudeCode().cli)
        for app in AIApp.allCases { #expect(connections.state(of: app) == .notConnected, "\(app)") }

        let other = try Setup()
        try other.makeFolder("Library/Application Support/Claude")
        try other.installApp("Cursor.app")
        try other.makeFolder("Library/Application Support/Code")
        try other.installApp("Windsurf.app")
        let noTool = other.connections(claudeCode: FakeClaudeCode(tool: nil).cli)
        #expect(noTool.state(of: .claude) == .notConnected)
        #expect(noTool.state(of: .cursor) == .notConnected)
        #expect(noTool.state(of: .vsCode) == .notConnected)
        #expect(noTool.state(of: .windsurf) == .notConnected)
        #expect(noTool.state(of: .geminiCLI) == .notInstalled)
        #expect(noTool.state(of: .claudeCode) == .notInstalled)
        try other.write("{}", to: ".claude.json")
        #expect(noTool.state(of: .claudeCode) == .notConnected)
    }

    // MARK: Claude

    @Test("connecting Claude keeps its other keys, its 0600 mode, and backs the file up")
    func claudeKeepsEverything() throws {
        let setup = try Setup()
        try setup.installApp("Claude.app")
        let path = "Library/Application Support/Claude/claude_desktop_config.json"
        let original = """
        {"coworkUserFilesPath":"/Users/me/Claude","preferences":{"quickEntry":true,"menuBar":false,"zoom":1.5,"count":0},
         "mcpServers":{"Blender":{"command":"/opt/node/bin/node","args":["/x/blender.js"],"env":{"TOKEN":"secret"}}}}
        """
        try setup.write(original, to: path, permissions: 0o600)
        let connections = setup.connections()
        #expect(connections.state(of: .claude) == .notConnected)

        try connections.connect(.claude)

        #expect(connections.state(of: .claude) == .connected)
        let json = try setup.json(path)
        #expect(json["coworkUserFilesPath"] as? String == "/Users/me/Claude")
        let preferences = try #require(json["preferences"] as? [String: Any])
        #expect((preferences["quickEntry"] as AnyObject) === kCFBooleanTrue)
        #expect((preferences["menuBar"] as AnyObject) === kCFBooleanFalse)
        #expect((preferences["count"] as? NSNumber)?.intValue == 0)
        #expect((preferences["count"] as AnyObject) !== kCFBooleanFalse)
        #expect((preferences["zoom"] as? Double) == 1.5)
        let servers = try #require(json["mcpServers"] as? [String: Any])
        let blender = try #require(servers["Blender"] as? [String: Any])
        #expect(blender["command"] as? String == "/opt/node/bin/node")
        #expect((blender["env"] as? [String: String]) == ["TOKEN": "secret"])
        let ours = try #require(servers["creativevault"] as? [String: Any])
        #expect(ours["command"] as? String == connections.helper.path)
        #expect((ours["args"] as? [Any])?.isEmpty == true)
        #expect(ours["type"] == nil)
        #expect(ours.count == 2)

        let text = try String(contentsOf: setup.file(path), encoding: .utf8)
        #expect(text.contains("\"quickEntry\" : true"))
        #expect(text.contains("\"menuBar\" : false"))
        #expect(text.contains("\"args\" : []"))
        #expect(text.hasSuffix("}\n"))
        #expect(!text.contains("\\/"))

        #expect(try Self.permissions(setup.file(path)) == 0o600)
        let backup = setup.backups.appendingPathComponent("claude.json")
        #expect(try Data(contentsOf: backup) == Data(original.utf8))
        #expect(try Self.permissions(backup) == 0o600)
    }

    @Test("connecting twice writes once")
    func idempotent() throws {
        let setup = try Setup()
        try setup.installApp("Claude.app")
        let url = setup.file("Library/Application Support/Claude/claude_desktop_config.json")
        try setup.write(#"{"mcpServers":{}}"#, to: "Library/Application Support/Claude/claude_desktop_config.json")
        let connections = setup.connections()
        try connections.connect(.claude)
        let bytes = try Data(contentsOf: url)
        try Self.age(url)
        let backup = setup.backups.appendingPathComponent("claude.json")
        try Self.age(backup)

        try connections.connect(.claude)

        #expect(try Self.modificationDate(url) == Self.old)
        #expect(try Data(contentsOf: url) == bytes)
        #expect(try Self.modificationDate(backup) == Self.old)
        #expect(try Data(contentsOf: backup) == Data(#"{"mcpServers":{}}"#.utf8))
    }

    @Test("a file with a block pasted after the final brace is left byte for byte untouched")
    func brokenFileUntouched() throws {
        let setup = try Setup()
        try setup.installApp("Claude.app")
        let path = "Library/Application Support/Claude/claude_desktop_config.json"
        let broken = """
        {
          "mcpServers": {
            "Figma": { "command": "npx", "args": ["figma"] }
          }
        }
        "creativevault": {
          "command": "/usr/local/bin/node",
          "args": ["/x/creativevault-mcp.js"]
        }

        """
        try setup.write(broken, to: path, permissions: 0o600)
        let url = setup.file(path)
        try Self.age(url)
        let connections = setup.connections()

        #expect(connections.state(of: .claude) == .unreadable(path: url.path))
        #expect(throws: AIConnectionError.unreadableSettings(app: "Claude", path: url.path)) { try connections.connect(.claude) }
        #expect(throws: AIConnectionError.unreadableSettings(app: "Claude", path: url.path)) { try connections.disconnect(.claude) }
        #expect(connections.repairMovedCopies().isEmpty)

        #expect(try Data(contentsOf: url) == Data(broken.utf8))
        #expect(try Self.modificationDate(url) == Self.old)
        #expect(try Self.permissions(url) == 0o600)
        #expect(!FileManager.default.fileExists(atPath: setup.backups.path))
    }

    @Test("a key written twice in one object makes the file unreadable, never edited")
    func duplicateKeys() throws {
        let setup = try Setup()
        try setup.installApp("Claude.app")
        let path = "Library/Application Support/Claude/claude_desktop_config.json"
        let url = setup.file(path)
        let connections = setup.connections()
        // Claude, like every AI app here, keeps the last block; JSONSerialization the first.
        let twice = """
        {
          "mcpServers": { "github": { "command": "npx", "args": ["github"] } },
          "mcpServers": { "filesystem": { "command": "npx", "args": ["filesystem"] } }
        }
        """
        let serverTwice = #"{"mcpServers": {"figma": {"command": "old"}, "fig\u006da": {"command": "new"}}}"#
        for text in [twice, serverTwice] {
            try setup.write(text, to: path, permissions: 0o600)
            try Self.age(url)
            #expect(connections.state(of: .claude) == .unreadable(path: url.path))
            #expect(throws: AIConnectionError.unreadableSettings(app: "Claude", path: url.path)) { try connections.connect(.claude) }
            #expect(throws: AIConnectionError.unreadableSettings(app: "Claude", path: url.path)) { try connections.disconnect(.claude) }
            #expect(try Data(contentsOf: url) == Data(text.utf8))
            #expect(try Self.modificationDate(url) == Self.old)
        }
        #expect(!FileManager.default.fileExists(atPath: setup.backups.path))

        // The same key in different objects, and quotes and brackets inside strings, are fine.
        let fine = #"{"mcpServers": {"a": {"command": "x\"}{\"command\": [", "env": {"command": "y"}}, "b": {"args": [{"k": 1}, {"k": 2}]}}, "k": "a\\"}"#
        try setup.write(fine, to: path)
        #expect(connections.state(of: .claude) == .notConnected)
        #expect(!SettingsJSON.hasDuplicateKeys(Data(fine.utf8)))
        #expect(SettingsJSON.hasDuplicateKeys(Data(#"{"a": [1, {"b": 1, "b": 2}]}"#.utf8)))
        #expect(!SettingsJSON.hasDuplicateKeys(Data(#"{"a": [1, {"b": 1}, {"b": 2}], "b": 3}"#.utf8)))
        #expect(SettingsJSON.hasDuplicateKeys(Data(#"{"\"a": 1, "\u0022a": 2}"#.utf8)))
    }

    @Test("a top level array or a servers key that is not an object is unreadable")
    func notAnObject() throws {
        let setup = try Setup()
        try setup.makeFolder(".gemini")
        let connections = setup.connections()
        let url = setup.file(".gemini/settings.json")

        try setup.write("[1, 2]", to: ".gemini/settings.json")
        #expect(connections.state(of: .geminiCLI) == .unreadable(path: url.path))
        try setup.write(#"{"mcpServers": ["creativevault"]}"#, to: ".gemini/settings.json")
        #expect(connections.state(of: .geminiCLI) == .unreadable(path: url.path))
        #expect(throws: AIConnectionError.unreadableSettings(app: "Gemini CLI", path: url.path)) { try connections.connect(.geminiCLI) }
        #expect(try String(contentsOf: url, encoding: .utf8) == #"{"mcpServers": ["creativevault"]}"#)
        try setup.write("// comment\n{}", to: ".gemini/settings.json")
        #expect(connections.state(of: .geminiCLI) == .unreadable(path: url.path))
        try setup.write(#"{"theme": "dark"}"#, to: ".gemini/settings.json")
        #expect(connections.state(of: .geminiCLI) == .notConnected)
    }

    // MARK: VS Code, Cursor, Windsurf, Gemini CLI

    @Test("an empty VS Code file gets a servers object with a typed entry, and no backup")
    func emptyVSCodeFile() throws {
        let setup = try Setup()
        try setup.installApp("Visual Studio Code.app")
        let path = "Library/Application Support/Code/User/mcp.json"
        try setup.write("", to: path)
        let connections = setup.connections()
        #expect(connections.state(of: .vsCode) == .notConnected)

        try connections.connect(.vsCode)

        let json = try setup.json(path)
        #expect(json.count == 1)
        let entry = try #require((json["servers"] as? [String: Any])?["creativevault"] as? [String: Any])
        #expect(entry["type"] as? String == "stdio")
        #expect(entry["command"] as? String == connections.helper.path)
        #expect((entry["args"] as? [Any])?.isEmpty == true)
        #expect(connections.state(of: .vsCode) == .connected)
        #expect(!FileManager.default.fileExists(atPath: setup.backups.path))
    }

    @Test("whitespace only counts as empty")
    func whitespaceFile() throws {
        let setup = try Setup()
        try setup.makeFolder(".codeium/windsurf")
        try setup.write(" \n\t\n", to: ".codeium/windsurf/mcp_config.json")
        let connections = setup.connections()
        #expect(connections.state(of: .windsurf) == .notConnected)
        try connections.connect(.windsurf)
        let entry = try #require((try setup.json(".codeium/windsurf/mcp_config.json")["mcpServers"] as? [String: Any])?["creativevault"] as? [String: Any])
        #expect(entry["type"] == nil)
        #expect(entry["command"] as? String == connections.helper.path)
        #expect(!FileManager.default.fileExists(atPath: setup.backups.path))
    }

    @Test("Cursor installed as an app gets its settings folder made")
    func cursorFolderMade() throws {
        let setup = try Setup()
        try setup.installApp("Cursor.app")
        let connections = setup.connections()
        #expect(connections.state(of: .cursor) == .notConnected)
        try connections.connect(.cursor)
        let entry = try #require((try setup.json(".cursor/mcp.json")["mcpServers"] as? [String: Any])?["creativevault"] as? [String: Any])
        #expect(entry["type"] as? String == "stdio")
        #expect(entry["command"] as? String == connections.helper.path)
        #expect(connections.state(of: .cursor) == .connected)
        #expect(try Self.permissions(setup.file(".cursor/mcp.json")) == 0o644)
    }

    @Test("no folder is made for an app that is not installed")
    func noFolderForMissingApp() throws {
        let setup = try Setup()
        let connections = setup.connections()
        #expect(throws: AIConnectionError.writeFailed(app: "Windsurf")) { try connections.connect(.windsurf) }
        #expect(!FileManager.default.fileExists(atPath: setup.file(".codeium").path))
        try connections.disconnect(.windsurf)
        #expect(!FileManager.default.fileExists(atPath: setup.file(".codeium").path))
    }

    @Test("a symlinked settings file is written through the link, which stays a link")
    func symlinkedFile() throws {
        let setup = try Setup()
        try setup.makeFolder(".cursor")
        let dotfiles = setup.base.appendingPathComponent("dotfiles", isDirectory: true)
        try FileManager.default.createDirectory(at: dotfiles, withIntermediateDirectories: true)
        let real = dotfiles.appendingPathComponent("cursor-mcp.json")
        try Data(#"{"mcpServers":{"other":{"type":"stdio","command":"/bin/other","args":[]}}}"#.utf8).write(to: real)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real.path)
        let link = setup.file(".cursor/mcp.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let connections = setup.connections()

        try connections.connect(.cursor)

        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == real.path)
        let servers = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: real)) as? [String: Any])["mcpServers"] as? [String: Any]
        #expect(servers?.keys.sorted() == ["creativevault", "other"])
        #expect(try Self.permissions(real) == 0o640)
        #expect(connections.state(of: .cursor) == .connected)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dotfiles.path)
        #expect(leftovers == ["cursor-mcp.json"])
    }

    @Test("disconnect removes only our entry and leaves an empty servers object")
    func disconnectKeepsOthers() throws {
        let setup = try Setup()
        try setup.makeFolder(".gemini")
        let path = ".gemini/settings.json"
        let connections = setup.connections()
        try setup.write(#"{"theme":"dark","mcpServers":{"figma":{"command":"npx","args":["figma"]},"creativevault":{"command":"/old/node","args":["x.js"]}}}"#, to: path)
        #expect(connections.state(of: .geminiCLI) == .otherCopy)

        try connections.disconnect(.geminiCLI)
        var json = try setup.json(path)
        #expect(json["theme"] as? String == "dark")
        #expect((json["mcpServers"] as? [String: Any])?.keys.sorted() == ["figma"])
        #expect(connections.state(of: .geminiCLI) == .notConnected)

        try connections.connect(.geminiCLI)
        try connections.disconnect(.geminiCLI)
        try setup.write(#"{"mcpServers":{"creativevault":{"command":"x"}}}"#, to: path)
        try connections.disconnect(.geminiCLI)
        json = try setup.json(path)
        #expect((json["mcpServers"] as? [String: Any])?.isEmpty == true)
        #expect(try String(contentsOf: setup.file(path), encoding: .utf8) == "{\n  \"mcpServers\" : {}\n}\n")

        // Nothing to remove: no write, no error.
        try Self.age(setup.file(path))
        try connections.disconnect(.geminiCLI)
        #expect(try Self.modificationDate(setup.file(path)) == Self.old)
    }

    @Test("disconnect with no settings file makes no file")
    func disconnectNoFile() throws {
        let setup = try Setup()
        try setup.makeFolder(".gemini")
        try setup.connections().disconnect(.geminiCLI)
        #expect(!FileManager.default.fileExists(atPath: setup.file(".gemini/settings.json").path))
        try setup.write(#"{"theme":"dark"}"#, to: ".gemini/settings.json")
        try setup.connections().disconnect(.geminiCLI)
        #expect(try setup.json(".gemini/settings.json").keys.sorted() == ["theme"])
    }

    @Test("the backup holds the file as it was before the latest change")
    func backupReplaced() throws {
        let setup = try Setup()
        try setup.makeFolder(".gemini")
        let path = ".gemini/settings.json"
        let first = #"{"theme":"dark"}"#
        try setup.write(first, to: path)
        let connections = setup.connections()
        let backup = setup.backups.appendingPathComponent("geminiCLI.json")

        try connections.connect(.geminiCLI)
        #expect(try String(contentsOf: backup, encoding: .utf8) == first)
        let connected = try Data(contentsOf: setup.file(path))
        try connections.disconnect(.geminiCLI)
        #expect(try Data(contentsOf: backup) == connected)
    }

    @Test("another copy's entry, or the Node setup, is replaced when connecting")
    func otherCopy() throws {
        let setup = try Setup()
        try setup.makeFolder(".cursor")
        try setup.write(#"{"mcpServers":{"creativevault":{"command":"/usr/local/bin/node","args":["/x/packages/mcp/dist/creativevault-mcp.js"]}}}"#, to: ".cursor/mcp.json")
        let connections = setup.connections()
        #expect(connections.state(of: .cursor) == .otherCopy)
        try connections.connect(.cursor)
        let entry = try #require((try setup.json(".cursor/mcp.json")["mcpServers"] as? [String: Any])?["creativevault"] as? [String: Any])
        #expect(NSDictionary(dictionary: entry).isEqual(to: ["type": "stdio", "command": connections.helper.path, "args": [String]()]))
        #expect(connections.state(of: .cursor) == .connected)
    }

    @Test("a command reaching the helper through a symlink counts as connected")
    func connectedThroughSymlink() throws {
        let setup = try Setup()
        try setup.makeFolder(".gemini")
        let connections = setup.connections()
        let link = setup.base.appendingPathComponent("bin-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: connections.helper)
        try setup.write(#"{"mcpServers":{"creativevault":{"command":"\#(link.path)"}}}"#, to: ".gemini/settings.json")
        #expect(connections.state(of: .geminiCLI) == .connected)
        try setup.write(#"{"mcpServers":{"creativevault":"nonsense"}}"#, to: ".gemini/settings.json")
        #expect(connections.state(of: .geminiCLI) == .otherCopy)
    }

    @Test("/tmp and /private/tmp, /var and /private/var are the same place, even for a missing helper")
    func privatePaths() throws {
        #expect(AIConnections.samePath("/tmp/CV.app/Contents/MacOS/creativevault-mcp", URL(fileURLWithPath: "/private/tmp/CV.app/Contents/MacOS/creativevault-mcp")))
        #expect(AIConnections.samePath("/private/var/x/creativevault-mcp", URL(fileURLWithPath: "/var/x/creativevault-mcp")))
        #expect(AIConnections.samePath("/private/etc/creativevault-mcp", URL(fileURLWithPath: "/etc/creativevault-mcp")))
        #expect(!AIConnections.samePath("/private/tmpfiles/creativevault-mcp", URL(fileURLWithPath: "/tmpfiles/creativevault-mcp")))
        #expect(!AIConnections.samePath("/private/opt/creativevault-mcp", URL(fileURLWithPath: "/opt/creativevault-mcp")))

        // The temporary folders live in /private/var: an entry may name either form.
        let setup = try Setup()
        try setup.makeFolder(".gemini")
        let connections = setup.connections()
        try FileManager.default.removeItem(at: connections.helper)
        let real = AIConnections.comparable(connections.helper.path)
        for command in [real, "/private" + real] {
            try setup.write(#"{"mcpServers":{"creativevault":{"command":"\#(command)"}}}"#, to: ".gemini/settings.json")
            #expect(connections.state(of: .geminiCLI) == .connected, "\(command)")
        }
    }

    // MARK: Safety checks before writing

    @Test("a translocated app connects nothing and repairs nothing")
    func translocated() throws {
        let setup = try Setup(appFolder: "AppTranslocation/0A1B2C/d/CreativeVault.app")
        try setup.makeFolder(".gemini")
        let old = setup.base.appendingPathComponent("Gone/CreativeVault.app/Contents/MacOS/creativevault-mcp").path
        let text = #"{"mcpServers":{"creativevault":{"command":"\#(old)"}}}"#
        try setup.write(text, to: ".gemini/settings.json")
        let fake = FakeClaudeCode()
        let connections = setup.connections(claudeCode: fake.cli)
        #expect(throws: AIConnectionError.temporaryLocation) { try connections.connect(.geminiCLI) }
        #expect(throws: AIConnectionError.temporaryLocation) { try connections.connect(.claudeCode) }
        #expect(connections.repairMovedCopies().isEmpty)
        #expect(try String(contentsOf: setup.file(".gemini/settings.json"), encoding: .utf8) == text)
        #expect(fake.runs.isEmpty)
    }

    @Test("a missing helper is an error before anything is written")
    func helperMissing() throws {
        let setup = try Setup()
        try setup.makeFolder(".gemini")
        let connections = setup.connections()
        try FileManager.default.removeItem(at: connections.helper)
        #expect(throws: AIConnectionError.helperMissing) { try connections.connect(.geminiCLI) }
        try FileManager.default.createDirectory(at: connections.helper, withIntermediateDirectories: true)
        #expect(throws: AIConnectionError.helperMissing) { try connections.connect(.geminiCLI) }
        #expect(!FileManager.default.fileExists(atPath: setup.file(".gemini/settings.json").path))
        #expect(connections.repairMovedCopies().isEmpty)
    }

    // MARK: Moved copies

    @Test("repair re points only entries of a moved creativevault-mcp, keeping their other keys")
    func repairMovedCopies() throws {
        let setup = try Setup()
        let gone = setup.base.appendingPathComponent("Old place/CreativeVault.app/Contents/MacOS/creativevault-mcp").path
        let stillThere = try Setup.fakeApp(in: setup.base, named: "Second/CreativeVault.app")
        let otherHelper = AIConnections.helperURL(appExecutable: stillThere).path

        try setup.installApp("Claude.app")
        try setup.write(#"{"keep":true,"mcpServers":{"creativevault":{"command":"\#(gone)","args":["--library","/x"],"env":{"A":"1"}},"figma":{"command":"npx"}}}"#,
                        to: "Library/Application Support/Claude/claude_desktop_config.json", permissions: 0o600)
        try setup.makeFolder(".cursor")
        let node = #"{"mcpServers":{"creativevault":{"type":"stdio","command":"/usr/local/bin/node","args":["/gone/creativevault-mcp.js"]}}}"#
        try setup.write(node, to: ".cursor/mcp.json")
        try setup.makeFolder(".codeium/windsurf")
        let second = #"{"mcpServers":{"creativevault":{"command":"\#(otherHelper)","args":[]}}}"#
        try setup.write(second, to: ".codeium/windsurf/mcp_config.json")
        try setup.makeFolder(".gemini")
        let connections = setup.connections(claudeCode: FakeClaudeCode(tool: nil).cli)
        try setup.write(#"{"mcpServers":{"creativevault":{"command":"\#(connections.helper.path)","args":[]}}}"#, to: ".gemini/settings.json")
        try Self.age(setup.file(".gemini/settings.json"))
        try setup.installApp("Visual Studio Code.app")
        try setup.write(#"{"servers":{"creativevault":{"type":"stdio","command":"\#(gone)"}}}"#, to: "Library/Application Support/Code/User/mcp.json")

        #expect(connections.repairMovedCopies() == [.claude, .vsCode])

        let claude = try setup.json("Library/Application Support/Claude/claude_desktop_config.json")
        #expect((claude["keep"] as AnyObject) === kCFBooleanTrue)
        let servers = try #require(claude["mcpServers"] as? [String: Any])
        #expect((servers["figma"] as? [String: Any])?["command"] as? String == "npx")
        let ours = try #require(servers["creativevault"] as? [String: Any])
        #expect(ours["command"] as? String == connections.helper.path)
        #expect(ours["args"] as? [String] == ["--library", "/x"])
        #expect(ours["env"] as? [String: String] == ["A": "1"])
        #expect(try Self.permissions(setup.file("Library/Application Support/Claude/claude_desktop_config.json")) == 0o600)
        let code = try #require((try setup.json("Library/Application Support/Code/User/mcp.json")["servers"] as? [String: Any])?["creativevault"] as? [String: Any])
        #expect(code["type"] as? String == "stdio")
        #expect(code["command"] as? String == connections.helper.path)

        #expect(try String(contentsOf: setup.file(".cursor/mcp.json"), encoding: .utf8) == node)
        #expect(try String(contentsOf: setup.file(".codeium/windsurf/mcp_config.json"), encoding: .utf8) == second)
        #expect(try Self.modificationDate(setup.file(".gemini/settings.json")) == Self.old)

        #expect(connections.state(of: .claude) == .connected)
        #expect(connections.state(of: .cursor) == .otherCopy)
        #expect(connections.state(of: .windsurf) == .otherCopy)
        #expect(connections.repairMovedCopies().isEmpty)
    }

    // MARK: Claude Code

    @Test("Claude Code's state is read from .claude.json, which is never written")
    func claudeCodeState() throws {
        let setup = try Setup()
        let fake = FakeClaudeCode()
        let connections = setup.connections(claudeCode: fake.cli)
        #expect(connections.state(of: .claudeCode) == .notConnected)

        try setup.write(#"{"projects":{"/x":{"mcpServers":{"creativevault":{"command":"\#(connections.helper.path)"}}}}}"#, to: ".claude.json")
        #expect(connections.state(of: .claudeCode) == .notConnected)
        try setup.write(#"{"mcpServers":{"creativevault":{"type":"stdio","command":"\#(connections.helper.path)","args":[],"env":{}}}}"#, to: ".claude.json")
        #expect(connections.state(of: .claudeCode) == .connected)
        try setup.write(#"{"mcpServers":{"creativevault":{"type":"stdio","command":"node","args":["x.js"]}}}"#, to: ".claude.json")
        #expect(connections.state(of: .claudeCode) == .otherCopy)
        try setup.write("{ broken", to: ".claude.json")
        #expect(connections.state(of: .claudeCode) == .unreadable(path: setup.file(".claude.json").path))
        #expect(fake.runs.isEmpty)
    }

    @Test("connecting Claude Code removes, then adds with the helper path")
    func claudeCodeConnect() throws {
        let setup = try Setup(appFolder: "It's here/CreativeVault.app")
        let fake = FakeClaudeCode()
        let connections = setup.connections(claudeCode: fake.cli)
        let text = #"{"mcpServers":{"creativevault":{"type":"stdio","command":"node","args":["x.js"]}}}"#
        try setup.write(text, to: ".claude.json")

        try connections.connect(.claudeCode)

        #expect(fake.runs == [
            ["/fake/bin/claude", "mcp", "remove", "--scope", "user", "creativevault"],
            ["/fake/bin/claude", "mcp", "add", "--scope", "user", "creativevault", "--", connections.helper.path],
        ])
        #expect(try String(contentsOf: setup.file(".claude.json"), encoding: .utf8) == text)
        #expect(!FileManager.default.fileExists(atPath: setup.backups.path))
    }

    @Test("Claude Code already pointing at this helper runs nothing")
    func claudeCodeAlreadyConnected() throws {
        let setup = try Setup()
        let fake = FakeClaudeCode()
        let connections = setup.connections(claudeCode: fake.cli)
        try setup.write(#"{"mcpServers":{"creativevault":{"type":"stdio","command":"\#(connections.helper.path)","args":[],"env":{}}}}"#, to: ".claude.json")
        try connections.connect(.claudeCode)
        #expect(fake.runs.isEmpty)
    }

    @Test("Claude Code errors: not found, and a failed add with its first line")
    func claudeCodeErrors() throws {
        let setup = try Setup()
        let missing = setup.connections(claudeCode: FakeClaudeCode(tool: nil).cli)
        #expect(throws: AIConnectionError.claudeCodeNotFound) { try missing.connect(.claudeCode) }

        let failing = FakeClaudeCode { arguments in
            arguments[1] == "add" ? (1, "\n  \u{1B}[31mError: Invalid scope\u{1B}[0m\nUsage: claude mcp add\n") : (1, "No user-scoped MCP server found")
        }
        #expect(throws: AIConnectionError.claudeCodeFailed("Error: Invalid scope")) { try setup.connections(claudeCode: failing.cli).connect(.claudeCode) }
        #expect(failing.runs.count == 2)

        let silent = FakeClaudeCode { arguments in arguments[1] == "add" ? (2, "") : (0, "") }
        #expect(throws: AIConnectionError.claudeCodeFailed("it ended with code 2.")) { try setup.connections(claudeCode: silent.cli).connect(.claudeCode) }

        // An npm, pnpm or Bun install whose `node` only the Terminal finds: the page offers Copy command.
        let noNode = FakeClaudeCode { _ in (127, "env: node: No such file or directory\n") }
        #expect(throws: AIConnectionError.claudeCodeCannotRun("env: node: No such file or directory")) { try setup.connections(claudeCode: noNode.cli).connect(.claudeCode) }
        let notExecutable = FakeClaudeCode { _ in (126, "bad interpreter: Permission denied") }
        #expect(throws: AIConnectionError.claudeCodeCannotRun("bad interpreter: Permission denied")) { try setup.connections(claudeCode: notExecutable.cli).connect(.claudeCode) }
    }

    @Test("disconnecting Claude Code runs the remove, and fails only when the entry stays")
    func claudeCodeDisconnect() throws {
        let setup = try Setup()
        let fake = FakeClaudeCode()
        try setup.connections(claudeCode: fake.cli).disconnect(.claudeCode)
        #expect(fake.runs == [["/fake/bin/claude", "mcp", "remove", "--scope", "user", "creativevault"]])

        // Nothing to remove, and no tool: nothing to do.
        try setup.connections(claudeCode: FakeClaudeCode(tool: nil).cli).disconnect(.claudeCode)

        try setup.write(#"{"mcpServers":{"creativevault":{"command":"/x/creativevault-mcp"}}}"#, to: ".claude.json")
        #expect(throws: AIConnectionError.claudeCodeNotFoundToRemove) { try setup.connections(claudeCode: FakeClaudeCode(tool: nil).cli).disconnect(.claudeCode) }
        let failing = FakeClaudeCode { _ in (1, "Error: config is locked") }
        #expect(throws: AIConnectionError.claudeCodeFailed("Error: config is locked")) { try setup.connections(claudeCode: failing.cli).disconnect(.claudeCode) }
        let noNode = FakeClaudeCode { _ in (127, "env: node: No such file or directory") }
        #expect(throws: AIConnectionError.claudeCodeCannotRunToRemove("env: node: No such file or directory")) { try setup.connections(claudeCode: noNode.cli).disconnect(.claudeCode) }
    }

    @Test("repair re points Claude Code only when its helper moved away")
    func claudeCodeRepair() throws {
        let setup = try Setup()
        let fake = FakeClaudeCode()
        let connections = setup.connections(claudeCode: fake.cli)
        let gone = setup.base.appendingPathComponent("Gone/CreativeVault.app/Contents/MacOS/creativevault-mcp").path
        try setup.write(#"{"mcpServers":{"creativevault":{"type":"stdio","command":"\#(gone)","args":[]}}}"#, to: ".claude.json")

        #expect(connections.repairMovedCopies() == [.claudeCode])
        #expect(fake.runs == [
            ["/fake/bin/claude", "mcp", "remove", "--scope", "user", "creativevault"],
            ["/fake/bin/claude", "mcp", "add", "--scope", "user", "creativevault", "--", connections.helper.path],
        ])

        let node = FakeClaudeCode()
        try setup.write(#"{"mcpServers":{"creativevault":{"type":"stdio","command":"node","args":["x.js"]}}}"#, to: ".claude.json")
        #expect(setup.connections(claudeCode: node.cli).repairMovedCopies().isEmpty)
        #expect(node.runs.isEmpty)
    }

    // MARK: Locating and running the tool

    @Test("a shell's answer counts only as an absolute path to an executable file")
    func pathFromShell() {
        #expect(ClaudeCodeCLI.pathFromShell("/bin/ls\n")?.path == "/bin/ls")
        #expect(ClaudeCodeCLI.pathFromShell("Welcome!\n/bin/ls\n\n")?.path == "/bin/ls")
        #expect(ClaudeCodeCLI.pathFromShell("alias claude='/bin/ls'\n") == nil)
        #expect(ClaudeCodeCLI.pathFromShell("claude\n") == nil)
        #expect(ClaudeCodeCLI.pathFromShell("/nonexistent/claude\n") == nil)
        #expect(ClaudeCodeCLI.pathFromShell("/bin\n") == nil)
        #expect(ClaudeCodeCLI.pathFromShell("") == nil)
    }

    @Test("known places are tried in order")
    func knownLocations() {
        let home = URL(fileURLWithPath: "/Users/someone")
        #expect(ClaudeCodeCLI.knownLocations(home: home).map(\.path) == [
            "/Users/someone/.local/bin/claude", "/Users/someone/.claude/local/claude", "/Users/someone/.npm-global/bin/claude",
            "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
        ])
    }

    @Test("Node version managers are searched, newest Node first")
    func versionManagers() throws {
        let setup = try Setup()
        let home = setup.home
        for path in [".nvm/versions/node/v9.11.2/bin/claude", ".nvm/versions/node/v22.1.0/bin/claude", ".nvm/versions/node/v20.11.1/bin/claude",
                     ".volta/bin/claude", ".local/share/mise/installs/node/21.0.0/bin/claude", ".local/share/mise/installs/node/lts/bin/claude"] {
            let url = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        let found = ClaudeCodeCLI.versionManagerLocations(home: home).map { String($0.path.dropFirst(home.path.count + 1)) }
        #expect(found == [
            ".nvm/versions/node/v22.1.0/bin/claude", ".nvm/versions/node/v20.11.1/bin/claude", ".nvm/versions/node/v9.11.2/bin/claude",
            ".volta/bin/claude", ".bun/bin/claude", "Library/pnpm/claude",
            ".local/share/mise/installs/node/21.0.0/bin/claude", ".local/share/mise/shims/claude", ".asdf/shims/claude",
        ])
    }

    @Test("the tool's PATH holds the version managers' folders that have a node, newest first")
    func toolPath() throws {
        let setup = try Setup()
        let home = setup.home
        for path in [".nvm/versions/node/v20.11.1/bin/node", ".nvm/versions/node/v22.1.0/bin/node", ".volta/bin/node",
                     "Library/pnpm/nodejs/20.12.0/bin/node", ".asdf/shims/node"] {
            let url = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        // A Node without its node, and a node that can't be run, are left out.
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".nvm/versions/node/v23.0.0/bin"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".bun/bin"), withIntermediateDirectories: true)
        try Data("not a tool".utf8).write(to: home.appendingPathComponent(".bun/bin/node"))
        let tool = home.appendingPathComponent(".nvm/versions/node/v22.1.0/bin/claude")
        let folders = ClaudeCodeCLI.toolPath(tool, nodeHome: home).split(separator: ":").map(String.init)
        #expect(folders == [
            home.appendingPathComponent(".nvm/versions/node/v22.1.0/bin").path, "/opt/homebrew/bin", "/usr/local/bin",
            home.appendingPathComponent(".nvm/versions/node/v20.11.1/bin").path,
            home.appendingPathComponent(".volta/bin").path,
            home.appendingPathComponent("Library/pnpm/nodejs/20.12.0/bin").path,
            home.appendingPathComponent(".asdf/shims").path,
            "/usr/bin", "/bin",
        ])
    }

    @Test(".claude.json, only read, is read even with a key that Swift holds equal to another")
    func claudeCodeLooseKeys() throws {
        let setup = try Setup()
        let fake = FakeClaudeCode()
        let connections = setup.connections(claudeCode: fake.cli)
        // "Café" composed and decomposed: two keys to Claude Code, one to Swift.
        try setup.write(#"{"projects":{"/Caf\#u{E9}":{},"/Cafe\#u{301}":{}},"mcpServers":{"creativevault":{"command":"\#(connections.helper.path)"}}}"#, to: ".claude.json")
        #expect(connections.state(of: .claudeCode) == .connected)
        try connections.connect(.claudeCode)
        #expect(fake.runs.isEmpty, "already connected, so nothing runs")
        // The same key written twice is still refused: Claude Code would use the last one, and
        // a repair must never replace an entry other than the one it runs.
        let moved = "/Applications/Old/CreativeVault.app/Contents/MacOS/creativevault-mcp"
        try setup.write(#"{"mcpServers":{"creativevault":{"command":"\#(moved)"},"creativevault":{"command":"node","args":["x.js"]}}}"#, to: ".claude.json")
        #expect(connections.state(of: .claudeCode) == .unreadable(path: setup.file(".claude.json").path))
        #expect(connections.repairMovedCopies().isEmpty)
        #expect(fake.runs.isEmpty)
        // A file CreativeVault edits still refuses such a pair.
        try setup.write(#"{"mcpServers":{},"/Caf\#u{E9}":1,"/Cafe\#u{301}":2}"#, to: ".cursor/mcp.json")
        #expect(connections.state(of: .cursor) == .unreadable(path: setup.file(".cursor/mcp.json").path))
    }

    @Test("the live tool is looked for in the home the connections use",
          .enabled(if: !["/opt/homebrew/bin/claude", "/usr/local/bin/claude"].contains { FileManager.default.isExecutableFile(atPath: $0) }))
    func liveLocateUsesHome() async throws {
        let setup = try Setup()
        let home = setup.home
        // locate() may start a login shell: off the pool, like every process here.
        #expect(try await OffPool.run { ClaudeCodeCLI.live(home: { home }).locate() }.map { !$0.path.hasPrefix(ClaudeCodeCLI.realHome.path + "/") } ?? true,
                "a temporary home never finds the real tool")
        let tool = setup.home.appendingPathComponent(".nvm/versions/node/v22.1.0/bin/claude")
        try FileManager.default.createDirectory(at: tool.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        #expect(try await OffPool.run { ClaudeCodeCLI.live(home: { home }).locate() }?.path == tool.path)
    }

    @Test("a run merges stdout and stderr and keeps the exit status")
    func processRunner() async throws {
        let result = try #require(try await OffPool.run {
            ProcessRunner.run(URL(fileURLWithPath: "/bin/sh"), ["-c", "echo out; echo err 1>&2; exit 3"], environment: [:], directory: nil, timeout: 10)
        })
        #expect(result.status == 3)
        #expect(!result.timedOut)
        #expect(result.output.contains("out\n"))
        #expect(result.output.contains("err\n"))
        #expect(try await OffPool.run { ProcessRunner.run(URL(fileURLWithPath: "/nonexistent/tool"), [], environment: nil, directory: nil, timeout: 1) } == nil)
    }

    @Test("a run that takes too long is stopped")
    func processRunnerTimeout() async throws {
        let start = Date()
        let result = try #require(try await OffPool.run {
            ProcessRunner.run(URL(fileURLWithPath: "/bin/sleep"), ["20"], environment: [:], directory: nil, timeout: 0.5)
        })
        #expect(result.timedOut)
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test("the tool runs with the forced home and nothing else from this environment")
    func forcedHome() async throws {
        let setup = try Setup()
        let script = setup.base.appendingPathComponent("tools/claude")
        try FileManager.default.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho \"HOME=$HOME\"\necho \"PATH=$PATH\"\necho \"PWD=$(pwd -P)\"\nenv | grep -c CLAUDE\necho \"ARGS=$*\"\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let home = setup.home
        let result = try await OffPool.run { ClaudeCodeCLI.live(home: home).run(script, ["mcp", "list"]) }
        #expect(result.status == 0)
        let lines = result.output.split(separator: "\n").map(String.init)
        #expect(lines.contains("HOME=\(setup.home.path)"))
        #expect(lines.contains("PATH=\(ClaudeCodeCLI.toolPath(script, nodeHome: ClaudeCodeCLI.realHome))"))
        #expect(lines.first { $0.hasPrefix("PATH=") }?.hasPrefix("PATH=\(script.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:") == true)
        #expect(lines.first { $0.hasPrefix("PATH=") }?.hasSuffix(":/usr/bin:/bin") == true)
        #expect(lines.contains("PWD=\(setup.home.resolvingSymlinksInPath().path)") || lines.contains("PWD=/private\(setup.home.resolvingSymlinksInPath().path)"))
        #expect(lines.contains("0"))
        #expect(lines.contains("ARGS=mcp list"))
    }

    /// Proves the real `claude` tool against a temporary home: connect, read the state back from
    /// the file it wrote, then remove. Opt in with CREATIVEVAULT_TEST_CLAUDE_CODE=1, so a normal
    /// run and CI never start the user's Claude Code.
    @Test("the real Claude Code, in a temporary home",
          .enabled(if: ProcessInfo.processInfo.environment["CREATIVEVAULT_TEST_CLAUDE_CODE"] == "1"))
    func liveClaudeCode() throws {
        let setup = try Setup(appFolder: "It's a test/CreativeVault.app")
        let cli = ClaudeCodeCLI.live(home: setup.home)
        try #require(cli.locate() != nil)
        let connections = setup.connections(claudeCode: cli)
        #expect(connections.state(of: .claudeCode) == .notConnected)

        try connections.connect(.claudeCode)

        let json = try setup.json(".claude.json")
        let entry = try #require((json["mcpServers"] as? [String: Any])?["creativevault"] as? [String: Any])
        #expect(entry["command"] as? String == connections.helper.path)
        #expect(entry["type"] as? String == "stdio")
        #expect((entry["args"] as? [Any])?.isEmpty == true)
        #expect(connections.state(of: .claudeCode) == .connected)

        try connections.disconnect(.claudeCode)
        #expect(connections.state(of: .claudeCode) == .notConnected)
        #expect(throws: Never.self) { try connections.disconnect(.claudeCode) }
    }
}
