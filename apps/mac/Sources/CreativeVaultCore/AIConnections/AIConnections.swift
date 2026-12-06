import Foundation

/// An AI app that can run CreativeVault's MCP helper, `creativevault-mcp`, to read the library.
public enum AIApp: String, CaseIterable, Identifiable, Sendable {
    case claude, claudeCode, cursor, vsCode, windsurf, geminiCLI

    public var id: String { rawValue }

    /// The app's name, as people know it.
    public var name: String {
        switch self {
        case .claude: "Claude"
        case .claudeCode: "Claude Code"
        case .cursor: "Cursor"
        case .vsCode: "VS Code"
        case .windsurf: "Windsurf"
        case .geminiCLI: "Gemini CLI"
        }
    }

    /// What to do after connecting, one sentence, for a toast.
    public var afterConnecting: String {
        switch self {
        case .claude: "Quit and reopen Claude to start using it."
        case .claudeCode: "Start a new Claude Code session to use it."
        case .cursor, .vsCode, .windsurf: "Reopen \(name) to start using it."
        case .geminiCLI: "Start a new Gemini CLI session to use it."
        }
    }
}

public enum AIConnectionState: Equatable, Sendable {
    /// The app is not on this Mac.
    case notInstalled
    case notConnected
    /// Its settings point at this copy's helper.
    case connected
    /// A `creativevault` entry exists but runs something else: an older or moved copy, or the old Node setup.
    case otherCopy
    /// Its settings file exists but is not JSON CreativeVault can safely edit.
    case unreadable(path: String)
}

public enum AIConnectionError: Error, Equatable, LocalizedError {
    case temporaryLocation
    case helperMissing
    case unreadableSettings(app: String, path: String)
    case writeFailed(app: String)
    case claudeCodeNotFound
    /// Removing, when the claude tool is not found: the advice is the command that removes it.
    case claudeCodeNotFoundToRemove
    case claudeCodeFailed(String)
    /// The tool was found but could not start from the app (a `claude` that needs a `node` only
    /// the Terminal's PATH finds), with its first line.
    case claudeCodeCannotRun(String)
    /// The same, when removing: the advice is the command that removes it.
    case claudeCodeCannotRunToRemove(String)

    public var errorDescription: String? {
        switch self {
        case .temporaryLocation:
            "Move CreativeVault to your Applications folder, then open it again. AI apps can\u{2019}t reach it while it runs from a disk image or a temporary copy."
        case .helperMissing:
            "This copy of CreativeVault is incomplete. Download the app again to connect AI apps."
        case .unreadableSettings(let app, _):
            "Couldn\u{2019}t add CreativeVault to \(app). Its settings file has text CreativeVault can\u{2019}t edit safely. Use Copy settings and add it by hand."
        case .writeFailed(let app):
            "Couldn\u{2019}t save \(app)\u{2019}s settings. Check that you can write to that folder, then try again."
        case .claudeCodeNotFound:
            "Couldn\u{2019}t find Claude Code on this Mac. Use Copy command and run it in Terminal."
        case .claudeCodeNotFoundToRemove:
            "Couldn\u{2019}t find Claude Code on this Mac. To remove CreativeVault from it, run this in Terminal: \(AIConnections.claudeCodeRemoveCommand)"
        case .claudeCodeFailed(let line):
            "Claude Code couldn\u{2019}t change its settings: \(line)"
        case .claudeCodeCannotRun(let line):
            "Claude Code couldn\u{2019}t start from CreativeVault (\(line)). Use Copy command and run it in Terminal."
        case .claudeCodeCannotRunToRemove(let line):
            "Claude Code couldn\u{2019}t start from CreativeVault (\(line)). To remove CreativeVault from it, run this in Terminal: \(AIConnections.claudeCodeRemoveCommand)"
        }
    }
}

