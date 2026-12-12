import ClaudeSnapCore
import Foundation

/// Reads and writes ~/Library/Application Support/ClaudeSnap/config.json.
enum ConfigStore {
    static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClaudeSnap", isDirectory: true)
    }

    static var configURL: URL { supportDirectory.appendingPathComponent("config.json") }
    static var snapsDirectory: URL { supportDirectory.appendingPathComponent("Snaps", isDirectory: true) }

    struct LoadResult {
        let config: SnapConfig
        /// Set when the file was unusable and defaults are in effect.
        let problem: String?
    }

    /// Loads the config, creating it with defaults on first run. A broken file
    /// is never overwritten: defaults are used and the problem is reported.
    static func load() -> LoadResult {
        let url = configURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            do {
                try writeDefaults(to: url)
                return LoadResult(config: .defaults, problem: nil)
            } catch {
                Log.app.error("Could not write default config: \(error.localizedDescription, privacy: .public)")
                return LoadResult(config: .defaults, problem: "Could not create \(url.path): \(error.localizedDescription)")
            }
        }
        do {
            let config = try SnapConfig.decode(Data(contentsOf: url))
            try config.validate()
            return LoadResult(config: config, problem: nil)
        } catch {
            Log.app.error("Config problem: \(String(describing: error), privacy: .public)")
            return LoadResult(config: .defaults, problem: "\(error)\n\nUsing defaults until \(url.path) is fixed.")
        }
    }

    private static func writeDefaults(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SnapConfig.defaults.encoded().write(to: url, options: .atomic)
    }
}
