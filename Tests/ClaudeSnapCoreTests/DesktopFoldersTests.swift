import Foundation
import Testing
@testable import ClaudeSnapCore

@Suite("Claude Desktop folders")
struct DesktopFoldersTests {
    private let home = "/Users/me"

    @Test("Reads the session's starting folder and last activity")
    func readsRecord() {
        let json = #"{"sessionId":"local_1","cwd":"/r/app/.claude/worktrees/x","originCwd":"/r/app","lastActivityAt":200,"createdAt":100}"#
        #expect(DesktopFolders.record(fromSessionJSON: Data(json.utf8)) == .init(folder: "/r/app", lastActivity: 200))
    }

    @Test("Falls back to cwd and createdAt, and accepts numbers stored as strings")
    func readsFallbacks() {
        let json = #"{"cwd":"/r/site","createdAt":"150"}"#
        #expect(DesktopFolders.record(fromSessionJSON: Data(json.utf8)) == .init(folder: "/r/site", lastActivity: 150))
    }

    @Test("Ignores files that aren't sessions")
    func ignoresJunk() {
        #expect(DesktopFolders.record(fromSessionJSON: Data("[]".utf8)) == nil)
        #expect(DesktopFolders.record(fromSessionJSON: Data(#"{"title":"x"}"#.utf8)) == nil)
        #expect(DesktopFolders.record(fromSessionJSON: Data("not json".utf8)) == nil)
    }

    @Test("Most recent first, one entry per folder, no worktrees, only existing folders")
    func orders() {
        let records: [DesktopFolders.SessionRecord] = [
            .init(folder: "/r/old", lastActivity: 10),
            .init(folder: "/r/app", lastActivity: 50),
            .init(folder: "/r/site", lastActivity: 30),
            .init(folder: "/r/app", lastActivity: 5),
            .init(folder: "/r/app/.claude/worktrees/x-1", lastActivity: 99),
            .init(folder: "/r/gone", lastActivity: 70),
        ]
        let folders = DesktopFolders.recentFolders(records) { $0 != "/r/gone" }
        #expect(folders == ["/r/app", "/r/site", "/r/old"])
    }

    @Test("Configured environments come first; detected folders fill in the rest")
    func merges() {
        let configured = [SnapEnvironment(name: "Mine", kind: .desktop, folder: "~/r/app")]
        let merged = DesktopFolders.environments(configured: configured, detected: ["/Users/me/r/app", "/Users/me/r/site"], home: home)
        #expect(merged == [
            SnapEnvironment(name: "Mine", kind: .desktop, folder: "~/r/app"),
            SnapEnvironment(name: "site", kind: .desktop, folder: "/Users/me/r/site"),
        ])
    }

    @Test("Claude Desktop environments come after configured ones and cover their local folder")
    func mergesPresets() {
        let local = SnapEnvironment(name: "app", kind: .desktop, folder: "/Users/me/r/app", claudeEnvironment: "app")
        let remote = SnapEnvironment(name: "box", kind: .desktop, folder: "/Users/me/r/site", claudeEnvironment: "box", sshHost: "box")
        let configured = [SnapEnvironment(name: "Mine", kind: .desktop, folder: "~/r/app")]
        let merged = DesktopFolders.environments(
            configured: configured, presets: [local, remote], detected: ["/Users/me/r/app", "/Users/me/r/site"], home: home
        )
        #expect(merged == [
            configured[0],
            remote,
            SnapEnvironment(name: "site", kind: .desktop, folder: "/Users/me/r/site"),
        ])
        let withoutConfig = DesktopFolders.environments(configured: [], presets: [local], detected: ["/Users/me/r/app"], home: home)
        #expect(withoutConfig == [local])
    }

    @Test("Reads local and SSH environments from Claude Desktop, most recently used first")
    func presets() {
        let presets = #"""
        {"byAccount":{"acc":{"presets":[
          {"id":"1","name":"repo","lastUsedAt":10,"target":{"kind":"local","cwd":"/Users/me/repo"}},
          {"id":"2","name":"devbox","lastUsedAt":20,"target":{"kind":"ssh","sshConfigId":"s1","cwd":"/home/me/repo"}},
          {"id":"3","name":"gone","lastUsedAt":30,"target":{"kind":"ssh","sshConfigId":"missing","cwd":"/home/me/x"}},
          {"id":"4","name":"cloud","lastUsedAt":40,"target":{"kind":"cloud"}}
        ]}}}
        """#
        let ssh = #"{"configs":[{"id":"s1","sshHost":"me@box"}]}"#
        let environments = DesktopPresets.environments(presetsJSON: Data(presets.utf8), sshConfigsJSON: Data(ssh.utf8))
        #expect(environments == [
            SnapEnvironment(name: "devbox", kind: .desktop, folder: "/home/me/repo", claudeEnvironment: "devbox", sshHost: "me@box"),
            SnapEnvironment(name: "repo", kind: .desktop, folder: "/Users/me/repo", claudeEnvironment: "repo"),
        ])
        #expect(DesktopPresets.environments(presetsJSON: Data("nope".utf8), sshConfigsJSON: nil).isEmpty)
    }

    @Test("Reads an environment's saved Worktree choice, unless it is missing or ambiguous")
    func savedWorktree() {
        let presets = Data(#"""
        {"byAccount":{"a":{"presets":[
          {"name":"on","settings":{"worktree":true}},
          {"name":"off","settings":{"worktree":false}},
          {"name":"unset","settings":{}},
          {"name":"both","settings":{"worktree":true}}
        ]},"b":{"presets":[{"name":"both","settings":{"worktree":false}}]}}}
        """#.utf8)
        #expect(DesktopPresets.savedWorktree(for: "on", presetsJSON: presets) == true)
        #expect(DesktopPresets.savedWorktree(for: "off", presetsJSON: presets) == false)
        for name in ["unset", "both", "missing"] {
            #expect(DesktopPresets.savedWorktree(for: name, presetsJSON: presets) == nil)
        }
    }

    @Test("Folders with the same name get their parent folder added")
    func disambiguates() {
        let merged = DesktopFolders.environments(configured: [], detected: ["/a/web", "/b/web", "/c/api"], home: home)
        #expect(merged.map(\.name) == ["a/web", "b/web", "api"])
    }
}
