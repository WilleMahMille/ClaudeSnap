import ClaudeSnapCore
import Foundation

/// The environments the composer offers, kept ready so opening it never
/// waits on disk. Reading Claude Desktop's session files takes 100 ms or
/// more, so it happens in the background: at launch, and after every open
/// so new folders show up next time.
@MainActor
final class EnvironmentCatalog {
    /// Every environment (config plus detected), before Settings filters any.
    private(set) var allEnvironments: [SnapEnvironment] = []
    private var base = SnapConfig.defaults
    private var refreshing: Task<Void, Never>?
    /// Called on the main actor whenever a refresh brings a new list.
    var onChange: () -> Void = {}

    /// Sets the config the catalog builds on and re-reads in the background.
    func reset(to config: SnapConfig) {
        base = config
        allEnvironments = config.environments
        refresh()
    }

    /// The config to open the composer with: cached folders, minus those
    /// turned off in Settings.
    func config(disabledFolders: Set<String>) -> SnapConfig {
        base.withEnvironments(EnvironmentFilter.active(allEnvironments, disabledFolders: disabledFolders))
    }

    func refresh() {
        guard refreshing == nil else { return }
        let config = base
        refreshing = Task { [weak self] in
            let scanned = await Task.detached(priority: .utility) {
                DesktopFolderScanner.effectiveConfig(config)
            }.value
            guard let self else { return }
            refreshing = nil
            // The config may have been reloaded while scanning: keep the newer one.
            guard config == base else { return refresh() }
            if scanned.environments != allEnvironments {
                allEnvironments = scanned.environments
                onChange()
            }
        }
    }
}