/// Connects AI apps on this Mac to the MCP helper inside this copy of the app, and removes it again.
///
/// Every app but Claude Code keeps its MCP servers in a JSON file, which is edited here with care:
/// a file that does not parse is never written, every other key and server is kept, the file is
/// backed up before each change, symlinks are followed, the write is atomic and the file keeps
/// its permissions. Claude Code is changed only through its own `claude mcp` commands; its
/// `~/.claude.json` is read, never written.
public struct AIConnections: Sendable {
    public static let serverName = "creativevault"
    public static let helperName = "creativevault-mcp"

    /// The helper sits next to the app's executable, in `CreativeVault.app/Contents/MacOS`,
    /// with symlinks resolved (like `HostInstaller.helperURL`).
    public static func helperURL(appExecutable: URL) -> URL {
        appExecutable.resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent(helperName)
    }

    let appExecutable: URL
    let home: URL
    let applications: [URL]
    let support: URL
    /// How Claude Code is found and run. Public so a caller can ask `claudeCode.locate()`
    /// whether the tool is on this Mac.
    public let claudeCode: ClaudeCodeCLI

    public init(
        appExecutable: URL,
        home: URL = HostInstaller.home,
        applications: [URL] = [URL(fileURLWithPath: "/Applications"), HostInstaller.home.appendingPathComponent("Applications")],
        support: URL = AppPaths.supportDirectory,
        claudeCode: ClaudeCodeCLI = .live
    ) {
        self.appExecutable = appExecutable
        self.home = home
        self.applications = applications
        self.support = support
        self.claudeCode = claudeCode
    }

    public var helper: URL { Self.helperURL(appExecutable: appExecutable) }

    // MARK: State

    public func state(of app: AIApp) -> AIConnectionState {
        guard isInstalled(app) else { return .notInstalled }
        let url = settingsURL(for: app)
        switch SettingsJSON.read(url, exactKeys: app == .claudeCode) {
        case .empty:
            return .notConnected
        case .unreadable:
            return .unreadable(path: url.path)
        case .object(let root, _):
            let key = Self.layout(of: app).container
            guard let rawServers = root[key] else { return .notConnected }
            guard let servers = rawServers as? [String: Any] else { return .unreadable(path: url.path) }
            guard let entry = servers[Self.serverName] else { return .notConnected }
            guard let command = (entry as? [String: Any])?["command"] as? String, Self.samePath(command, helper) else { return .otherCopy }
            return .connected
        }
    }

    // MARK: Connect and remove

    public func connect(_ app: AIApp) throws {
        try checkHelper()
        if app == .claudeCode { return try connectClaudeCode() }
        let entry = Self.entry(for: app, command: helper.path)
        try update(app, createIfMissing: true) { servers in
            if let existing = servers[Self.serverName] as? [String: Any], NSDictionary(dictionary: existing).isEqual(to: entry) {
                return false
            }
            servers[Self.serverName] = entry
            return true
        }
    }

    /// Removes only the `creativevault` entry. Nothing happens when there is none.
    public func disconnect(_ app: AIApp) throws {
        if app == .claudeCode { return try disconnectClaudeCode() }
        try update(app, createIfMissing: false) { servers in
            servers.removeValue(forKey: Self.serverName) != nil
        }
    }

    /// On launch: points the entries of apps in `.otherCopy` whose command is another location of
    /// this helper (its last path component is `creativevault-mcp`) at this copy, for example after
    /// the app was moved. An entry whose helper is still there is left alone, so two copies of the
    /// app never take turns rewriting it. Other entries, the Node setup included, are never touched.
    /// The entry's other keys (`args`, `env`, `type`) are kept. Returns the apps it updated.
    public func repairMovedCopies() -> [AIApp] {
        guard (try? checkHelper()) != nil else { return [] }
        return AIApp.allCases.filter { app in
            app == .claudeCode ? repairClaudeCode() : repairSettingsFile(of: app)
        }
    }

    /// Throws `temporaryLocation` or `helperMissing` when AI apps can't run this copy's helper,
    /// the check Connect makes. Copy settings and Copy command make it too, so they never hand
    /// out a path that goes away.
    public func checkReady() throws {
        try checkHelper()
    }

