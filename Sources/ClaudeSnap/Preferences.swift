import ClaudeSnapCore
import Foundation

/// Remembers the last environment and worktree choice between snaps.
struct Preferences {
    private static let environmentKey = "lastEnvironmentName"
    private static let worktreeKey = "useWorktree"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func environmentIndex(in environments: [SnapEnvironment]) -> Int {
        guard let name = defaults.string(forKey: Self.environmentKey) else { return 0 }
        return environments.firstIndex { $0.name == name } ?? 0
    }

    func useWorktree(fallback: Bool) -> Bool {
        defaults.object(forKey: Self.worktreeKey) == nil ? fallback : defaults.bool(forKey: Self.worktreeKey)
    }

    func remember(environment: SnapEnvironment?, useWorktree: Bool) {
        if let environment { defaults.set(environment.name, forKey: Self.environmentKey) }
        defaults.set(useWorktree, forKey: Self.worktreeKey)
    }
}
