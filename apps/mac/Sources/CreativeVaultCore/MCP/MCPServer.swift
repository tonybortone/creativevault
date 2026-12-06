import Foundation

/// The CreativeVault MCP server (docs/spec.md section 6): JSON RPC 2.0, one message per line,
/// over standard input and output, the way the MCP SDK's stdio transport speaks it. AI apps
/// start `creativevault-mcp` and call its five tools to read the library. It only reads.
///
/// Requests are answered one at a time, in order. A line that is not a valid message (not
/// JSON, a batch, another `jsonrpc`, an `id` of null, a response) gets no reply, as with the
/// SDK, and the next line is read.
public final class MCPServer {
    /// What the server reads: where the library is (asked again on every tool call), how to
    /// tell files not on this Mac yet apart, and where the library lives.
    public struct Environment: Sendable {
        public var locator: MCPLibraryLocator
        public var probe: any CloudFileProbe
        /// Nil: `LibraryLocation.of(root)`.
        public var location: @Sendable (URL) -> LibraryLocation?

        public init(
            locator: MCPLibraryLocator,
            probe: any CloudFileProbe = SystemCloudFileProbe.shared,
            location: @escaping @Sendable (URL) -> LibraryLocation? = { _ in nil }
        ) {
            self.locator = locator
            self.probe = probe
            self.location = location
        }

        /// The helper as AI apps run it, with the folder given by `--library`, if any.
        public static func live(library: String?) -> Environment {
            Environment(locator: MCPLibraryLocator(argument: library))
        }
    }

    public static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    public static let serverName = "creativevault"

    static let instructions =
        "CreativeVault is the user's library of saved website sections, images, motion, colours, fonts, prompts, code, boards and notes, grouped in spaces. "
        + "To take inspiration from a whole space (a project's references), call list_spaces, then get_space, and keep calling get_space with the offset it gives until you have seen every save. "
        + "Each save comes with its exact HTML, CSS, colours, fonts and motion timings as text, and its picture. Use get_save for the full code of one save."

    let environment: Environment

    public init(environment: Environment) {
        self.environment = environment
    }

    // MARK: Serving

    /// Reads lines until there are none, answering each request with one line. Stops early
    /// when a reply cannot be written (the AI app has gone).
    public func serve(read: () -> String?, write: (String) -> Bool) {
        while let line = read() {
            // Files read for one request (a book's highlights, pictures) are freed before the
            // next: an AI app may keep the helper running all day.
            let reply = autoreleasepool { handle(line: line) }
            guard let reply else { continue }
            if !write(reply) { return }
        }
    }

