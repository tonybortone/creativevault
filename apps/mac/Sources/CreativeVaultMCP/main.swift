// creativevault-mcp: the CreativeVault MCP server, for AI apps such as Claude and Cursor.
//
// An AI app starts it and talks MCP over standard input and output, one JSON message per
// line. It only reads the library. Usage outside an AI app:
//   creativevault-mcp --library <folder>   read this library folder
//   creativevault-mcp --version
//   creativevault-mcp --help
import CreativeVaultCore
import Foundation

let usage = """
creativevault-mcp lets an AI app read your CreativeVault library. It only reads.
Add it to an AI app in CreativeVault, Settings › AI apps.

Usage:
  creativevault-mcp                     serve MCP on standard input and output
  creativevault-mcp --library <folder>  read this library folder
  creativevault-mcp --version           print the version
  creativevault-mcp --help              print this help

Without --library it reads the folder in CREATIVEVAULT_LIBRARY, else the library
picked in the app, else iCloud Drive › CreativeVault.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("creativevault-mcp: \(message)\n".utf8))
    exit(64)
}

var library: String?
var arguments = Array(CommandLine.arguments.dropFirst())[...]
while let argument = arguments.popFirst() {
    switch argument {
    case "--version":
        // scripts/check-distribution.sh reads this line.
        print("creativevault-mcp, version \(AppVersion.current)")
        exit(0)
    case "--help", "-h":
        print(usage)
        exit(0)
    case "--library":
        guard let path = arguments.popFirst(), !path.isEmpty else { fail("give the library folder after --library.") }
        library = path
    case _ where argument.hasPrefix("--library="):
        let path = String(argument.dropFirst("--library=".count))
        guard !path.isEmpty else { fail("give the library folder after --library.") }
        library = path
    default:
        fail("unknown option \(argument). See creativevault-mcp --help.")
    }
}

// An AI app that quits closes the pipe: a failed write ends the server, never a crash.
signal(SIGPIPE, SIG_IGN)
let server = MCPServer(environment: .live(library: library))
server.serve(
    read: { readLine(strippingNewline: true) },
    write: { line in
        do {
            try FileHandle.standardOutput.write(contentsOf: Data((line + "\n").utf8))
            return true
        } catch {
            return false
        }
    }
)
exit(0)
