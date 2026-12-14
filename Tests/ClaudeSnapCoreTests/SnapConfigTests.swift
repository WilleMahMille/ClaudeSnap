import Foundation
import Testing
@testable import ClaudeSnapCore

@Suite("Config")
struct SnapConfigTests {
    @Test("Defaults are valid and open with Cmd+Shift+Space")
    func defaultsValid() throws {
        let config = SnapConfig.defaults
        #expect(config.hotkey == "cmd+shift+space")
        try config.validate()
        #expect(config.detectClaudeDesktopFolders)
        #expect(config.environments.isEmpty)
    }

    @Test("With folder detection off, at least one environment is required")
    func detectionOffNeedsEnvironment() throws {
        let off = try SnapConfig.decode(Data(#"{"detectClaudeDesktopFolders":false,"environments":[]}"#.utf8))
        #expect(throws: SnapConfig.ConfigError.self) { try off.validate() }
        let on = try SnapConfig.decode(Data(#"{"environments":[]}"#.utf8))
        try on.validate()
    }

    @Test("Missing keys fall back to defaults")
    func partialDecode() throws {
        let json = #"{"environments":[{"name":"Repo","folder":"~/code/repo"}]}"#
        let config = try SnapConfig.decode(Data(json.utf8))
        #expect(config.hotkey == SnapConfig.defaultHotkey)
        #expect(config.claudeCommand == "claude")
        #expect(config.environments == [SnapEnvironment(name: "Repo", kind: .desktop, folder: "~/code/repo")])
    }

    @Test("Round-trips through JSON")
    func roundTrip() throws {
        let config = SnapConfig.defaults
        let decoded = try SnapConfig.decode(config.encoded())
        #expect(decoded == config)
    }

    @Test("Rejects malformed JSON with a readable error")
    func malformed() {
        #expect(throws: SnapConfig.ConfigError.self) { try SnapConfig.decode(Data("{nope".utf8)) }
    }

    @Test("Rejects an unknown environment kind")
    func unknownKind() {
        let json = #"{"environments":[{"name":"X","kind":"mars","folder":"/x"}]}"#
        #expect(throws: SnapConfig.ConfigError.self) { try SnapConfig.decode(Data(json.utf8)) }
    }

    @Test("Validation catches bad values", arguments: [
        #"{"environments":[{"name":" ","folder":"/x"}]}"#,
        #"{"environments":[{"name":"A","folder":"relative/path"}]}"#,
        #"{"hotkey":"cmd+banana","environments":[{"name":"A","folder":"/x"}]}"#,
        #"{"claudeCommand":"  ","environments":[{"name":"A","folder":"/x"}]}"#,
        #"{"environments":[{"name":"A","folder":"/x","sshHost":"box"}]}"#,
        #"{"environments":[{"name":"A","folder":"/x","sshHost":"-oProxyCommand=x","claudeEnvironment":"A"}]}"#,
        #"{"environments":[{"name":"A","kind":"terminal","folder":"/x","sshHost":"box","claudeEnvironment":"A"}]}"#,
    ])
    func validation(json: String) throws {
        let config = try SnapConfig.decode(Data(json.utf8))
        #expect(throws: SnapConfig.ConfigError.self) { try config.validate() }
    }

    @Test("Tilde paths expand against the home directory")
    func tildeExpansion() {
        #expect(PathExpansion.expand("~", home: "/Users/me") == "/Users/me")
        #expect(PathExpansion.expand("~/code", home: "/Users/me") == "/Users/me/code")
        #expect(PathExpansion.expand("/abs", home: "/Users/me") == "/abs")
    }
}
