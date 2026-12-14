import AppKit
import ClaudeSnapCore

/// Carries out a LaunchPlan. With CLAUDESNAP_DRY_RUN=1 in the environment it
/// writes the prompt file but starts nothing, for testing.
@MainActor
enum Launcher {
    /// How long `claude --bg` may take to hand off (it can wait on e.g. a
    /// password manager used by the user's shell setup).
    private static let startTimeout: Duration = .seconds(45)
    private static let copyTimeout: Duration = .seconds(30)
    /// Lines of Claude's output shown in the bar when it fails.
    private static let errorLines = 4

    enum LaunchError: Error, CustomStringConvertible {
        case openFailed(String)
        case claudeFailed(status: Int32, output: String)
        case copyFailed(host: String, output: String)

        var description: String {
            switch self {
            case .openFailed(let detail):
                return "Could not start Claude: \(detail)"
            case let .claudeFailed(status, output):
                return output.isEmpty ? "Claude exited with status \(status)." : output
            case let .copyFailed(host, output):
                return "Couldn't copy the screenshots to \(host). \(output)"
            }
        }
    }

    static var isDryRun: Bool {
        ProcessInfo.processInfo.environment["CLAUDESNAP_DRY_RUN"] == "1"
    }

    /// - Parameter keepFocusOn: the app that was frontmost when the composer
    ///   opened. If launching brings another app forward, it is re-activated.
    static func execute(_ plan: LaunchPlan, folder: SnapFolder, keepFocusOn previous: NSRunningApplication?) async throws {
        switch plan {
        case .background(let launch):
            try await runInBackground(launch, folder: folder)
            await restoreFocus(to: previous)
        case .desktop(let launch):
            guard !isDryRun else {
                return Log.launch.info("Dry run: would send to Claude Desktop in \(launch.folder, privacy: .public)")
            }
            if let copy = launch.remoteCopy { try await copyToRemote(copy) }
            // No focus restore here: nothing is activated, and re-activating would
            // fight the user if they switch to Claude Desktop on purpose.
            try await DesktopSender.send(launch, home: FileManager.default.homeDirectoryForCurrentUser.path)
        }
    }

    /// `claude --bg` opens no window, but something in the user's shell setup
    /// might (e.g. a password manager prompt). Watch briefly and hand focus back.
    private static func restoreFocus(to previous: NSRunningApplication?) async {
        guard let previous, !previous.isTerminated, !isDryRun else { return }
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(100))
            if NSWorkspace.shared.frontmostApplication != previous {
                previous.activate()
                Log.launch.info("Restored focus to \(previous.bundleIdentifier ?? "?", privacy: .public)")
                return
            }
        }
    }

    private static func copyToRemote(_ copy: RemoteCopy) async throws {
        for (tool, arguments) in [("/usr/bin/ssh", copy.mkdirArguments), ("/usr/bin/scp", copy.scpArguments)] {
            let result = try await BackgroundRunner.run(
                executable: tool, arguments: arguments, timeout: copyTimeout,
                timeoutMessage: "Copying the screenshots to \(copy.host) took over \(copyTimeout.components.seconds) seconds."
            )
            guard result.status == 0 else {
                throw LaunchError.copyFailed(host: copy.host, output: LaunchOutput.relevant(result.output, maxLines: errorLines))
            }
        }
        SendLog.step("copied \(copy.files.count) screenshot(s) to \(copy.host):\(copy.directory)")
    }

    private static func runInBackground(_ launch: BackgroundLaunch, folder: SnapFolder) async throws {
        try Data(launch.prompt.utf8).write(to: folder.promptFile, options: .atomic)
        guard !isDryRun else {
            Log.launch.info("Dry run: would run \(launch.commandLine, privacy: .public)")
            return
        }
        let result = try await BackgroundRunner.run(
            shell: launch.shell, commandLine: launch.shellScript, in: launch.folder, timeout: startTimeout
        )
        Log.launch.info("claude --bg exited \(result.status): \(result.output, privacy: .public)")
        guard result.status == 0 else {
            throw LaunchError.claudeFailed(
                status: result.status, output: LaunchOutput.relevant(result.output, maxLines: errorLines)
            )
        }
    }
}
