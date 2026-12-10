import Foundation

/// What a command printed and how it ended.
struct CLIResult: Sendable {
    let status: Int32
    let stdout: Data
    let stderr: Data
    let timedOut: Bool

    var output: String { String(decoding: stdout, as: UTF8.self) }
    var errorOutput: String { String(decoding: stderr, as: UTF8.self) }
}

/// Runs a provider's own command-line tool (Amp, Antigravity) so AAYRA never reads its credential store.
/// Both outputs are drained at the same time, so a chatty tool can't block on a full pipe, and kept up to
/// `maxBytes` each. A tool still running at the deadline is killed.
enum CLIRunner {
    /// The first candidate that exists and is executable.
    static func executable(_ candidates: [URL]) -> URL? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// A GUI app starts with a minimal PATH; a Node-based tool needs `node` from the usual install places.
    static func searchPath(for executable: URL) -> String {
        var folders = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        var seen = Set<String>()
        folders = folders.filter { seen.insert($0).inserted }
        return folders.joined(separator: ":")
    }

    static func run(
        _ executable: URL, arguments: [String], extraEnvironment: [String: String] = [:],
        timeout: TimeInterval, maxBytes: Int = 1_000_000
    ) async -> CLIResult? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(
                    returning: runBlocking(
                        executable, arguments: arguments, extraEnvironment: extraEnvironment, timeout: timeout,
                        maxBytes: maxBytes))
            }
        }
    }

    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var exited = false
        private var killed = false

        func markExited() { lock.withLock { exited = true } }

        /// Kills the process unless it has already exited, so a recycled pid is never signalled.
        func kill(_ pid: pid_t) {
            lock.withLock {
                guard !exited else { return }
                killed = true
                Darwin.kill(pid, SIGKILL)
            }
        }

        var wasKilled: Bool { lock.withLock { killed } }
    }

    private final class Buffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        /// Reads to end of file, keeping the first `limit` bytes and discarding the rest.
        func drain(_ handle: FileHandle, limit: Int) {
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                lock.withLock {
                    if data.count < limit { data.append(chunk.prefix(limit - data.count)) }
                }
            }
        }

        var value: Data { lock.withLock { data } }
    }

    private static func runBlocking(
        _ executable: URL, arguments: [String], extraEnvironment: [String: String], timeout: TimeInterval, maxBytes: Int
    ) -> CLIResult? {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchPath(for: executable)
        environment.merge(extraEnvironment) { _, new in new }
        process.environment = environment
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = stderr
        let out = Buffer()
        let err = Buffer()
        let readers = DispatchGroup()
        for (pipe, buffer) in [(stdout, out), (stderr, err)] {
            let handle = pipe.fileHandleForReading
            DispatchQueue.global(qos: .utility).async(group: readers) { buffer.drain(handle, limit: maxBytes) }
        }
        let state = State()
        process.terminationHandler = { _ in state.markExited() }
        do {
            try process.run()
        } catch {
            // Close our write ends so the readers see end of file and finish.
            try? stdout.fileHandleForWriting.close()
            try? stderr.fileHandleForWriting.close()
            return nil
        }
        let pid = process.processIdentifier
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) { state.kill(pid) }
        process.waitUntilExit()
        state.markExited()
        // A child the tool started may still hold the pipes open; don't wait on it for long.
        _ = readers.wait(timeout: .now() + 2)
        return CLIResult(
            status: process.terminationStatus, stdout: out.value, stderr: err.value, timedOut: state.wasKilled)
    }
}
