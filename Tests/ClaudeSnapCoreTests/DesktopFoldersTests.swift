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

    @Test("Folders with the same name get their parent folder added")
    func disambiguates() {
        let merged = DesktopFolders.environments(configured: [], detected: ["/a/web", "/b/web", "/c/api"], home: home)
        #expect(merged.map(\.name) == ["a/web", "b/web", "api"])
    }
}
