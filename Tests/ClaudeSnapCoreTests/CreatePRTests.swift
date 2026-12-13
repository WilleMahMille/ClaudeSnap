import Foundation
import Testing
@testable import ClaudeSnapCore

@Suite("Create PR")
struct CreatePRTests {
    private let shot = URL(fileURLWithPath: "/tmp/snap-1.png")

    @Test("Create PR is off by default and toggles without touching worktree")
    func toggling() {
        let state = ComposerState(environmentCount: 2)
        #expect(state.createPR == false)
        let on = state.togglingCreatePR()
        #expect(on.createPR)
        #expect(on.useWorktree == false)
        #expect(on.togglingCreatePR().createPR == false)
        #expect(state.createPR == false)
    }

    @Test("Worktree toggling leaves Create PR alone")
    func independentOfWorktree() {
        let state = ComposerState(environmentCount: 1, createPR: true)
        #expect(state.togglingWorktree().createPR)
    }

    @Test("Clearing keeps Create PR, like worktree")
    func clearingKeeps() {
        let state = ComposerState(environmentCount: 1, createPR: true).withText("x").addingAttachment(shot)
        #expect(state.clearingContext().createPR)
    }

    @Test("Cmd+P toggles Create PR")
    func shortcut() {
        #expect(KeyAction.resolve(.character("p"), modifiers: .command) == .toggleCreatePR)
        #expect(KeyAction.resolve(.character("p"), modifiers: [.command, .shift]) == .passThrough)
    }

    @Test("The prompt ends with the pull request instruction when asked")
    func promptInstruction() {
        let prompt = PromptComposer.compose(text: "fix the header", attachments: [shot], createPR: true)
        #expect(prompt.hasPrefix("fix the header"))
        #expect(prompt.contains("Screenshot: /tmp/snap-1.png"))
        #expect(prompt.hasSuffix(PromptComposer.createPRInstruction))
    }

    @Test("No instruction without Create PR")
    func noInstruction() {
        let prompt = PromptComposer.compose(text: "fix the header", attachments: [], createPR: false)
        #expect(prompt == "fix the header")
    }
}
