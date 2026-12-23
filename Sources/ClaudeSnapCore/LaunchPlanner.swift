import Foundation

/// What the user asked to send.
public struct SnapRequest: Sendable, Equatable {
    public let text: String
    public let attachments: [URL]
    public let useWorktree: Bool
    public let createPR: Bool
    public let environment: SnapEnvironment

    public init(
        text: String, attachments: [URL], useWorktree: Bool, createPR: Bool = false, environment: SnapEnvironment
    ) {
        self.text = text
        self.attachments = attachments
        self.useWorktree = useWorktree
        self.createPR = createPR
        self.environment = environment
    }
}

/// A Claude Code session started with `claude --bg`: it runs in the
/// background straight away, with no terminal window and no focus change.
/// `claude agents` lists it and `claude attach` opens it.
public struct BackgroundLaunch: Sendable, Equatable {
    /// Working directory for the session.
    public let folder: String
    public let prompt: String
    /// The `claude --bg …` invocation.
    public let commandLine: String
    /// What actually runs, as `shell -i -l -c shellScript` (so the user's
    /// aliases and PATH apply): an output marker, a login check, then `commandLine`.
    public let shellScript: String
    public let shell: String
}

/// A new session in Claude Desktop's Code tab.
public struct DesktopLaunch: Sendable, Equatable {
    /// Absolute folder the session runs in.
    public let folder: String
    public let claudeEnvironment: String?
    public let prompt: String
    public let useWorktree: Bool
    public let remoteCopy: RemoteCopy?
}

public struct RemoteCopy: Sendable, Equatable {
    public static let sshOptions = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=10"]

    public let host: String
    public let directory: String
    public let files: [URL]

    public var mkdirArguments: [String] {
        Self.sshOptions + ["--", host, "mkdir -p \(ShellQuote.single(directory))"]
    }

    public var scpArguments: [String] {
        ["-q"] + Self.sshOptions + ["--"] + files.map(\.path) + ["\(host):\(directory)/"]
    }

    public var remotePaths: [String] {
        files.map { "~/\(directory)/\($0.lastPathComponent)" }
    }
}

public enum LaunchPlan: Sendable, Equatable {
    case background(BackgroundLaunch)
    case desktop(DesktopLaunch)
}

/// Comparing prompt text the way an editor shows it back.
public enum PromptText {
    /// Same words in the same order, whatever the whitespace and line breaks.
    public static func sameWords(_ lhs: String, _ rhs: String) -> Bool {
        let hosts = linkHosts(lhs).union(linkHosts(rhs))
        return words(lhs, hiding: hosts) == words(rhs, hiding: hosts)
    }

    private static func linkHosts(_ text: String) -> Set<String> {
        Set(tokens(text).filter { $0.contains("://") }.compactMap { URL(string: String($0))?.host })
    }

    private static func words(_ text: String, hiding hosts: Set<String>) -> [Substring] {
        tokens(text).filter { !$0.contains("://") && !hosts.contains(String($0)) }
    }

    private static func tokens(_ text: String) -> [Substring] {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
    }
}

/// Reading the Code tab's folder controls.
public enum DesktopFolder {
    private static let pickerPrefix = "Folder: "

    /// Whether the folder picker's label ("Folder: ~/code/repo") shows `folder`.
    public static func pickerShows(_ label: String, folder: String, home: String) -> Bool {
        guard label.hasPrefix(pickerPrefix) else { return false }
        let raw = String(label.dropFirst(pickerPrefix.count))
        if raw == recentName(for: folder) { return true }
        return normalized(PathExpansion.expand(raw, home: home)) == normalized(folder)
    }

    /// How the folder is named in the Code tab's "Recent folders" list.
    public static func recentName(for folder: String) -> String {
        URL(fileURLWithPath: folder).lastPathComponent
    }

    public static func sharesName(_ folder: String, with folders: [String]) -> Bool {
        folders.contains { normalized($0) != normalized(folder) && recentName(for: $0) == recentName(for: folder) }
    }

    private static func normalized(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}

public enum DesktopEnvironmentName {
    public static let pickerPrefix = "Environment: "

    public static func match(_ label: String, among names: Set<String>) -> String? {
        names.filter { label == $0 || label.hasPrefix($0 + " ") }.max { $0.count < $1.count }
    }

    public static func shownInPicker(_ label: String, among names: Set<String>) -> String? {
        guard label.hasPrefix(pickerPrefix) else { return nil }
        return match(String(label.dropFirst(pickerPrefix.count)), among: names)
    }
}

public enum PromptComposer {
    public static let imageOnlyLead = "Take a look at this screenshot."
    public static let attachmentsLead = "Attached context (read each with the Read tool):"
    public static let createPRInstruction =
        "When you're done, commit the changes on a new branch, push it, and open a pull request."

