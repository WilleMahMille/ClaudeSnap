import ClaudeSnapCore
import Foundation

/// Remembers the last environment and worktree choice between snaps.
struct Preferences {
    private static let environmentKey = "lastEnvironmentName"
    private static let folderKey = "lastEnvironmentFolder"
    private static let worktreeKey = "useWorktree"
    private static let createPRKey = "createPR"
    private static let disabledFoldersKey = "disabledEnvironmentFolders"
    private static let animateOpeningKey = "animateOpening"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func environmentIndex(in environments: [SnapEnvironment]) -> Int {
        if let folder = defaults.string(forKey: Self.folderKey),
           let index = environments.firstIndex(where: { $0.folder == folder }) {
            return index
        }
        guard let name = defaults.string(forKey: Self.environmentKey) else { return 0 }
        return environments.firstIndex { $0.name == name } ?? 0
    }

    func useWorktree(fallback: Bool) -> Bool {
        defaults.object(forKey: Self.worktreeKey) == nil ? fallback : defaults.bool(forKey: Self.worktreeKey)
    }

    /// Folders of environments turned off in Settings: ⌘E skips them and
    /// the folder menu hides them.
    var disabledFolders: Set<String> {
        Set(defaults.stringArray(forKey: Self.disabledFoldersKey) ?? [])
    }

    func setEnvironment(folder: String, enabled: Bool) {
        let current = disabledFolders
        let updated = enabled ? current.subtracting([folder]) : current.union([folder])
        defaults.set(updated.sorted(), forKey: Self.disabledFoldersKey)
    }

    /// The composer's quick fade-and-rise when it opens. On by default.
    var animateOpening: Bool {
        get { defaults.object(forKey: Self.animateOpeningKey) == nil || defaults.bool(forKey: Self.animateOpeningKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.animateOpeningKey) }
    }

    var createPR: Bool {
        defaults.bool(forKey: Self.createPRKey)
    }

    func remember(environment: SnapEnvironment?, useWorktree: Bool, createPR: Bool) {
        defaults.set(createPR, forKey: Self.createPRKey)
        if let environment {
            defaults.set(environment.name, forKey: Self.environmentKey)
            defaults.set(environment.folder, forKey: Self.folderKey)
        }
        defaults.set(useWorktree, forKey: Self.worktreeKey)
    }
}
