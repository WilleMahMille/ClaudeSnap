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
        #expect(prompt == "why?\n\n\(PromptComposer.attachmentsLead)\n- /snaps/abc/screenshot-1.png\n- /snaps/abc/screenshot-1.png")
    }

    @Test("Prompt with only a screenshot still asks something")
    func promptImageOnly() {
        let prompt = PromptComposer.compose(text: "", attachments: [shot])
        #expect(prompt.hasPrefix(PromptComposer.imageOnlyLead))
        #expect(prompt.contains("- /snaps/abc/screenshot-1.png"))
    }

    @Test("Shell quoting survives single quotes")
    func shellQuote() {
        #expect(ShellQuote.single("it's") == #"'it'\''s'"#)
        #expect(ShellQuote.single("plain") == "'plain'")
    }

    private func backgroundLaunch(_ request: SnapRequest, config: SnapConfig = .defaults) throws -> BackgroundLaunch {
        let plan = try LaunchPlanner.plan(request, config: config, home: home, promptFile: promptFile)
        guard case let .background(launch) = plan else {
            Issue.record("expected background plan, got \(plan)")
            throw PlanMismatch()
        }
        return launch
    }

    private struct PlanMismatch: Error {}

    @Test("Starts a named background session in the expanded folder, reading the prompt from file")
    func backgroundPlan() throws {
        let launch = try backgroundLaunch(request(terminalEnv))
        #expect(launch.folder == "/Users/me/code/my repo")
        #expect(launch.prompt.hasPrefix("why is this red?"))
        #expect(launch.shell == SnapConfig.defaults.shell)
        #expect(launch.commandLine == "claude --bg -n 'ClaudeSnap: why is this red?' --add-dir '/snaps/abc' -- \"$(cat '/snaps/abc/prompt.txt')\"")
        #expect(launch.commandLine.contains("-w") == false)
    }

    @Test("Worktree toggle adds -w before the prompt separator")
    func backgroundWorktree() throws {
        let launch = try backgroundLaunch(request(terminalEnv, worktree: true))
        #expect(launch.commandLine.hasPrefix("claude --bg -w -n "))
    }

    @Test("Session name is the first line, shortened and safely quoted")
    func sessionName() throws {
        let long = "it's " + String(repeating: "x", count: 80) + "\nsecond line"
        let launch = try backgroundLaunch(request(terminalEnv, text: long))
        let name = LaunchPlanner.sessionName(for: long)
        #expect(name.hasPrefix("ClaudeSnap: it's x"))
        #expect(name.count <= 60)
        #expect(name.contains("second") == false)
        #expect(launch.commandLine.contains("-n \(ShellQuote.single(name))"))
        #expect(LaunchPlanner.sessionName(for: "  ") == "ClaudeSnap: screenshot")
    }

    @Test("Uses the configured command and shell")
    func backgroundShell() throws {
        var config = SnapConfig.defaults
        config.shell = "/opt/homebrew/bin/bash"
        config.claudeCommand = "claude --model opus"
        let launch = try backgroundLaunch(request(terminalEnv), config: config)
        #expect(launch.shell == "/opt/homebrew/bin/bash")
        #expect(launch.commandLine.hasPrefix("claude --model opus --bg "))
    }

    @Test("Checks the login first, so a logged-out CLI fails loudly instead of idling")
    func loginCheck() throws {
        var config = SnapConfig.defaults
        config.claudeCommand = "claude --model opus"
        let launch = try backgroundLaunch(request(terminalEnv), config: config)
        #expect(launch.shellScript.contains("\ncommand claude auth status >/dev/null 2>&1 || { echo "))
        #expect(launch.shellScript.contains(LaunchPlanner.notLoggedInMessage))
        #expect(launch.shellScript.hasSuffix("\n" + launch.commandLine))
    }

    @Test("Script marks where shell start-up output ends")
    func scriptMarker() throws {
        let launch = try backgroundLaunch(request(terminalEnv))
        #expect(launch.shellScript.hasPrefix("echo \(LaunchOutput.marker)\n"))
    }

    @Test("Error text drops shell start-up noise and colour codes")
    func cleanOutput() {
        let raw = "GITSTATUS_LOG_LEVEL=DEBUG\n\u{1b}[32mexec zsh\u{1b}[39m\n\(LaunchOutput.marker)\n\u{1b}[31mWorkspace not trusted.\u{1b}[0m\n\n"
        #expect(LaunchOutput.relevant(raw, maxLines: 4) == "Workspace not trusted.")
    }

    @Test("Without a marker, the last lines are kept")
    func cleanOutputNoMarker() {
        #expect(LaunchOutput.relevant("a\nb\nc", maxLines: 2) == "b\nc")
    }

    @Test("Text-only plan does not grant the snap folder")
    func backgroundTextOnly() throws {
        let textOnly = SnapRequest(text: "hi", attachments: [], useWorktree: false, environment: terminalEnv)
        let launch = try backgroundLaunch(textOnly)
        #expect(launch.commandLine == "claude --bg -n 'ClaudeSnap: hi' -- \"$(cat '/snaps/abc/prompt.txt')\"")
    }

    @Test("Desktop plan targets the expanded folder with the prompt and worktree choice")
    func desktopPlan() throws {
        let plan = try LaunchPlanner.plan(request(desktopEnv, worktree: true), config: .defaults, home: home, promptFile: promptFile)
        guard case let .desktop(launch) = plan else {
            Issue.record("expected desktop plan, got \(plan)")
            return
        }
        #expect(launch.folder == "/Users/me/code/repo")
        #expect(launch.useWorktree)
        #expect(launch.prompt.hasPrefix("why is this red?"))
        #expect(launch.prompt.contains("- /snaps/abc/screenshot-1.png"))
    }

    @Test("SSH environment copies screenshots to the host and points the prompt there")
    func sshPlan() throws {
        let ssh = SnapEnvironment(name: "devbox", kind: .desktop, folder: "/home/me/repo", claudeEnvironment: "devbox", sshHost: "box")
        let plan = try LaunchPlanner.plan(request(ssh), config: .defaults, home: home, promptFile: promptFile)
        guard case let .desktop(launch) = plan else {
            Issue.record("expected desktop plan, got \(plan)")
            return
        }
        #expect(launch.claudeEnvironment == "devbox")
        #expect(launch.remoteCopy == RemoteCopy(host: "box", directory: ".claudesnap/snaps/abc", files: [shot]))
        #expect(launch.prompt.contains("- ~/.claudesnap/snaps/abc/screenshot-1.png"))
        #expect(launch.prompt.contains("/snaps/abc/screenshot-1.png\n") == false)
        let textOnly = SnapRequest(text: "hi", attachments: [], useWorktree: false, environment: ssh)
        guard case let .desktop(plain) = try LaunchPlanner.plan(textOnly, config: .defaults, home: home, promptFile: promptFile) else {
            Issue.record("expected desktop plan")
            return
        }
        #expect(plain.remoteCopy == nil)
    }

    @Test("Remote copy runs non-interactively and quotes the folder")
    func remoteCopyArguments() {
        let copy = RemoteCopy(host: "box", directory: ".claudesnap/snaps/a b", files: [shot])
        #expect(copy.mkdirArguments == ["-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "--", "box", "mkdir -p '.claudesnap/snaps/a b'"])
        #expect(copy.scpArguments == ["-q", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "--", "/snaps/abc/screenshot-1.png", "box:.claudesnap/snaps/a b/"])
    }

    @Test("Environment labels match the longest known name before the host suffix")
    func environmentNames() {
        let names: Set = ["tandemhealth", "tandemhealth devbox"]
        #expect(DesktopEnvironmentName.match("tandemhealth devbox wilhelm devbox", among: names) == "tandemhealth devbox")
        #expect(DesktopEnvironmentName.match("tandemhealth", among: names) == "tandemhealth")
        #expect(DesktopEnvironmentName.match("tandemhealthy", among: names) == nil)
        #expect(DesktopEnvironmentName.shownInPicker("Environment: tandemhealth devbox · wilhelm devbox", among: names) == "tandemhealth devbox")
        #expect(DesktopEnvironmentName.shownInPicker("Model: tandemhealth", among: names) == nil)
    }

    @Test("Prompt readback skips links, which Claude Desktop shows as chips")
    func promptReadbackLinks() {
        #expect(PromptText.sameWords("see  here", "see https://example.com/x here"))
        #expect(PromptText.sameWords("see there", "see https://example.com/x here") == false)
        #expect(PromptText.sameWords("see example.com here", "see https://example.com/x here"))
    }

    @Test("Prompt readback ignores line-break and whitespace differences")
    func promptReadback() {
        #expect(PromptText.sameWords("why?\n\nScreenshot: /a b.png\n", "why?\nScreenshot: /a b.png"))
        #expect(PromptText.sameWords("why?\u{2028}Screenshot: /a.png", "why?\n\nScreenshot: /a.png"))
        #expect(PromptText.sameWords("why?", "why not?") == false)
        #expect(PromptText.sameWords("", "x") == false)
    }

    @Test("Desktop environments support worktrees")
    func desktopWorktree() {
        #expect(desktopEnv.supportsWorktree)
    }

    @Test("Folder picker label matches the target folder, with ~ expanded")
    func folderPickerMatch() {
        #expect(DesktopFolder.pickerShows("Folder: ~/code/repo", folder: "/Users/me/code/repo", home: home))
        #expect(DesktopFolder.pickerShows("Folder: /Users/me/code/repo/", folder: "/Users/me/code/repo", home: home))
        #expect(DesktopFolder.pickerShows("Folder: ~/code/repo2", folder: "/Users/me/code/repo", home: home) == false)
        #expect(DesktopFolder.pickerShows("Model: Opus", folder: "/Users/me/code/repo", home: home) == false)
        #expect(DesktopFolder.pickerShows("Folder: repo", folder: "/Users/me/code/repo", home: home))
        #expect(DesktopFolder.pickerShows("Folder: repo2", folder: "/Users/me/code/repo", home: home) == false)
        #expect(DesktopFolder.recentName(for: "/Users/me/code/repo") == "repo")
        #expect(DesktopFolder.sharesName("/a/web", with: ["/a/web/", "/b/web"]))
        #expect(DesktopFolder.sharesName("/a/web", with: ["/a/web/", "/b/api"]) == false)
    }

    @Test("Refuses to plan an empty request")
    func emptyRequest() {
        let empty = SnapRequest(text: " ", attachments: [], useWorktree: false, environment: terminalEnv)
        #expect(throws: LaunchPlanner.PlanError.self) {
            try LaunchPlanner.plan(empty, config: .defaults, home: home, promptFile: promptFile)
        }
    }
}
