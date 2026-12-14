import Foundation

/// Runs a short shell command headlessly and collects what it prints.
///
/// `claude --bg` hands the session to a background worker and exits; that
/// worker may keep our output pipe open, so this waits for the process to
/// exit (not for end-of-file) and takes whatever output arrived by then.
enum BackgroundRunner {
    struct Result: Sendable {
        let status: Int32
        let output: String
    }

    enum RunError: Error, CustomStringConvertible {
        case couldNotStart(String)
        case timedOut(String)

        var description: String {
            switch self {
            case .couldNotStart(let detail): return "Could not start the shell: \(detail)"
            case .timedOut(let message): return message
            }
        }
    }

    static func run(shell: String, commandLine: String, in folder: String, timeout: Duration) async throws -> Result {
        try await run(
            executable: shell, arguments: ["-i", "-l", "-c", commandLine], in: folder, timeout: timeout,
            timeoutMessage: "Claude did not start within \(timeout.components.seconds) seconds."
        )
    }

    static func run(
        executable: String, arguments: [String], in folder: String? = nil, timeout: Duration, timeoutMessage: String
    ) async throws -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let folder { process.currentDirectoryURL = URL(fileURLWithPath: folder, isDirectory: true) }
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let collected = OutputBuffer()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            collected.append(handle.availableData)
        }
        defer { pipe.fileHandleForReading.readabilityHandler = nil }

        let exited = AsyncStream<Int32> { continuation in
            process.terminationHandler = { finished in
                continuation.yield(finished.terminationStatus)
                continuation.finish()
            }
        }
        do {
            try process.run()
        } catch {
            throw RunError.couldNotStart(error.localizedDescription)
        }

        let status = try await withThrowingTaskGroup(of: Int32.self) { group in
            group.addTask {
                for await status in exited { return status }
                return -1
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw RunError.timedOut(timeoutMessage)
            }
            defer { group.cancelAll() }
            do {
                return try await group.next() ?? -1
            } catch {
                process.terminate()
                throw error
            }
        }
        // Let the last bytes written before exit reach the handler.
        try? await Task.sleep(for: .milliseconds(50))
        return Result(status: status, output: collected.text)
    }
}

/// Thread-safe accumulator for pipe output.
private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        data.append(chunk)
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}
