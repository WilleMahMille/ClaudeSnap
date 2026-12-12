import AppKit
import os

/// A readable trace of every send, one line per step, in
/// ~/Library/Logs/ClaudeSnap/send.log (menu bar › Open Send Log) and in the
/// unified log (category "launch").
@MainActor
enum SendLog {
    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/ClaudeSnap/send.log")
    private static let maxBytes = 1_000_000
    private static var started = ContinuousClock.now
    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    /// Starts a new send: resets the step clock and notes who has focus.
    static func begin(_ summary: String) {
        started = .now
        write("──── send: \(summary)")
        step("frontmost app: \(frontmost())")
    }

    /// One step, with the time since `begin`.
    static func step(_ message: String) {
        let elapsed = ContinuousClock.now - started
        let ms = elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000
        write(String(format: "%6lld ms  ", ms) + message)
    }

    static func failure(_ message: String) {
        step("FAILED: \(message)")
        step("frontmost app: \(frontmost())")
    }

    static func frontmost() -> String {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
    }

    private static func write(_ text: String) {
        Log.launch.info("\(text, privacy: .public)")
        let line = "\(stamp.string(from: Date()))  \(text)\n"
        do {
            let manager = FileManager.default
            try manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let size = try? manager.attributesOfItem(atPath: fileURL.path)[.size] as? Int, size > maxBytes {
                try manager.removeItem(at: fileURL)
            }
            if !manager.fileExists(atPath: fileURL.path) {
                try Data().write(to: fileURL)
            }
            let handle = try FileHandle(forWritingTo: fileURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        } catch {
            Log.launch.error("Could not write send log: \(error.localizedDescription, privacy: .public)")
        }
    }
}
