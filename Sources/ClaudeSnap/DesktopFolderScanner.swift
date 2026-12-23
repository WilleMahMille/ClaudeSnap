import Foundation
import ClaudeSnapCore

/// Reads the folders Claude Desktop's Code sessions were started in, from
/// ~/Library/Application Support/Claude/claude-code-sessions/<account>/<org>/*.json.
enum DesktopFolderScanner {
    static let claudeDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Claude")
    static let sessionsDirectory = claudeDirectory.appendingPathComponent("claude-code-sessions")
    /// Session files are small; anything bigger is not one.
    private static let maxFileBytes = 5_000_000

    /// Folders, most recently used first. Empty if Claude Desktop has none.
    static func recentFolders() -> [String] {
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(
            at: sessionsDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            Log.app.info("No Claude Desktop sessions folder at \(sessionsDirectory.path, privacy: .public)")
            return []
        }
        let records = enumerator.compactMap { item -> DesktopFolders.SessionRecord? in
            guard let url = item as? URL, url.pathExtension == "json",
                  let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true, (values.fileSize ?? 0) <= maxFileBytes,
                  let data = try? Data(contentsOf: url) else { return nil }
            return DesktopFolders.record(fromSessionJSON: data)
        }
        var isDirectory: ObjCBool = false
        return DesktopFolders.recentFolders(records) { path in
            manager.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
    }

    static func presetEnvironments() -> [SnapEnvironment] {
        guard let presets = try? Data(contentsOf: claudeDirectory.appendingPathComponent("ccd-session-presets.json")) else {
            return []
        }
        let sshConfigs = try? Data(contentsOf: claudeDirectory.appendingPathComponent("ssh_configs.json"))
        return DesktopPresets.environments(presetsJSON: presets, sshConfigsJSON: sshConfigs)
    }

    static func savedWorktree(for environment: String) -> Bool? {
        guard let presets = try? Data(contentsOf: claudeDirectory.appendingPathComponent("ccd-session-presets.json")) else {
            return nil
        }
        return DesktopPresets.savedWorktree(for: environment, presetsJSON: presets)
    }

    /// The config's environments plus every detected folder, if detection is on.
    static func effectiveConfig(_ config: SnapConfig) -> SnapConfig {
        guard config.detectClaudeDesktopFolders else { return config }
        let detected = recentFolders()
        let presets = presetEnvironments()
        let environments = DesktopFolders.environments(
            configured: config.environments,
            presets: presets,
            detected: detected,
            home: FileManager.default.homeDirectoryForCurrentUser.path
        )
        Log.app.info("Environments: \(config.environments.count) configured, \(presets.count) Claude Desktop environments, \(detected.count) folders")
        return config.withEnvironments(environments)
    }
}
