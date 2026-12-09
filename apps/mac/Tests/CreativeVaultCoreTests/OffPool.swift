import Foundation

/// Work that waits on something outside Swift concurrency: a child process, a semaphore, a
/// picture or video codec. Swift Testing runs tests on the cooperative pool, one thread per
/// core: three on GitHub's Mac. A test that blocks one of those threads holds it from every
/// other test; once all of them wait, the whole run stops, and no time limit can fire, since a
/// time limit needs a free thread too. So such work runs on a thread of its own, and the test
/// waits for it, at most `seconds`, without holding a thread of the pool.
enum OffPool {
    struct TimedOut: Error, CustomStringConvertible {
        let seconds: TimeInterval
        var description: String { "still running after \(Int(seconds)) seconds" }
    }

    /// The result of `work`, run on a new thread. After `seconds` this throws `TimedOut`, and
    /// the thread is left to end on its own.
    static func run<T: Sendable>(seconds: TimeInterval = 60, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        let reply = Reply<T>()
        return try await withCheckedThrowingContinuation { continuation in
            reply.wait(with: continuation)
            let thread = Thread { reply.send(Result { try work() }) }
            // The main thread's 8 MB, room to decode a large picture.
            thread.stackSize = 8 << 20
            thread.start()
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
                reply.send(.failure(TimedOut(seconds: seconds)))
            }
        }
    }

    /// Resumes the waiting test once: with the result, or with the time out if it comes first.
    private final class Reply<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, any Error>?

        func wait(with continuation: CheckedContinuation<T, any Error>) {
            lock.withLock { self.continuation = continuation }
        }

        func send(_ result: Result<T, any Error>) {
            let waiting = lock.withLock { () -> CheckedContinuation<T, any Error>? in
                defer { continuation = nil }
                return continuation
            }
            waiting?.resume(with: result)
        }
    }
}

/// A child process run to its end off the pool, the way an AI app or Chrome runs a helper.
/// Its stdin gets `input` and is then closed; with no input it reads an empty file, so a child
/// that waits for the end of its input never waits on the test. Stdout and stderr are read while
/// it runs, so neither pipe fills up, and a child still running after `seconds` is stopped.
struct ChildRun: Sendable {
    var status: Int32
    var stdout: Data
    var stderr: Data
    var timedOut: Bool

    var output: String { String(decoding: stdout, as: UTF8.self) }

    static func run(
        _ executable: URL,
        _ arguments: [String] = [],
        environment: [String: String]? = nil,
        input: Data? = nil,
        errorsToOutput: Bool = false,
        seconds: TimeInterval = 60
    ) async throws -> ChildRun {
        try await OffPool.run(seconds: seconds + 15) {
            try runHere(executable, arguments, environment: environment, input: input, errorsToOutput: errorsToOutput, seconds: seconds)
        }
    }

    private static func runHere(
        _ executable: URL,
        _ arguments: [String],
        environment: [String: String]?,
        input: Data?,
        errorsToOutput: Bool,
        seconds: TimeInterval
    ) throws -> ChildRun {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        let output = Pipe()
        let errors = errorsToOutput ? output : Pipe()
        let stdin = input == nil ? nil : Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = stdin ?? FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()

        let reading = DispatchGroup()
        let out = Collected()
        let err = Collected()
        out.read(output.fileHandleForReading, in: reading)
        if !errorsToOutput { err.read(errors.fileHandleForReading, in: reading) }
        if let stdin, let input {
            let handle = stdin.fileHandleForWriting
            // A child that exits without reading gives an error here, not a SIGPIPE that would end the tests.
            _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
            DispatchQueue.global().async {
                try? handle.write(contentsOf: input)
                try? handle.close()
            }
        }

        var timedOut = false
        if exited.wait(timeout: .now() + seconds) == .timedOut {
            timedOut = true
            process.terminate()
            if exited.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 2)
            }
        }
        // The last output arrives just after the exit; a child it left running may keep a pipe
        // open, so the end of the output is waited for only a moment.
        _ = reading.wait(timeout: .now() + 5)
        return ChildRun(
            status: process.isRunning ? -1 : process.terminationStatus,
            stdout: out.data,
            stderr: err.data,
            timedOut: timedOut
        )
    }

    /// One pipe read to its end on a thread of Dispatch's own, never one of the pool.
    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var bytes = Data()

        var data: Data { lock.withLock { bytes } }

        func read(_ handle: FileHandle, in group: DispatchGroup) {
            group.enter()
            DispatchQueue.global().async {
                let all = handle.readDataToEndOfFile()
                self.lock.withLock { self.bytes = all }
                group.leave()
            }
        }
    }
}
