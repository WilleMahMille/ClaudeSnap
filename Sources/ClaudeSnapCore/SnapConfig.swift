import Foundation

/// Where a snap goes when it is sent.
public enum EnvironmentKind: String, Codable, Sendable, CaseIterable {
    /// Starts a new session in Claude Desktop's Code tab and sends it, in the
    /// background (driven through Accessibility; the app is not brought forward).
    case desktop
    /// Starts a background session with the `claude` CLI (`claude --bg`).
    /// Uses the CLI's own login and folder trust; not shown in the Code tab.
    case terminal
}

public struct SnapEnvironment: Codable, Sendable, Equatable {
    public var name: String
    public var kind: EnvironmentKind
    public var folder: String
    public var claudeEnvironment: String?
    public var sshHost: String?

    public init(
        name: String, kind: EnvironmentKind, folder: String, claudeEnvironment: String? = nil, sshHost: String? = nil
    ) {
        self.name = name
        self.kind = kind
        self.folder = folder
        self.claudeEnvironment = claudeEnvironment
        self.sshHost = sshHost
    }

    public var supportsWorktree: Bool { true }

    private enum CodingKeys: String, CodingKey { case name, kind, folder, claudeEnvironment, sshHost }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decodeIfPresent(EnvironmentKind.self, forKey: .kind) ?? .desktop
        folder = try container.decode(String.self, forKey: .folder)
        claudeEnvironment = try container.decodeIfPresent(String.self, forKey: .claudeEnvironment)
        sshHost = try container.decodeIfPresent(String.self, forKey: .sshHost)
    }
}

public struct SnapConfig: Codable, Sendable, Equatable {
    public static let defaultHotkey = "cmd+shift+space"

    public var hotkey: String
    /// Command line used to start Claude Code. Runs in an interactive login
    /// shell, so shell aliases and PATH from your rc files apply.
    public var claudeCommand: String
    public var shell: String
    public var worktreeByDefault: Bool
    /// Adds every folder Claude Desktop's Code tab has been used in (most
    /// recent first) after the configured environments.
    public var detectClaudeDesktopFolders: Bool
    public var environments: [SnapEnvironment]

    public static let defaults = SnapConfig(
        hotkey: defaultHotkey,
        claudeCommand: "claude",
        shell: "/bin/zsh",
        worktreeByDefault: false,
        detectClaudeDesktopFolders: true,
        environments: []
    )

    public init(
        hotkey: String,
        claudeCommand: String,
        shell: String,
        worktreeByDefault: Bool,
        detectClaudeDesktopFolders: Bool,
        environments: [SnapEnvironment]
    ) {
        self.hotkey = hotkey
        self.claudeCommand = claudeCommand
        self.shell = shell
        self.worktreeByDefault = worktreeByDefault
        self.detectClaudeDesktopFolders = detectClaudeDesktopFolders
        self.environments = environments
    }

    /// The same settings with a different environment list.
    public func withEnvironments(_ newEnvironments: [SnapEnvironment]) -> SnapConfig {
        SnapConfig(
            hotkey: hotkey,
            claudeCommand: claudeCommand,
            shell: shell,
            worktreeByDefault: worktreeByDefault,
            detectClaudeDesktopFolders: detectClaudeDesktopFolders,
            environments: newEnvironments
        )
    }

    private enum CodingKeys: String, CodingKey {
        case hotkey, claudeCommand, shell, worktreeByDefault, detectClaudeDesktopFolders, environments
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SnapConfig.defaults
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? d.hotkey
        claudeCommand = try c.decodeIfPresent(String.self, forKey: .claudeCommand) ?? d.claudeCommand
        shell = try c.decodeIfPresent(String.self, forKey: .shell) ?? d.shell
        worktreeByDefault = try c.decodeIfPresent(Bool.self, forKey: .worktreeByDefault) ?? d.worktreeByDefault
        detectClaudeDesktopFolders = try c.decodeIfPresent(Bool.self, forKey: .detectClaudeDesktopFolders)
            ?? d.detectClaudeDesktopFolders
        environments = try c.decodeIfPresent([SnapEnvironment].self, forKey: .environments) ?? d.environments
    }

    // MARK: - Serialization

    public enum ConfigError: Error, Equatable, CustomStringConvertible {
        case unreadable(String)
        case invalid(String)

        public var description: String {
            switch self {
            case .unreadable(let detail): return "Config file could not be read: \(detail)"
            case .invalid(let detail): return "Config is invalid: \(detail)"
            }
        }
    }

    public static func decode(_ data: Data) throws -> SnapConfig {
        do {
            return try JSONDecoder().decode(SnapConfig.self, from: data)
        } catch let error as DecodingError {
            throw ConfigError.unreadable(describe(error))
        } catch {
            throw ConfigError.unreadable(error.localizedDescription)
        }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    // MARK: - Validation

    public func validate() throws {
        do {
            _ = try HotkeySpec.parse(hotkey)
        } catch let error as HotkeySpec.ParseError {
            throw ConfigError.invalid("hotkey \"\(hotkey)\": \(error)")
        }
        guard !claudeCommand.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw ConfigError.invalid("claudeCommand is empty.")
        }
        guard shell.hasPrefix("/") else {
            throw ConfigError.invalid("shell must be an absolute path, got \"\(shell)\".")
        }
        guard detectClaudeDesktopFolders || !environments.isEmpty else {
            throw ConfigError.invalid("add at least one environment, or turn on detectClaudeDesktopFolders.")
        }
        for (index, env) in environments.enumerated() {
            try Self.validate(env, index: index)
        }
    }

    private static func validate(_ env: SnapEnvironment, index: Int) throws {
        guard !env.name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw ConfigError.invalid("environment #\(index + 1) has no name.")
        }
        guard env.folder.hasPrefix("/") || env.folder == "~" || env.folder.hasPrefix("~/") else {
            throw ConfigError.invalid("environment \"\(env.name)\": folder must start with / or ~/.")
        }
        if let host = env.sshHost, host.isEmpty || host.hasPrefix("-") || env.kind != .desktop || env.claudeEnvironment == nil {
            throw ConfigError.invalid("environment \"\(env.name)\": sshHost must be a host name, with kind \"desktop\" and the claudeEnvironment to pick.")
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        switch error {
        case .dataCorrupted(let context):
            return "not valid JSON (\(context.debugDescription))"
        case .keyNotFound(let key, let context):
            return "missing \"\(key.stringValue)\" at \(path(context))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "\(context.debugDescription) at \(path(context))"
        @unknown default:
            return error.localizedDescription
        }
    }

    private static func path(_ context: DecodingError.Context) -> String {
        let parts = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }
        return parts.isEmpty ? "top level" : parts.joined(separator: ".")
    }
}

public enum PathExpansion {
    public static func expand(_ path: String, home: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + path.dropFirst(1) }
        return path
    }
}