    // MARK: For other apps

    /// For any other MCP app: the settings to paste.
    public var settingsJSON: String {
        let command = (try? JSONSerialization.data(withJSONObject: helper.path, options: [.fragmentsAllowed, .withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        return """
        {
          "mcpServers": {
            "\(Self.serverName)": {
              "command": \(command),
              "args": []
            }
          }
        }
        """
    }

    /// The Terminal line that points Claude Code at this helper, whatever is there now: it
    /// removes any earlier `creativevault` entry (quietly, since there may be none), then adds
    /// this helper, its path in single quotes. It works in zsh, bash and fish.
    public var claudeCodeCommand: String {
        "\(Self.claudeCodeRemoveCommand) 2>/dev/null; claude mcp add --scope user \(Self.serverName) -- \(Self.shellQuoted(helper.path))"
    }

    /// The Terminal command that takes CreativeVault out of Claude Code.
    public static let claudeCodeRemoveCommand = "claude mcp remove --scope user \(serverName)"

    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    // MARK: Where each app keeps its servers

    /// A settings file, relative to the home folder, the key that holds the servers, whether entries
    /// carry `"type": "stdio"`, and what shows the app is on this Mac.
    struct Layout {
        var file: String
        var container: String
        var typed: Bool
        var bundle: String?
        var marker: String?
    }

    static func layout(of app: AIApp) -> Layout {
        switch app {
        case .claude:
            Layout(file: "Library/Application Support/Claude/claude_desktop_config.json", container: "mcpServers", typed: false, bundle: "Claude.app", marker: "Library/Application Support/Claude")
        case .claudeCode:
            Layout(file: ".claude.json", container: "mcpServers", typed: true, bundle: nil, marker: nil)
        case .cursor:
            Layout(file: ".cursor/mcp.json", container: "mcpServers", typed: true, bundle: "Cursor.app", marker: ".cursor")
        case .vsCode:
            Layout(file: "Library/Application Support/Code/User/mcp.json", container: "servers", typed: true, bundle: "Visual Studio Code.app", marker: "Library/Application Support/Code")
        case .windsurf:
            Layout(file: ".codeium/windsurf/mcp_config.json", container: "mcpServers", typed: false, bundle: "Windsurf.app", marker: ".codeium/windsurf")
        case .geminiCLI:
            Layout(file: ".gemini/settings.json", container: "mcpServers", typed: false, bundle: nil, marker: ".gemini")
        }
    }

    func settingsURL(for app: AIApp) -> URL {
        home.appendingPathComponent(Self.layout(of: app).file)
    }

    static func entry(for app: AIApp, command: String) -> [String: Any] {
        layout(of: app).typed
            ? ["type": "stdio", "command": command, "args": [String]()]
            : ["command": command, "args": [String]()]
    }

    func isInstalled(_ app: AIApp) -> Bool {
        let fm = FileManager.default
        if app == .claudeCode {
            return fm.fileExists(atPath: settingsURL(for: app).path) || claudeCode.locate() != nil
        }
        let layout = Self.layout(of: app)
        if let bundle = layout.bundle, applications.contains(where: { fm.fileExists(atPath: $0.appendingPathComponent(bundle).path) }) {
            return true
        }
        return layout.marker.map { fm.fileExists(atPath: home.appendingPathComponent($0).path) } ?? false
    }

    // MARK: Paths

    /// True when `command` runs this helper: the same path once standardized and symlinks are
    /// resolved, or the same file reached another way.
    static func samePath(_ command: String, _ helper: URL) -> Bool {
        let commandURL = URL(fileURLWithPath: command).resolvingSymlinksInPath().standardizedFileURL
        let helperURL = helper.resolvingSymlinksInPath().standardizedFileURL
        if comparable(commandURL.path) == comparable(helperURL.path) { return true }
        guard let one = (try? commandURL.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier,
              let other = (try? helperURL.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier
        else { return false }
        return one.isEqual(other)
    }

    /// `/tmp`, `/var` and `/etc` lead to the same folders in `/private`, and Foundation drops
    /// `/private` only from a path that exists, so a path is compared without it.
    static func comparable(_ path: String) -> String {
        for folder in ["/tmp", "/var", "/etc"] where path == "/private" + folder || path.hasPrefix("/private" + folder + "/") {
            return String(path.dropFirst("/private".count))
        }
        return path
    }

    static func isExecutableFile(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: path)
    }

    /// Another location of this helper that is gone, so the entry can only be broken.
    func isMovedCopy(_ command: String) -> Bool {
        URL(fileURLWithPath: command).lastPathComponent == Self.helperName
            && !Self.samePath(command, helper)
            && !Self.isExecutableFile(command)
    }

    func checkHelper() throws {
        if HostInstaller.isTemporaryLocation(appExecutable) { throw AIConnectionError.temporaryLocation }
        guard Self.isExecutableFile(helper.path) else { throw AIConnectionError.helperMissing }
    }

    // MARK: Editing a settings file

    /// Reads an app's settings file and lets `change` edit its servers object. Writes the file back
    /// only when `change` says something changed. Returns whether it wrote.
    @discardableResult
    func update(_ app: AIApp, createIfMissing: Bool, _ change: (inout [String: Any]) -> Bool) throws -> Bool {
        let layout = Self.layout(of: app)
        let url = settingsURL(for: app)
        var root: [String: Any] = [:]
        var original: Data?
        switch SettingsJSON.read(url) {
        case .unreadable:
            throw AIConnectionError.unreadableSettings(app: app.name, path: url.path)
        case .empty:
            guard createIfMissing else { return false }
        case .object(let object, let data):
            root = object
            original = data
        }
        var servers: [String: Any] = [:]
        if let raw = root[layout.container] {
            guard let object = raw as? [String: Any] else {
                throw AIConnectionError.unreadableSettings(app: app.name, path: url.path)
            }
            servers = object
        } else if !createIfMissing {
            return false
        }
        guard change(&servers) else { return false }
        root[layout.container] = servers
        try write(root, to: url, original: original, app: app)
        return true
    }

    /// Writes to the real file behind any symlink, atomically, keeping its permissions. A missing
    /// folder is made only for an app that is on this Mac. The file as it was is backed up first.
    func write(_ root: [String: Any], to url: URL, original: Data?, app: AIApp) throws {
        let fm = FileManager.default
        let target = url.resolvingSymlinksInPath()
        do {
            let folder = target.deletingLastPathComponent()
            if !fm.fileExists(atPath: folder.path) {
                guard isInstalled(app) else { throw AIConnectionError.writeFailed(app: app.name) }
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            let data = try SettingsJSON.serialize(root)
            if let original, !SettingsJSON.isBlank(original) {
                let backups = support.appendingPathComponent("AI app backups", isDirectory: true)
                try fm.createDirectory(at: backups, withIntermediateDirectories: true)
                try SettingsJSON.writeAtomically(original, to: backups.appendingPathComponent("\(app.rawValue).json"), permissions: 0o600)
            }
            let permissions = (try? fm.attributesOfItem(atPath: target.path))?[.posixPermissions] as? NSNumber
            try SettingsJSON.writeAtomically(data, to: target, permissions: permissions?.intValue ?? 0o644)
        } catch let error as AIConnectionError {
            throw error
        } catch {
            throw AIConnectionError.writeFailed(app: app.name)
        }
    }

    func repairSettingsFile(of app: AIApp) -> Bool {
        guard isInstalled(app) else { return false }
        let path = helper.path
        let wrote = try? update(app, createIfMissing: false) { servers in
            guard var entry = servers[Self.serverName] as? [String: Any],
                  let command = entry["command"] as? String,
                  isMovedCopy(command)
            else { return false }
            entry["command"] = path
            servers[Self.serverName] = entry
            return true
        }
        return wrote == true
    }

    // MARK: Claude Code

    static let claudeCodeRemove = ["mcp", "remove", "--scope", "user", serverName]

    func claudeCodeAdd() -> [String] {
        ["mcp", "add", "--scope", "user", Self.serverName, "--", helper.path]
    }

    /// The user scope `creativevault` entry in `~/.claude.json`, read only.
    func claudeCodeEntry() -> [String: Any]? {
        guard case .object(let root, _) = SettingsJSON.read(settingsURL(for: .claudeCode), exactKeys: true) else { return nil }
        return (root["mcpServers"] as? [String: Any])?[Self.serverName] as? [String: Any]
    }

    func connectClaudeCode() throws {
        if let entry = claudeCodeEntry(), let command = entry["command"] as? String, Self.samePath(command, helper),
           (entry["args"] as? [Any])?.isEmpty ?? true {
            return
        }
        guard let tool = claudeCode.locate() else { throw AIConnectionError.claudeCodeNotFound }
        _ = claudeCode.run(tool, Self.claudeCodeRemove)
        let result = claudeCode.run(tool, claudeCodeAdd())
        if Self.couldNotStart(result) { throw AIConnectionError.claudeCodeCannotRun(Self.firstLine(of: result)) }
        guard result.status == 0 else { throw AIConnectionError.claudeCodeFailed(Self.firstLine(of: result)) }
    }

    func disconnectClaudeCode() throws {
        guard let tool = claudeCode.locate() else {
            if claudeCodeEntry() != nil { throw AIConnectionError.claudeCodeNotFoundToRemove }
            return
        }
        let result = claudeCode.run(tool, Self.claudeCodeRemove)
        if result.status != 0, claudeCodeEntry() != nil {
            if Self.couldNotStart(result) { throw AIConnectionError.claudeCodeCannotRunToRemove(Self.firstLine(of: result)) }
            throw AIConnectionError.claudeCodeFailed(Self.firstLine(of: result))
        }
    }

    /// True when the tool itself never ran: the shell's codes for a command or interpreter not
    /// found (127, as `env: node: No such file or directory` ends) or not executable (126).
    static func couldNotStart(_ result: (status: Int32, output: String)) -> Bool {
        result.status == 126 || result.status == 127
    }

    func repairClaudeCode() -> Bool {
        guard let command = claudeCodeEntry()?["command"] as? String, isMovedCopy(command),
              let tool = claudeCode.locate()
        else { return false }
        _ = claudeCode.run(tool, Self.claudeCodeRemove)
        return claudeCode.run(tool, claudeCodeAdd()).status == 0
    }

    /// The first line of the tool's output with text in it, without terminal colour codes.
    static func firstLine(of result: (status: Int32, output: String)) -> String {
        let plain = result.output.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        let line = plain.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return line ?? "it ended with code \(result.status)."
    }
}

/// Reading and writing the JSON settings files of AI apps.
enum SettingsJSON {
    enum Contents {
        /// Missing, empty or only whitespace.
        case empty
        case object([String: Any], original: Data)
        /// Unreadable, not JSON, or JSON whose top level is not an object.
        case unreadable
    }

    /// A file with a key twice in one object is unreadable too: JSONSerialization keeps the first
    /// value and the AI apps (JSON.parse) the last, so an edit here would erase the one in use.
    /// So is JSON that is not UTF 8, which the apps do not read.
    /// `exactKeys` counts only the same key written twice, for a file only ever read (Claude
    /// Code's `.claude.json`): there a pair of keys Swift holds equal (one "é" composed, one not)
    /// is no reason to stop, and the person could do nothing about it. A file that is written
    /// back refuses that pair too, since Swift would keep only one of them.
    static func read(_ url: URL, exactKeys: Bool = false) -> Contents {
        guard FileManager.default.fileExists(atPath: url.path) else { return .empty }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        if isBlank(data) { return .empty }
        guard !data.contains(0), let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any], !hasDuplicateKeys(data, exact: exactKeys) else {
            return .unreadable
        }
        return .object(dictionary, original: data)
    }

    /// True when an object in `data`, valid UTF 8 JSON, names a key twice, however it is
    /// written: `"a"` and `"\u0061"` are the same key. Keys of different objects never clash.
    /// With `exact`, two keys clash only when their characters are the same code points, as in
    /// JSON.parse; else also when Swift holds them equal ("é" composed and decomposed).
    static func hasDuplicateKeys(_ data: Data, exact: Bool = false) -> Bool {
        let bytes = [UInt8](data)
        // One entry for each open object or array, innermost last: the keys seen so far (always
        // empty for an array), whether it is an object, and whether its next string is a key.
        var keys: [Set<String>] = []
        var isObject: [Bool] = []
        var expectingKey: [Bool] = []
        var index = 0
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                keys.append([])
                isObject.append(bytes[index] == UInt8(ascii: "{"))
                expectingKey.append(bytes[index] == UInt8(ascii: "{"))
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                guard !keys.isEmpty else { return true }
                keys.removeLast()
                isObject.removeLast()
                expectingKey.removeLast()
            case UInt8(ascii: ","):
                if isObject.last == true { expectingKey[expectingKey.count - 1] = true }
            case UInt8(ascii: ":"):
                if isObject.last == true { expectingKey[expectingKey.count - 1] = false }
            case UInt8(ascii: "\""):
                let start = index
                var escaped = false
                index += 1
                while index < bytes.count, bytes[index] != UInt8(ascii: "\"") {
                    if bytes[index] == UInt8(ascii: "\\") {
                        escaped = true
                        index += 1
                    }
                    index += 1
                }
                guard isObject.last == true, expectingKey.last == true else { break }
                guard index < bytes.count else { return true }
                let raw = bytes[start...index]
                let key = escaped
                    ? (try? JSONSerialization.jsonObject(with: Data(raw), options: .fragmentsAllowed)) as? String
                    : String(decoding: raw.dropFirst().dropLast(), as: UTF8.self)
                guard let key else { return true }
                let name = exact ? key.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " ") : key
                guard keys[keys.count - 1].insert(name).inserted else { return true }
            default:
                break
            }
            index += 1
        }
        return false
    }

    static func isBlank(_ data: Data) -> Bool {
        data.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }
    }

