import Foundation
import Testing
@testable import CreativeVaultCore

/// The protocol, as the MCP SDK's stdio transport speaks it (DESIGN, Protocol).
@Suite("MCP protocol")
struct MCPProtocolTests {
    let fixture: MCPFixture
    let server: MCPServer

    init() throws {
        fixture = try MCPFixture()
        server = fixture.server()
    }

    func initialize(_ version: Any) throws -> [String: Any] {
        let reply = try #require(try server.request([
            "jsonrpc": "2.0", "id": 0, "method": "initialize",
            "params": ["protocolVersion": version, "capabilities": [:], "clientInfo": ["name": "test", "version": "1"]],
        ]))
        return try #require(reply["result"] as? [String: Any])
    }

    @Test("initialize: the client's version when supported, else the latest; tools only")
    func negotiation() throws {
        for version in MCPServer.protocolVersions {
            #expect(try initialize(version)["protocolVersion"] as? String == version)
        }
        #expect(try initialize("1999-01-01")["protocolVersion"] as? String == "2025-11-25")
        #expect(try initialize("2024-10-07")["protocolVersion"] as? String == "2025-11-25")
        let result = try initialize("2025-06-18")
        #expect((result["capabilities"] as? [String: Any])?.keys.sorted() == ["tools"])
        #expect(((result["capabilities"] as? [String: Any])?["tools"] as? [String: Any])?["listChanged"] as? Bool == false)
        let info = try #require(result["serverInfo"] as? [String: Any])
        #expect(info["name"] as? String == "creativevault")
        #expect(info["title"] as? String == "CreativeVault")
        #expect(info["version"] as? String == AppVersion.current)
        #expect((result["instructions"] as? String)?.hasPrefix("CreativeVault is the user's library") == true)
    }

    @Test("initialize without a protocol version is invalid params")
    func badInitialize() throws {
        for params in [[:], ["protocolVersion": 5]] as [[String: Any]] {
            let reply = try #require(try server.request(["jsonrpc": "2.0", "id": "c", "method": "initialize", "params": params]))
            #expect((reply["error"] as? [String: Any])?["code"] as? Int == -32602)
            #expect(reply["id"] as? String == "c")
        }
        let reply = try #require(try server.request(["jsonrpc": "2.0", "id": 1, "method": "initialize"]))
        #expect((reply["error"] as? [String: Any])?["code"] as? Int == -32602)
    }

    @Test("tools/list: five read only tools with their schemas")
    func toolsList() throws {
        let reply = try #require(try server.request(["jsonrpc": "2.0", "id": 3, "method": "tools/list", "params": ["cursor": "abc"]]))
        let tools = try #require((reply["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(tools.compactMap { $0["name"] as? String } == ["list_spaces", "list_sites", "search_saves", "get_save", "get_space"])
        for tool in tools {
            #expect(tool["title"] is String && tool["description"] is String)
            let annotations = try #require(tool["annotations"] as? [String: Any])
            #expect(annotations["readOnlyHint"] as? Bool == true)
            #expect(annotations["destructiveHint"] as? Bool == false)
            #expect(annotations["openWorldHint"] as? Bool == false)
            #expect((tool["inputSchema"] as? [String: Any])?["type"] as? String == "object")
        }
        let space = try #require(tools.last?["inputSchema"] as? [String: Any])
        #expect(space["required"] as? [String] == ["space"])
        let properties = try #require(space["properties"] as? [String: [String: Any]])
        #expect(properties["limit"]?["type"] as? String == "integer")
        #expect(properties["limit"]?["minimum"] as? Int == 1)
        #expect(properties["limit"]?["maximum"] as? Int == 25)
        #expect(properties["offset"]?["minimum"] as? Int == 0)
        #expect(properties["code"]?["type"] as? String == "boolean")
        let search = try #require((tools[2]["inputSchema"] as? [String: Any])?["properties"] as? [String: [String: Any]])
        #expect((search["kind"]?["enum"] as? [String])?.count == 15)
        #expect(search["limit"]?["maximum"] as? Int == 100)
        #expect((tools[0]["inputSchema"] as? [String: Any])?["required"] == nil)
    }

    @Test("ping answers {}; notifications get no answer")
    func pingAndNotifications() throws {
        let ping = try #require(try server.request(["jsonrpc": "2.0", "id": 2, "method": "ping"]))
        #expect((ping["result"] as? [String: Any])?.isEmpty == true)
        #expect(try server.request(["jsonrpc": "2.0", "id": 2, "method": "ping", "params": [:]])?["result"] != nil)
        #expect(try server.request(["jsonrpc": "2.0", "method": "notifications/initialized"]) == nil)
        #expect(try server.request(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": 9]]) == nil)
        #expect(try server.request(["jsonrpc": "2.0", "method": "notifications/whatever"]) == nil)
    }

    @Test("an unknown method is -32601 Method not found")
    func unknownMethod() throws {
        for method in ["foo/bar", "resources/list", "prompts/list", "logging/setLevel"] {
            let reply = try #require(try server.request(["jsonrpc": "2.0", "id": 30, "method": method]))
            let error = try #require(reply["error"] as? [String: Any])
            #expect(error["code"] as? Int == -32601)
            #expect(error["message"] as? String == "Method not found")
            #expect(reply["result"] == nil)
        }
    }

    @Test("lines that are not requests get no reply, and serving goes on")
    func invalidLines() {
        for line in [
            "this is not json", "", "   ", "[]", #"[{"jsonrpc":"2.0","id":1,"method":"ping"}]"#,
            #"{"jsonrpc":"1.0","id":1,"method":"ping"}"#, #"{"id":1,"method":"ping"}"#,
            #"{"jsonrpc":"2.0","id":null,"method":"ping"}"#, #"{"jsonrpc":"2.0","id":true,"method":"ping"}"#,
            #"{"jsonrpc":"2.0","id":1.5,"method":"ping"}"#, #"{"jsonrpc":"2.0","id":41,"result":{}}"#,
            #"{"jsonrpc":"2.0","id":42,"error":{"code":1,"message":"x"}}"#, "42", #""text""#,
        ] {
            #expect(server.handle(line: line) == nil, "\(line)")
        }
        #expect(server.handle(line: #"{"jsonrpc":"2.0","id":7,"method":"ping"}"# + "\r") == #"{"id":7,"jsonrpc":"2.0","result":{}}"#)
    }

    @Test("ids come back exactly as sent")
    func ids() throws {
        #expect(try server.request(["jsonrpc": "2.0", "id": "abc-1", "method": "ping"])?["id"] as? String == "abc-1")
        #expect(try server.request(["jsonrpc": "2.0", "id": 0, "method": "ping"])?["id"] as? Int == 0)
        #expect(try server.request(["jsonrpc": "2.0", "id": 9_007_199_254_740_991, "method": "ping"])?["id"] as? Int == 9_007_199_254_740_991)
        #expect(server.handle(line: #"{"jsonrpc":"2.0","id":"7","method":"ping"}"#)?.contains(#""id":"7""#) == true)
    }

    @Test("tools/call: results, errors as results, and invalid params")
    func toolsCall() throws {
        let ok = try #require(try server.request(["jsonrpc": "2.0", "id": 11, "method": "tools/call", "params": ["name": "list_spaces", "arguments": [:]]]))
        let result = try #require(ok["result"] as? [String: Any])
        #expect(result["isError"] == nil)
        #expect(((result["content"] as? [[String: Any]])?.first?["text"] as? String)?.hasPrefix("- Inspiration") == true)
        #expect(try server.request(["jsonrpc": "2.0", "id": 12, "method": "tools/call", "params": ["name": "list_sites"]])?["result"] != nil)

        let noName = try #require(try server.request(["jsonrpc": "2.0", "id": 17, "method": "tools/call", "params": ["arguments": [:]]]))
        #expect((noName["error"] as? [String: Any])?["code"] as? Int == -32602)
        let noParams = try #require(try server.request(["jsonrpc": "2.0", "id": 18, "method": "tools/call"]))
        #expect((noParams["error"] as? [String: Any])?["code"] as? Int == -32602)

        let cases: [(String, Any, String)] = [
            ("nope", [:] as [String: Any], "Unknown tool nope."),
            ("get_save", [:] as [String: Any], "Invalid arguments for get_save: id is required."),
            ("get_save", ["id": 5], "Invalid arguments for get_save: id must be text."),
            ("get_space", ["space": "x", "limit": "3"], "Invalid arguments for get_space: limit must be a whole number from 1 to 25."),
            ("get_space", ["space": "x", "limit": 26], "Invalid arguments for get_space: limit must be a whole number from 1 to 25."),
            ("get_space", ["space": "x", "limit": 2.5], "Invalid arguments for get_space: limit must be a whole number from 1 to 25."),
            ("get_space", ["space": "x", "limit": true], "Invalid arguments for get_space: limit must be a whole number from 1 to 25."),
            ("get_space", ["space": "x", "offset": -1], "Invalid arguments for get_space: offset must be a whole number of 0 or more."),
            ("get_space", ["space": "x", "code": "yes"], "Invalid arguments for get_space: code must be true or false."),
            ("get_space", ["space": "x", "pictures": 1], "Invalid arguments for get_space: pictures must be true or false."),
            ("search_saves", ["query": "x", "kind": "gif"], "Invalid arguments for search_saves: kind must be one of section, image, icon, font, colours, link, page, motion, post, video, prompt, code, board, note, book."),
            ("search_saves", ["query": "x", "limit": 0], "Invalid arguments for search_saves: limit must be a whole number from 1 to 100."),
            ("search_saves", ["kind": "motion"], "Invalid arguments for search_saves: query is required."),
            ("list_spaces", [1, 2], "Invalid arguments for list_spaces: arguments must be an object."),
        ]
        for (name, arguments, message) in cases {
            let reply = try #require(try server.request(["jsonrpc": "2.0", "id": 16, "method": "tools/call", "params": ["name": name, "arguments": arguments]]))
            let result = try #require(reply["result"] as? [String: Any], "\(name) is a result, not a JSON RPC error")
            #expect(result["isError"] as? Bool == true)
            #expect((result["content"] as? [[String: Any]])?.first?["text"] as? String == message)
        }

        // Arguments a tool does not take are ignored, and null counts as left out.
        let extra = server.tool("search_saves", ["query": "hero", "zzz": 1, "limit": NSNull()])
        #expect(!extra.isError && extra.texts.contains("id 01A"))
    }

    @Test("serve answers line by line and stops when the input ends")
    func serve() {
        var input = [
            #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}"#,
            #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
            "not json",
            #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_save","arguments":{"id":"01A"}}}"#,
        ][...]
        var output: [String] = []
        server.serve(read: { input.popFirst() }, write: { output.append($0); return true })
        #expect(output.count == 2)
        #expect(output.allSatisfy { !$0.contains("\n") }, "one line each")
        #expect(output[1].contains(#""mimeType":"image/png""#))
        #expect(output[1].contains("Source: https://linear.app/"))
    }
}

