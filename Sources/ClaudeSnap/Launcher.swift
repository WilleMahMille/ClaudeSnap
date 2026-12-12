import AppKit
import ClaudeSnapCore

/// Carries out a LaunchPlan. With CLAUDESNAP_DRY_RUN=1 in the environment it
/// writes every file but opens nothing, for testing.
@MainActor
enum Launcher {
    enum LaunchError: Error, CustomStringConvertible {
        case terminalNotFound(String)
        case openFailed(String)

        var description: String {
            switch self {
            case .terminalNotFound(let bundleID):
                return "Terminal app \"\(bundleID)\" is not installed. Set terminalBundleID in the config."
            case .openFailed(let detail):
                return "Could not start Claude: \(detail)"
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
        case .terminal(let launch):
            try await runInTerminal(launch, folder: folder)
            await restoreFocus(to: previous)
        case .desktopURL(let url):
            // The draft must be visible to be sent, so the desktop app keeps focus.
            try await openDesktop(url)
        }
    }

    /// Terminal can still bring itself forward when it runs a script, even
    /// when opened without activation. Watch briefly and hand focus back.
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

    private static func runInTerminal(_ launch: TerminalLaunch, folder: SnapFolder) async throws {
        try Data(launch.prompt.utf8).write(to: folder.promptFile, options: .atomic)
        try Data(launch.script.utf8).write(to: folder.launchScript, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.launchScript.path)

        guard !isDryRun else {
            Log.launch.info("Dry run: wrote \(folder.launchScript.path, privacy: .public)")
            return
        }
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: launch.terminalBundleID) else {
            throw LaunchError.terminalNotFound(launch.terminalBundleID)
        }
        do {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            _ = try await NSWorkspace.shared.open(
                [folder.launchScript],
                withApplicationAt: terminal,
                configuration: configuration
            )
        } catch {
            throw LaunchError.openFailed(error.localizedDescription)
        }
    }

    private static func openDesktop(_ url: URL) async throws {
        guard !isDryRun else {
            Log.launch.info("Dry run: would open \(url.absoluteString, privacy: .private)")
            return
        }
        do {
            _ = try await NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())
        } catch {
            throw LaunchError.openFailed(error.localizedDescription)
        }
    }
}
