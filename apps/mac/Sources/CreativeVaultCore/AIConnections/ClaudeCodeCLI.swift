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
    /// in a debug build), the tool runs with HOME set to it, so a test or debug run never changes
    /// the real `~/.claude.json`.
    public static let live = ClaudeCodeCLI(
        locate: { ClaudeCodeCLI.locateInstalled(home: ClaudeCodeCLI.realHome) },
        run: { executable, arguments in
            let home = HostInstaller.home
            let overridden = home.standardizedFileURL.path != ClaudeCodeCLI.realHome.standardizedFileURL.path
            return ClaudeCodeCLI.runTool(executable, arguments, home: overridden ? home : nil)
        }
    )

    /// The tool on this Mac, always run with HOME set to `home` and nothing else from this
    /// process's environment. For tests that prove the real tool in a temporary home.
    static func live(home: URL) -> ClaudeCodeCLI {
        ClaudeCodeCLI(
            locate: { ClaudeCodeCLI.locateInstalled(home: ClaudeCodeCLI.realHome) },
            run: { executable, arguments in ClaudeCodeCLI.runTool(executable, arguments, home: home) }
        )
    }

    static var realHome: URL { URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true) }

    /// Where the installers put `claude`, in the order they are tried.
    static func knownLocations(home: URL) -> [URL] {
        [".local/bin/claude", ".claude/local/claude", ".npm-global/bin/claude"].map { home.appendingPathComponent($0) }
            + ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"].map { URL(fileURLWithPath: $0) }
    }

    /// The first known location with an executable, else what a login shell finds on its PATH.
    static func locateInstalled(home: URL) -> URL? {
        if let known = knownLocations(home: home).first(where: { AIConnections.isExecutableFile($0.path) }) {
            return known
        }
        guard let result = ProcessRunner.run(
            URL(fileURLWithPath: "/bin/zsh"), ["-lc", "command -v claude"],
            environment: nil, directory: nil, timeout: 5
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