/// The helper never changes the library or the app's files (DESIGN, Strictly read only).
@Suite("MCP read only")
struct MCPReadOnlyTests {
    struct Entry: Hashable {
        var path: String
        var size: Int
        var modified: Date?
    }

    static func tree(_ root: URL) -> Set<Entry> {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        var entries: Set<Entry> = []
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return [] }
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: Set(keys))
            let path = String(url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count))
            entries.insert(Entry(path: path, size: values?.fileSize ?? -1, modified: values?.contentModificationDate))
        }
        return entries
    }

    @Test("a whole session of every tool leaves the library and the support folder as they were")
    func readOnly() throws {
        let temp = try TempLibrary()
        let fixture = try MCPFixture()
        // The Node server's library inside the sample library, with a big picture and a folder.
        try FileManager.default.copyItem(at: fixture.root.appendingPathComponent("spaces/inspiration"), to: temp.root.appendingPathComponent("spaces/mcp"))
        let big = temp.root.appendingPathComponent("spaces/mcp/2026-11-13-linear-hero-01A/screenshot.png")
        try Pictures.make(width: 2400, height: 1800).write(to: big)
        try Data(#"{"libraryPath":"\#(temp.root.path)"}"#.utf8).write(to: temp.support.appendingPathComponent("config.json"))

        let libraryBefore = Self.tree(temp.root)
        let supportBefore = Self.tree(temp.support)
        #expect(libraryBefore.count > 20)

        let server = MCPServer(environment: .init(
            locator: MCPLibraryLocator(argument: nil, environment: { [:] }, configURL: temp.support.appendingPathComponent("config.json")),
            probe: SystemCloudFileProbe.shared,
            location: { _ in nil }
        ))
        let spaces = server.tool("list_spaces").texts
        #expect(spaces.contains("(folder mcp): 3 saves"))
        _ = server.tool("list_sites")
        let ids = server.tool("search_saves", ["query": "", "limit": 100]).texts
            .components(separatedBy: " · id ").dropFirst().compactMap { $0.components(separatedBy: " ").first }
        #expect(ids.count > 10)
        for id in ids { _ = server.tool("get_save", ["id": id]) }
        for folder in ["inspiration", "motion", "clients", "brand-designcheer", "type-studies", "mcp"] {
            var offset = 0
            for _ in 0..<10 {
                let page = server.tool("get_space", ["space": folder, "offset": offset, "limit": 2]).texts
                guard let range = page.range(of: "again with offset ") else { break }
                offset = Int(page[range.upperBound...].prefix { $0.isNumber }) ?? 0
            }
        }
        let hero = server.tool("get_save", ["id": "01A"])
        #expect(hero.images.first?["mimeType"] as? String == "image/jpeg", "the big screenshot is drawn again")
        _ = server.handle(line: #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)

        #expect(Self.tree(temp.root) == libraryBefore)
        #expect(Self.tree(temp.support) == supportBefore)
    }
}

/// Runs the real `creativevault-mcp` binary over pipes, the way an AI app does.
@Suite("MCP helper executable")
struct MCPExecutableTests {
    static let binary = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent(".build/debug/creativevault-mcp")

    @Test("answers initialize, tools/list and tools/call on stdout, one line each", .enabled(if: FileManager.default.isExecutableFile(atPath: binary.path)))
    func endToEnd() throws {
        let fixture = try MCPFixture()
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = ["--library", fixture.root.path]
        process.environment = ["CREATIVEVAULT_SUPPORT_DIR": fixture.support.path, "CREATIVEVAULT_HOME": fixture.temp.base.path]
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()

        let lines = [
            #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"1"}}}"#,
            #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
            #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#,
            #"{"jsonrpc":"2.0","id":"two","method":"tools/call","params":{"name":"get_space","arguments":{"space":"Inspiration"}}}"#,
        ]
        input.fileHandleForWriting.write(Data((lines.joined(separator: "\n") + "\n").utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let replies = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(replies.count == 4, "three replies, each ending in a newline")
        #expect(replies.last == "")
        let initialize = try Sample.jsonObject(Data(replies[0].utf8))
        #expect(initialize["id"] as? Int == 0)
        #expect((initialize["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-06-18")
        let list = try Sample.jsonObject(Data(replies[1].utf8))
        #expect(((list["result"] as? [String: Any])?["tools"] as? [Any])?.count == 5)
        let space = try Sample.jsonObject(Data(replies[2].utf8))
        #expect(space["id"] as? String == "two")
        let reply = MCPReply(object: try #require(space["result"] as? [String: Any]))
        #expect(reply.texts.contains("# Space: Inspiration"))
        #expect(reply.images.count == 2)
        #expect(process.terminationStatus == 0)
        #expect(errors.fileHandleForReading.readDataToEndOfFile().isEmpty, "nothing on stderr")
        #expect((try? FileManager.default.contentsOfDirectory(atPath: fixture.support.path))?.isEmpty == true, "no file is written")
    }

    @Test("--version prints one line for check-distribution.sh", .enabled(if: FileManager.default.isExecutableFile(atPath: binary.path)))
    func version() throws {
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = ["--version"]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(String(decoding: data, as: UTF8.self) == "creativevault-mcp, version \(AppVersion.current)\n")
        #expect(process.terminationStatus == 0)
    }

    @Test("an unknown option fails on stderr, never on stdout", .enabled(if: FileManager.default.isExecutableFile(atPath: binary.path)))
    func unknownOption() throws {
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = ["--nope"]
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(data.isEmpty)
        #expect(process.terminationStatus != 0)
        #expect(!errors.fileHandleForReading.readDataToEndOfFile().isEmpty)
    }
}
