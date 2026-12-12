import ClaudeSnapCore
import Foundation

/// Remembers the last environment and worktree choice between snaps.
struct Preferences {
    private static let environmentKey = "lastEnvironmentName"
    private static let folderKey = "lastEnvironmentFolder"
    private static let worktreeKey = "useWorktree"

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

    func remember(environment: SnapEnvironment?, useWorktree: Bool) {
        if let environment {
            defaults.set(environment.name, forKey: Self.environmentKey)
            defaults.set(environment.folder, forKey: Self.folderKey)
        }
        defaults.set(useWorktree, forKey: Self.worktreeKey)
    }
}
