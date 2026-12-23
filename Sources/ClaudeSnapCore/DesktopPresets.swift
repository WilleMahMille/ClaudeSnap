import Foundation

public enum DesktopPresets {
    public static func environments(presetsJSON: Data, sshConfigsJSON: Data?) -> [SnapEnvironment] {
        guard let root = try? JSONSerialization.jsonObject(with: presetsJSON) as? [String: Any],
              let accounts = root["byAccount"] as? [String: Any] else { return [] }
        let hosts = sshHosts(sshConfigsJSON)
        var found: [(environment: SnapEnvironment, lastUsed: Double)] = []
        for case let account as [String: Any] in accounts.values {
            for case let preset as [String: Any] in (account["presets"] as? [Any]) ?? [] {
                guard let name = preset["name"] as? String,
                      let target = preset["target"] as? [String: Any],
                      let folder = target["cwd"] as? String, folder.hasPrefix("/") else { continue }
                let lastUsed = (preset["lastUsedAt"] as? NSNumber)?.doubleValue ?? 0
                switch target["kind"] as? String {
                case "local":
                    found.append((SnapEnvironment(name: name, kind: .desktop, folder: folder, claudeEnvironment: name), lastUsed))
                case "ssh":
                    guard let id = target["sshConfigId"] as? String, let host = hosts[id] else { continue }
                    found.append((
                        SnapEnvironment(name: name, kind: .desktop, folder: folder, claudeEnvironment: name, sshHost: host),
                        lastUsed
                    ))
                default:
                    continue
                }
            }
        }
        return found
            .sorted { $0.lastUsed != $1.lastUsed ? $0.lastUsed > $1.lastUsed : $0.environment.name < $1.environment.name }
            .map(\.environment)
    }

    /// The Worktree choice saved in the named environment's settings, or nil
    /// if there is none or two accounts' environments of that name disagree.
    public static func savedWorktree(for name: String, presetsJSON: Data) -> Bool? {
        guard let root = try? JSONSerialization.jsonObject(with: presetsJSON) as? [String: Any],
              let accounts = root["byAccount"] as? [String: Any] else { return nil }
        let presets = accounts.values.flatMap { (($0 as? [String: Any])?["presets"] as? [[String: Any]]) ?? [] }
        let choices = presets.filter { $0["name"] as? String == name }
            .map { ($0["settings"] as? [String: Any])?["worktree"] as? Bool }
        return Set(choices).count == 1 ? choices[0] : nil
    }

    private static func sshHosts(_ data: Data?) -> [String: String] {
        guard let data,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let configs = root["configs"] as? [[String: Any]] else { return [:] }
        return configs.reduce(into: [:]) { hosts, config in
            if let id = config["id"] as? String, let host = config["sshHost"] as? String, !host.isEmpty, !host.hasPrefix("-") {
                hosts[id] = host
            }
        }
    }
}
