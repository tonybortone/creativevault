import Foundation

/// Finds and runs the `claude` command line tool. Injectable for tests.
public struct ClaudeCodeCLI: Sendable {
    public var locate: @Sendable () -> URL?
    public var run: @Sendable (_ executable: URL, _ arguments: [String]) -> (status: Int32, output: String)

    public init(
        locate: @escaping @Sendable () -> URL?,
        run: @escaping @Sendable (URL, [String]) -> (status: Int32, output: String)
    ) {
        self.locate = locate
        self.run = run
    }

    /// The tool on this Mac. When `HostInstaller.home` is not the real home (`CREATIVEVAULT_HOME`
    /// in a debug build), the tool is looked for in that home and runs with HOME set to it, so a
    /// test or debug run never finds the real tool there or changes the real `~/.claude.json`.
    public static let live = ClaudeCodeCLI.live(home: { HostInstaller.home })

    /// The tool as `live` finds and runs it, for the home `home` gives each time.
    static func live(home: @escaping @Sendable () -> URL) -> ClaudeCodeCLI {
        ClaudeCodeCLI(
            locate: { ClaudeCodeCLI.locateInstalled(home: home()) },
            run: { executable, arguments in
                let home = home()
                return ClaudeCodeCLI.runTool(executable, arguments, home: isRealHome(home) ? nil : home)
            }
        )
    }

    /// The tool on this Mac, always run with HOME set to `home` and nothing else from this
    /// process's environment. For tests that prove the real tool in a temporary home.
    static func live(home: URL) -> ClaudeCodeCLI {
        ClaudeCodeCLI(
            locate: { ClaudeCodeCLI.locateInstalled(home: ClaudeCodeCLI.realHome) },
            run: { executable, arguments in ClaudeCodeCLI.runTool(executable, arguments, home: home) }
        )
    }