    /// The reply to one line of input, as one line of compact JSON without the newline, or
    /// nil when there is nothing to answer.
    public func handle(line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let message = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8), options: [.fragmentsAllowed]),
              let reply = handle(message: message),
              let data = try? JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    func handle(message: Any) -> [String: Any]? {
        guard let object = message as? [String: Any],
              object["jsonrpc"] as? String == "2.0",
              let method = object["method"] as? String else { return nil }
        // A notification: nothing to answer. notifications/cancelled has nothing to stop,
        // since each request is answered before the next is read.
        guard object.keys.contains("id") else { return nil }
        guard let id = Self.validID(object["id"]) else { return nil }
        let params = object["params"]
        if let params, !(params is [String: Any]), !(params is NSNull) {
            return Self.error(id, code: -32602, message: "Invalid params: params must be an object.")
        }
        let values = params as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            guard let version = values["protocolVersion"] as? String else {
                return Self.error(id, code: -32602, message: "Invalid params: protocolVersion must be a string.")
            }
            for key in ["capabilities", "clientInfo"] where values[key] != nil && !(values[key] is [String: Any]) {
                return Self.error(id, code: -32602, message: "Invalid params: \(key) must be an object.")
            }
            return Self.result(id, initialize(version))
        case "ping":
            return Self.result(id, [:])
        case "tools/list":
            return Self.result(id, ["tools": Self.tools])
        case "tools/call":
            guard let name = values["name"] as? String else {
                return Self.error(id, code: -32602, message: "Invalid params: name must be a string.")
            }
            return Self.result(id, call(name, arguments: values["arguments"]))
        default:
            return Self.error(id, code: -32601, message: "Method not found")
        }
    }

    /// A string, or a whole number. Null, true, 1.5 and the rest are not ids.
    static func validID(_ value: Any?) -> Any? {
        if let string = value as? String { return string }
        guard let number = value as? NSNumber, !isBoolean(number) else { return nil }
        let double = number.doubleValue
        return double.isFinite && double == double.rounded() ? number : nil
    }

    static func isBoolean(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    static func result(_ id: Any, _ result: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func error(_ id: Any, code: Int, message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
    }

    func initialize(_ requested: String) -> [String: Any] {
        [
            "protocolVersion": Self.protocolVersions.contains(requested) ? requested : Self.protocolVersions[0],
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": Self.serverName, "title": "CreativeVault", "version": AppVersion.current],
            "instructions": Self.instructions,
        ]
    }

    // MARK: Tools

    func call(_ name: String, arguments: Any?) -> [String: Any] {
        let call: MCPToolCall
        do {
            call = try Self.parse(name, arguments: arguments)
        } catch let error as MCPCallError {
            return Self.failure(error.message)
        } catch {
            return Self.failure("\(error)")
        }
        let root = environment.locator.root()
        guard MCPLibrary.exists(at: root) else {
            return Self.failure("No CreativeVault library at \(root.path). Open CreativeVault and finish its setup, or start the server with --library set to your library folder.")
        }
        let library = MCPLibrary(root: root, probe: environment.probe, location: environment.location(root))
        return ["content": MCPTools(library: library).run(call).map(\.json)]
    }

    static func failure(_ text: String) -> [String: Any] {
        ["content": [MCPContent.text(text).json], "isError": true]
    }

    struct MCPCallError: Error {
        var message: String
    }

    /// Checks a call's tool and arguments. Arguments a tool does not take are ignored; null
    /// counts as left out.
    static func parse(_ name: String, arguments: Any?) throws -> MCPToolCall {
        guard ["list_spaces", "list_sites", "search_saves", "get_save", "get_space"].contains(name) else {
            throw MCPCallError(message: "Unknown tool \(name).")
        }
        var values: [String: Any] = [:]
        if let arguments, !(arguments is NSNull) {
            guard let object = arguments as? [String: Any] else { throw invalid(name, "arguments must be an object.") }
            values = object.filter { !($0.value is NSNull) }
        }
        switch name {
        case "list_spaces":
            return .listSpaces
        case "list_sites":
            return .listSites
        case "search_saves":
            let query = try text(values, "query", tool: name)
            var kind: SaveKind?
            if let value = values["kind"] {
                guard let raw = value as? String, let known = SaveKind.allCases.first(where: { $0.rawValue == raw }) else {
                    throw invalid(name, "kind must be one of \(SaveKind.allCases.map(\.rawValue).joined(separator: ", ")).")
                }
                kind = known
            }
            return .searchSaves(
                query: query ?? "",
                kind: kind,
                space: try text(values, "space", tool: name, required: false),
                site: try text(values, "site", tool: name, required: false),
                limit: try whole(values, "limit", tool: name, from: 1, to: MCPTools.searchMax) ?? MCPTools.search
            )
        case "get_save":
            return .getSave(id: try text(values, "id", tool: name) ?? "")
        default:
            return .getSpace(
                space: try text(values, "space", tool: name) ?? "",
                offset: try whole(values, "offset", tool: name, from: 0, to: nil) ?? 0,
                limit: try whole(values, "limit", tool: name, from: 1, to: MCPTools.pageMax) ?? MCPTools.page,
                code: try flag(values, "code", tool: name) ?? true,
                pictures: try flag(values, "pictures", tool: name) ?? true
            )
        }
    }

    static func invalid(_ tool: String, _ problem: String) -> MCPCallError {
        MCPCallError(message: "Invalid arguments for \(tool): \(problem)")
    }

    static func text(_ values: [String: Any], _ key: String, tool: String, required: Bool = true) throws -> String? {
        guard let value = values[key] else {
            if required { throw invalid(tool, "\(key) is required.") }
            return nil
        }
        guard let string = value as? String else { throw invalid(tool, "\(key) must be text.") }
        return string
    }

    static func whole(_ values: [String: Any], _ key: String, tool: String, from low: Int, to high: Int?) throws -> Int? {
        guard let value = values[key] else { return nil }
        let range = high.map { "from \(low) to \($0)" } ?? "of \(low) or more"
        guard let number = value as? NSNumber, !isBoolean(number) else { throw invalid(tool, "\(key) must be a whole number \(range).") }
        let double = number.doubleValue
        guard double.isFinite, double == double.rounded(), double >= Double(low), high.map({ double <= Double($0) }) ?? true,
              let whole = Int(exactly: double) else {
            throw invalid(tool, "\(key) must be a whole number \(range).")
        }
        return whole
    }

    static func flag(_ values: [String: Any], _ key: String, tool: String) throws -> Bool? {
        guard let value = values[key] else { return nil }
        guard isBoolean(value), let number = value as? NSNumber else { throw invalid(tool, "\(key) must be true or false.") }
        return number.boolValue
    }

    // MARK: Tool list

    static let annotations: [String: Any] = ["readOnlyHint": true, "destructiveHint": false, "openWorldHint": false]

    static func schema(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
        var schema: [String: Any] = ["type": "object", "properties": properties]
        if !required.isEmpty { schema["required"] = required }
        return schema
    }

    static func tool(_ name: String, _ title: String, _ description: String, _ inputSchema: [String: Any]) -> [String: Any] {
        ["name": name, "title": title, "description": description, "inputSchema": inputSchema, "annotations": annotations]
    }

    static let tools: [[String: Any]] = [
        tool(
            "list_spaces", "List spaces",
            "The spaces (folders of saves) in the library, with how many saves each has.",
            schema([:])
        ),
        tool(
            "list_sites", "List websites",
            "The websites saves come from, one per main site (designnotes.substack.com counts as substack.com), with counts.",
            schema([:])
        ),
        tool(
            "search_saves", "Search saves",
            "Find saves by words in their title, note, address, space, fonts or colours. Returns titles, ids, spaces and sources; get_save gives the full save.",
            schema([
                "query": ["type": "string", "description": "Words to find. Empty lists every save that passes the filters."],
                "kind": ["type": "string", "enum": SaveKind.allCases.map(\.rawValue), "description": "Only this kind of save."],
                "space": ["type": "string", "description": "Only this space, by name or folder."],
                "site": ["type": "string", "description": "Only saves from this website (its main site)."],
                "limit": ["type": "integer", "minimum": 1, "maximum": MCPTools.searchMax, "description": "How many to list. Default \(MCPTools.search)."],
            ], required: ["query"])
        ),
        tool(
            "get_save", "Get a save",
            "One save in full: its Copy for AI text (HTML and CSS, prompt, code or note), colours, fonts, motion, size, file paths, and up to \(MCPTools.savePictures) pictures.",
            schema(["id": ["type": "string", "description": "The save id, from search_saves or get_space."]], required: ["id"])
        ),
        tool(
            "get_space", "Get a whole space",
            "Everything in one space, to take inspiration from all of it at once. The first call starts with what the space shares (palette, fonts, easings, durations, sites), "
                + "then each save with its text and picture, up to \(MCPTools.page) saves per call. Call again with the offset it gives until every save is seen.",
            schema([
                "space": ["type": "string", "description": "The space name or folder, from list_spaces."],
                "offset": ["type": "integer", "minimum": 0, "description": "Where to start, from the previous call. Default 0."],
                "limit": ["type": "integer", "minimum": 1, "maximum": MCPTools.pageMax, "description": "Saves per call. Default \(MCPTools.page)."],
                "code": ["type": "boolean", "description": "Include HTML and CSS, each cut to \(MCPTools.spaceCode) characters. Default true."],
                "pictures": ["type": "boolean", "description": "Include one picture per save. Default true."],
            ], required: ["space"])
        ),
    ]
}
