import Testing
@testable import ClaudeSnapCore

@Suite("Composer key bindings")
struct KeyActionTests {
    @Test("Plain Return sends")
    func returnSends() {
        #expect(KeyAction.resolve(.returnKey, modifiers: []) == .send)
    }

    @Test("Cmd+Return, Shift+Return and Option+Return insert a newline",
          arguments: [KeyModifiers.command, .shift, .option])
    func modifiedReturnInsertsNewline(modifiers: KeyModifiers) {
        #expect(KeyAction.resolve(.returnKey, modifiers: modifiers) == .insertNewline)
    }

    @Test("Cmd+T toggles worktree, case-insensitive")
    func cmdTTogglesWorktree() {
        #expect(KeyAction.resolve(.character("t"), modifiers: .command) == .toggleWorktree)
        #expect(KeyAction.resolve(.character("T"), modifiers: .command) == .toggleWorktree)
    }

    @Test("Cmd+E cycles forward, Cmd+Shift+E cycles backward")
    func cmdECyclesEnvironment() {
        #expect(KeyAction.resolve(.character("e"), modifiers: .command) == .nextEnvironment)
        #expect(KeyAction.resolve(.character("E"), modifiers: [.command, .shift]) == .previousEnvironment)
    }

    @Test("Cmd+C clears the context")
    func cmdCClears() {
        #expect(KeyAction.resolve(.character("c"), modifiers: .command) == .clearContext)
        #expect(KeyAction.resolve(.character("c"), modifiers: [.command, .shift]) == .passThrough)
    }

    @Test("Escape cancels")
    func escapeCancels() {
        #expect(KeyAction.resolve(.escape, modifiers: []) == .cancel)
    }

    @Test("Plain letters and other shortcuts pass through to the text view")
    func otherKeysPassThrough() {
        #expect(KeyAction.resolve(.character("t"), modifiers: []) == .passThrough)
        #expect(KeyAction.resolve(.character("e"), modifiers: .control) == .passThrough)
        #expect(KeyAction.resolve(.character("a"), modifiers: .command) == .passThrough)
        #expect(KeyAction.resolve(.character("t"), modifiers: [.command, .option]) == .passThrough)
    }
}