    public static func compose(text: String, attachments: [URL], createPR: Bool = false) -> String {
        compose(text: text, attachmentPaths: attachments.map(\.path), createPR: createPR)
    }

    public static func compose(text: String, attachmentPaths: [String], createPR: Bool = false) -> String {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lead = body.isEmpty && !attachmentPaths.isEmpty ? imageOnlyLead : body
        let shots = attachmentPaths.isEmpty ? "" : ([attachmentsLead] + attachmentPaths.map { "- \($0)" }).joined(separator: "\n")
        let sections = [lead, shots, createPR ? createPRInstruction : ""]
        return sections.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

public enum ShellQuote {
    public static func single(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}

public enum LaunchPlanner {
    public enum PlanError: Error, Equatable, CustomStringConvertible {
        case emptyRequest

        public var description: String {
            switch self {
            case .emptyRequest: return "Nothing to send: add text or a screenshot."
            }
        }
    }

    /// - Parameter promptFile: where the caller will write `BackgroundLaunch.prompt`.
    ///   The script reads the prompt from that file so user text never has to
    ///   be escaped into shell code.
    public static func plan(
        _ request: SnapRequest,
        config: SnapConfig,
        home: String,
        promptFile: URL
    ) throws -> LaunchPlan {
        let hasText = !request.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasText || !request.attachments.isEmpty else { throw PlanError.emptyRequest }

        let folder = PathExpansion.expand(request.environment.folder, home: home)
        let remoteCopy = request.environment.sshHost.flatMap { host in
            request.attachments.isEmpty ? nil : RemoteCopy(
                host: host,
                directory: "\(remoteSnapsDirectory)/\(promptFile.deletingLastPathComponent().lastPathComponent)",
                files: request.attachments
            )
        }
        let prompt = PromptComposer.compose(
            text: request.text,
            attachmentPaths: remoteCopy?.remotePaths ?? request.attachments.map(\.path),
            createPR: request.createPR
        )

        switch request.environment.kind {
        case .terminal:
            return .background(backgroundLaunch(
                prompt: prompt, text: request.text, folder: folder, useWorktree: request.useWorktree,
                grantSnapFolder: !request.attachments.isEmpty,
                config: config, promptFile: promptFile
            ))
        case .desktop:
            return .desktop(DesktopLaunch(
                folder: folder, claudeEnvironment: request.environment.claudeEnvironment, prompt: prompt,
                useWorktree: request.useWorktree, remoteCopy: remoteCopy
            ))
        }
    }

    public static let remoteSnapsDirectory = ".claudesnap/snaps"

    public static let notLoggedInMessage =
        "Claude Code is not logged in. Run claude in a terminal and use /login, then send again."

    /// A logged-out `claude --bg` still starts and then just idles, so check
    /// first. `command` skips shell aliases, which may do slow work (like
    /// fetching secrets) that a status check does not need.
    static func loginCheck(claudeCommand: String) -> String {
        let executable = claudeCommand.split(separator: " ").first.map(String.init) ?? "claude"
        return "command \(executable) auth status >/dev/null 2>&1 || { echo \(ShellQuote.single(notLoggedInMessage)); exit 3; }"
    }

    static let sessionNamePrefix = "ClaudeSnap: "
    static let maxSessionNameLength = 60

    /// "ClaudeSnap: " plus the start of the first line, so sessions are easy
    /// to find in `claude agents`.
    public static func sessionName(for text: String) -> String {
        let firstLine = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let subject = firstLine.isEmpty ? "screenshot" : firstLine
        let room = maxSessionNameLength - sessionNamePrefix.count
        let shortened = subject.count > room ? String(subject.prefix(room - 1)) + "…" : subject
        return sessionNamePrefix + shortened
    }

    private static func backgroundLaunch(
        prompt: String,
        text: String,
        folder: String,
        useWorktree: Bool,
        grantSnapFolder: Bool,
        config: SnapConfig,
        promptFile: URL
    ) -> BackgroundLaunch {
        var flags = ["--bg"]
        if useWorktree { flags.append("-w") }
        flags.append("-n \(ShellQuote.single(sessionName(for: text)))")
        // Lets Claude read the screenshots without asking for access first.
        if grantSnapFolder {
            flags.append("--add-dir \(ShellQuote.single(promptFile.deletingLastPathComponent().path))")
        }
        // `--` ends options, so neither `-w` nor `--add-dir` swallows the prompt.
        let parts = [config.claudeCommand] + flags + ["--", "\"$(cat \(ShellQuote.single(promptFile.path)))\""]
        let commandLine = parts.joined(separator: " ")
        return BackgroundLaunch(
            folder: folder, prompt: prompt, commandLine: commandLine,
            shellScript: ["echo \(LaunchOutput.marker)", loginCheck(claudeCommand: config.claudeCommand), commandLine]
                .joined(separator: "\n"),
            shell: config.shell
        )
    }

}
