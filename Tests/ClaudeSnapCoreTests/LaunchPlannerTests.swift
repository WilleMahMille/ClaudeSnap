import Foundation
import Testing
@testable import ClaudeSnapCore

@Suite("Launch planning")
struct LaunchPlannerTests {
    private let home = "/Users/me"
    private let promptFile = URL(fileURLWithPath: "/snaps/abc/prompt.txt")
    private let shot = URL(fileURLWithPath: "/snaps/abc/screenshot-1.png")
    private let terminalEnv = SnapEnvironment(name: "Repo", kind: .terminal, folder: "~/code/my repo")
    private let desktopEnv = SnapEnvironment(name: "Desktop", kind: .desktop, folder: "~/code/repo")

    private func request(_ env: SnapEnvironment, text: String = "why is this red?", worktree: Bool = false) -> SnapRequest {
        SnapRequest(text: text, attachments: [shot], useWorktree: worktree, environment: env)
    }

    @Test("Prompt lists screenshots after the text")
    func promptComposition() {
        let prompt = PromptComposer.compose(text: "  why?  ", attachments: [shot, shot])
        #expect(prompt == "why?\n\nScreenshot: /snaps/abc/screenshot-1.png\nScreenshot: /snaps/abc/screenshot-1.png")
    }

    @Test("Prompt with only a screenshot still asks something")
    func promptImageOnly() {
        let prompt = PromptComposer.compose(text: "", attachments: [shot])
        #expect(prompt.hasPrefix(PromptComposer.imageOnlyLead))
        #expect(prompt.contains("Screenshot: /snaps/abc/screenshot-1.png"))
    }

    @Test("Shell quoting survives single quotes")
    func shellQuote() {
        #expect(ShellQuote.single("it's") == #"'it'\''s'"#)
        #expect(ShellQuote.single("plain") == "'plain'")
    }

    @Test("Terminal plan cds into the expanded folder and reads the prompt from file")
    func terminalPlan() throws {
        let plan = try LaunchPlanner.plan(request(terminalEnv), config: .defaults, home: home, promptFile: promptFile)
        guard case let .terminal(launch) = plan else {
            Issue.record("expected terminal plan, got \(plan)")
            return
        }
        #expect(launch.folder == "/Users/me/code/my repo")
        #expect(launch.prompt.hasPrefix("why is this red?"))
        #expect(launch.terminalBundleID == SnapConfig.defaults.terminalBundleID)
        #expect(launch.script.hasPrefix("#!/bin/sh\n"))
        #expect(launch.script.contains("cd -- '/Users/me/code/my repo'"))
        #expect(launch.commandLine == "claude --add-dir '/snaps/abc' -- \"$(cat '/snaps/abc/prompt.txt')\"")
        #expect(launch.script.contains("-c \(ShellQuote.single(launch.commandLine))"))
        // The user's prompt text never appears in the script itself.
        #expect(launch.script.contains("why is this red?") == false)
        #expect(launch.commandLine.contains("-w") == false)
    }

    @Test("Worktree toggle adds -w before the prompt separator")
    func terminalWorktree() throws {
        let plan = try LaunchPlanner.plan(request(terminalEnv, worktree: true), config: .defaults, home: home, promptFile: promptFile)
        guard case let .terminal(launch) = plan else {
            Issue.record("expected terminal plan")
            return
        }
        #expect(launch.commandLine.hasPrefix("claude -w --add-dir '/snaps/abc' -- "))
    }

    @Test("Terminal plan runs through the configured interactive login shell")
    func terminalShell() throws {
        var config = SnapConfig.defaults
        config.shell = "/opt/homebrew/bin/bash"
        config.claudeCommand = "claude --model opus"
        let plan = try LaunchPlanner.plan(request(terminalEnv), config: config, home: home, promptFile: promptFile)
        guard case let .terminal(launch) = plan else {
            Issue.record("expected terminal plan")
            return
        }
        #expect(launch.script.contains("exec '/opt/homebrew/bin/bash' -i -l -c "))
        #expect(launch.commandLine.hasPrefix("claude --model opus --add-dir "))
    }

    @Test("Text-only terminal plan does not grant the snap folder")
    func terminalTextOnly() throws {
        let textOnly = SnapRequest(text: "hi", attachments: [], useWorktree: false, environment: terminalEnv)
        let plan = try LaunchPlanner.plan(textOnly, config: .defaults, home: home, promptFile: promptFile)
        guard case let .terminal(launch) = plan else {
            Issue.record("expected terminal plan")
            return
        }
        #expect(launch.commandLine.hasPrefix("claude -- "))
    }

    @Test("Desktop plan builds a claude://code/new draft link")
    func desktopPlan() throws {
        let plan = try LaunchPlanner.plan(request(desktopEnv), config: .defaults, home: home, promptFile: promptFile)
        guard case let .desktopURL(url) = plan else {
            Issue.record("expected desktop plan")
            return
        }
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "claude")
        #expect(parts.host == "code")
        #expect(parts.path == "/new")
        let items = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items["folder"] == "/Users/me/code/repo")
        #expect(items["q"]?.hasPrefix("why is this red?") == true)
        #expect(items["q"]?.contains("/snaps/abc/screenshot-1.png") == true)
    }

    @Test("Refuses to plan an empty request")
    func emptyRequest() {
        let empty = SnapRequest(text: " ", attachments: [], useWorktree: false, environment: terminalEnv)
        #expect(throws: LaunchPlanner.PlanError.self) {
            try LaunchPlanner.plan(empty, config: .defaults, home: home, promptFile: promptFile)
        }
    }
}
