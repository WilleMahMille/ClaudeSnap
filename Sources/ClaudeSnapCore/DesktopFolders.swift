import Foundation

/// The folders the user works in, as Claude Desktop's Code sessions record them.
public enum DesktopFolders {
    public struct SessionRecord: Equatable, Sendable {
        public let folder: String
        public let lastActivity: Int64

        public init(folder: String, lastActivity: Int64) {
            self.folder = folder
            self.lastActivity = lastActivity
        }
    }

    /// Worktrees live inside their repository; the repository is the folder.
    private static let worktreeMarker = "/.claude/worktrees/"

    /// One session file: the folder it started in and when it was last used.
    public static func record(fromSessionJSON data: Data) -> SessionRecord? {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let session = object as? [String: Any] else { return nil }
        let folder = (session["originCwd"] as? String) ?? (session["cwd"] as? String)
        guard let folder, folder.hasPrefix("/") else { return nil }
        let time = number(session["lastActivityAt"]) ?? number(session["createdAt"]) ?? 0
        return SessionRecord(folder: folder, lastActivity: time)
    }

    /// Distinct folders, most recently used first, skipping worktrees and
    /// folders that no longer exist.
    public static func recentFolders(_ records: [SessionRecord], exists: (String) -> Bool) -> [String] {
        let latest = records
            .filter { !$0.folder.contains(worktreeMarker) }
            .reduce(into: [String: Int64]()) { result, record in
                result[record.folder] = max(result[record.folder] ?? .min, record.lastActivity)
            }
        return latest
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map(\.key)
            .filter(exists)
    }

    /// The configured environments, then Claude Desktop's environments, then
    /// one environment per detected folder that none of those cover.
    public static func environments(
        configured: [SnapEnvironment], presets: [SnapEnvironment] = [], detected: [String], home: String
    ) -> [SnapEnvironment] {
        let configuredKeys = Set(configured.map { key($0, home: home) })
        let newPresets = presets.filter { !configuredKeys.contains(key($0, home: home)) }
        let localFolders = Set((configured + newPresets).filter { $0.sshHost == nil }
            .map { normalized(PathExpansion.expand($0.folder, home: home)) })
        let extra = detected.filter { !localFolders.contains(normalized($0)) }
        let names = extra.map { URL(fileURLWithPath: $0).lastPathComponent }
        let detectedEnvironments = zip(extra, names).map { folder, name in
            let isShared = names.filter { $0 == name }.count > 1
            let parent = URL(fileURLWithPath: folder).deletingLastPathComponent().lastPathComponent
            return SnapEnvironment(name: isShared ? "\(parent)/\(name)" : name, kind: .desktop, folder: folder)
        }
        return configured + newPresets + detectedEnvironments
    }

    private static func key(_ environment: SnapEnvironment, home: String) -> String {
        (environment.sshHost.map { "\($0):" } ?? "") + normalized(PathExpansion.expand(environment.folder, home: home))
    }

    private static func normalized(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    private static func number(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let text = value as? String { return Int64(text) }
        return nil
    }
}
