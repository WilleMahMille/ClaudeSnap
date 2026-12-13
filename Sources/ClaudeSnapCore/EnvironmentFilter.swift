/// Which environments the composer offers, given the ones turned off in
/// Settings. Folders identify environments: the list is re-read and
/// re-ordered on every open, so positions and names are not stable.
public enum EnvironmentFilter {
    /// Drops turned-off environments, keeping the order. If that would
    /// leave none, all are kept: the composer always has somewhere to send.
    public static func active(_ environments: [SnapEnvironment], disabledFolders: Set<String>) -> [SnapEnvironment] {
        let kept = environments.filter { !disabledFolders.contains($0.folder) }
        return kept.isEmpty ? environments : kept
    }

    /// Whether `environment` may be turned off: at least one other must stay on.
    public static func canDisable(
        _ environment: SnapEnvironment, in environments: [SnapEnvironment], disabledFolders: Set<String>
    ) -> Bool {
        environments.contains { $0.folder != environment.folder && !disabledFolders.contains($0.folder) }
    }
}