    /// Pretty JSON with sorted keys and a final newline. Empty arrays and objects are written as
    /// `[]` and `{}`: a JSON string never holds a raw line break, so only empty containers match.
    static func serialize(_ root: [String: Any]) throws -> Data {
        guard JSONSerialization.isValidJSONObject(root) else { throw CocoaError(.fileWriteUnknown) }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let text = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\\[\\n *\\n *\\]", with: "[]", options: .regularExpression)
            .replacingOccurrences(of: "\\{\\n *\\n *\\}", with: "{}", options: .regularExpression)
        return Data((text + "\n").utf8)
    }

    /// Writes a new file next to `url` with exactly `permissions`, then renames it over `url`.
    /// The file never exists with looser permissions, and a reader sees the old or the new file.
    static func writeAtomically(_ data: Data, to url: URL, permissions: Int) throws {
        let mode = mode_t(permissions & 0o777)
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = Darwin.open(temp.path, O_WRONLY | O_CREAT | O_EXCL, mode)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        var ok = fchmod(fd, mode) == 0
        if ok {
            ok = data.withUnsafeBytes { buffer -> Bool in
                guard let base = buffer.baseAddress else { return true }
                var offset = 0
                while offset < buffer.count {
                    let written = Darwin.write(fd, base + offset, buffer.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        return false
                    }
                    offset += written
                }
                return true
            }
        }
        if ok { ok = fsync(fd) == 0 }
        if Darwin.close(fd) != 0 { ok = false }
        if ok { ok = Darwin.rename(temp.path, url.path) == 0 }
        if !ok {
            Darwin.unlink(temp.path)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