    static var realHome: URL { URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true) }

    static func isRealHome(_ home: URL) -> Bool {
        home.standardizedFileURL.path == realHome.standardizedFileURL.path
    }

    /// Where the installers put `claude`, in the order they are tried.
    static func knownLocations(home: URL) -> [URL] {
        [".local/bin/claude", ".claude/local/claude", ".npm-global/bin/claude"].map { home.appendingPathComponent($0) }
            + ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"].map { URL(fileURLWithPath: $0) }
    }

    /// Where a Node version manager keeps a `claude` installed with `npm install -g`: nvm, fnm,
    /// Volta, Bun, pnpm, mise and asdf, in that order, each with its newest Node first. They set
    /// up their PATH in `.zshrc`, which the login shell below does not read.
    static func versionManagerLocations(home: URL) -> [URL] {
        func newest(_ folder: String, _ inside: String) -> [URL] {
            let base = home.appendingPathComponent(folder, isDirectory: true)
            let versions = ((try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? [])
                .filter { $0.drop { $0 == "v" }.first?.isNumber == true }
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            return versions.map { base.appendingPathComponent($0).appendingPathComponent(inside) }
        }
        func file(_ path: String) -> [URL] { [home.appendingPathComponent(path)] }
        return newest(".nvm/versions/node", "bin/claude")
            + newest("Library/Application Support/fnm/node-versions", "installation/bin/claude")
            + newest(".local/share/fnm/node-versions", "installation/bin/claude")
            + newest(".fnm/node-versions", "installation/bin/claude")
            + file(".volta/bin/claude")
            + file(".bun/bin/claude")
            + file("Library/pnpm/claude")
            + newest(".local/share/mise/installs/node", "bin/claude")
            + file(".local/share/mise/shims/claude")
            + newest(".asdf/installs/nodejs", "bin/claude")
            + file(".asdf/shims/claude")
    }

    /// The first known location with an executable, then the version managers' folders, else
    /// what a login shell finds on its PATH. When `home` is not the real home, the shell runs
    /// with HOME set to it and only the system PATH, so it finds nothing in the real home.
    /// No interactive shell is started: it could wait for input or print a greeting.
    static func locateInstalled(home: URL) -> URL? {
        let places = knownLocations(home: home) + versionManagerLocations(home: home)
        if let found = places.first(where: { AIConnections.isExecutableFile($0.path) }) {
            return found
        }
        var environment: [String: String]?
        if !isRealHome(home) {
            environment = ["HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            for key in ["USER", "LOGNAME", "TMPDIR", "LANG"] {
                if let value = ProcessInfo.processInfo.environment[key] { environment?[key] = value }
            }
        }
        guard let result = ProcessRunner.run(
            URL(fileURLWithPath: "/bin/zsh"), ["-lc", "command -v claude"],
            environment: environment, directory: nil, timeout: 5
        ), !result.timedOut, result.status == 0 else { return nil }
        return pathFromShell(result.output)
    }

    /// The last line a shell printed, when it is an absolute path to an executable file.
    /// An alias or a function (`command -v` prints them too) is not accepted.
    static func pathFromShell(_ output: String) -> URL? {
        guard let line = output.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespaces) })
            .last(where: { !$0.isEmpty }),
            line.hasPrefix("/"),
            AIConnections.isExecutableFile(line)
        else { return nil }
        return URL(fileURLWithPath: line)
    }

    /// Runs the tool with its own folder first on PATH (an npm install may need the `node` next
    /// to it), stdout and stderr merged, for at most 30 seconds. With `home`, the environment is
    /// only HOME, PATH and a few harmless basics.
    static func runTool(_ executable: URL, _ arguments: [String], home: URL?) -> (status: Int32, output: String) {
        let path = ([executable.deletingLastPathComponent().path] + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"])
            .joined(separator: ":")
        let inherited = ProcessInfo.processInfo.environment
        var environment: [String: String]
        if let home {
            environment = ["HOME": home.path, "PATH": path]
            for key in ["USER", "LOGNAME", "TMPDIR", "LANG"] {
                if let value = inherited[key] { environment[key] = value }
            }
        } else {
            environment = inherited
            environment["PATH"] = path
        }
        let timeout: TimeInterval = 30
        guard let result = ProcessRunner.run(executable, arguments, environment: environment, directory: home ?? realHome, timeout: timeout) else {
            return (-1, "it couldn\u{2019}t be started.")
        }
        if result.timedOut {
            return (-1, "it didn\u{2019}t finish within \(Int(timeout)) seconds.\n" + result.output)
        }
        return (result.status, result.output)
    }
}

/// Runs a process with stdout and stderr merged into one text, and a time limit.
enum ProcessRunner {
    struct Result {
        var status: Int32
        var output: String
        var timedOut: Bool
    }

    /// Nil when the process could not start. Output past 64 KB is dropped.
    static func run(
        _ executable: URL,
        _ arguments: [String],
        environment: [String: String]?,
        directory: URL?,
        timeout: TimeInterval
    ) -> Result? {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let directory { process.currentDirectoryURL = directory }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        let output = OutputBuffer()
        let finishedReading = DispatchSemaphore(value: 0)
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                finishedReading.signal()
            } else {
                output.append(chunk)
            }
        }
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return nil
        }

        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if exited.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                exited.wait()
            }
        }
        // The last output arrives just after the exit. A child it left running can keep the
        // pipe open, so wait only a moment for the end.
        if finishedReading.wait(timeout: .now() + 1) == .timedOut {
            pipe.fileHandleForReading.readabilityHandler = nil
        }
        return Result(status: process.terminationStatus, output: output.text, timedOut: timedOut)
    }

    private final class OutputBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private let limit = 65_536

        func append(_ chunk: Data) {
            lock.lock()
            defer { lock.unlock() }
            guard data.count < limit else { return }
            data.append(chunk.prefix(limit - data.count))
        }

        var text: String {
            lock.lock()
            defer { lock.unlock() }
            return String(decoding: data, as: UTF8.self)
        }
    }
}
