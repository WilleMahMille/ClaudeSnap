import Foundation
import Testing
@testable import ClaudeSnapCore

@Suite("Composer state")
struct ComposerStateTests {
    private let shot = URL(fileURLWithPath: "/tmp/snap-1.png")

    @Test("Updates return new values and leave the original untouched")
    func immutableUpdates() {
        let original = ComposerState(environmentCount: 3)
        let edited = original
            .withText("hello")
            .addingAttachment(shot)
            .togglingWorktree()
            .selectingNextEnvironment()

        #expect(original.text.isEmpty)
        #expect(original.attachments.isEmpty)
        #expect(original.useWorktree == false)
        #expect(original.environmentIndex == 0)

        #expect(edited.text == "hello")
        #expect(edited.attachments == [shot])
        #expect(edited.useWorktree)
        #expect(edited.environmentIndex == 1)
    }

    @Test("Clearing drops text and screenshots but keeps environment and worktree")
    func clearing() {
        let state = ComposerState(environmentCount: 3, environmentIndex: 2, useWorktree: true)
            .withText("draft")
            .addingAttachment(shot)
        let cleared = state.clearingContext()
        #expect(cleared.text.isEmpty)
        #expect(cleared.attachments.isEmpty)
        #expect(cleared.environmentIndex == 2)
        #expect(cleared.useWorktree)
        #expect(state.text == "draft")
    }

    @Test("Environment selection wraps in both directions")
    func environmentWraps() {
        let state = ComposerState(environmentCount: 2)
        #expect(state.selectingNextEnvironment().selectingNextEnvironment().environmentIndex == 0)
        #expect(state.selectingPreviousEnvironment().environmentIndex == 1)
    }

    @Test("Selecting an environment directly ignores out-of-range indices")
    func selectEnvironment() {
        let state = ComposerState(environmentCount: 3)
        #expect(state.selectingEnvironment(at: 2).environmentIndex == 2)
        #expect(state.selectingEnvironment(at: 3).environmentIndex == 0)
        #expect(state.selectingEnvironment(at: -1).environmentIndex == 0)
    }

    @Test("Environment selection is a no-op with no environments")
    func noEnvironments() {
        let state = ComposerState(environmentCount: 0)
        #expect(state.selectingNextEnvironment().environmentIndex == 0)
        #expect(state.selectingPreviousEnvironment().environmentIndex == 0)
    }

    @Test("Initial values are clamped")
    func clampsInitialIndex() {
        #expect(ComposerState(environmentCount: 2, environmentIndex: 9).environmentIndex == 0)
        #expect(ComposerState(environmentCount: 2, environmentIndex: 1, useWorktree: true).useWorktree)
    }

    @Test("Removing attachments by index ignores out-of-range indices")
    func removeAttachment() {
        let state = ComposerState(environmentCount: 1).addingAttachment(shot)
        #expect(state.removingAttachment(at: 0).attachments.isEmpty)
        #expect(state.removingAttachment(at: 5).attachments == [shot])
    }

    @Test("Can send with text or a screenshot, not with whitespace alone")
    func canSend() {
        let empty = ComposerState(environmentCount: 1)
        #expect(empty.canSend == false)
        #expect(empty.withText("  \n ").canSend == false)
        #expect(empty.withText("fix this").canSend)
        #expect(empty.addingAttachment(shot).canSend)
        #expect(ComposerState(environmentCount: 0).withText("x").canSend == false)
    }
}
