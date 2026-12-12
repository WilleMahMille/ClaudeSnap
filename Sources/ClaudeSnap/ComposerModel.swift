import AppKit
import ClaudeSnapCore

/// Observable wrapper around the immutable ComposerState.
@MainActor
final class ComposerModel: ObservableObject {
    @Published private(set) var state: ComposerState
    @Published var errorMessage: String?
    /// Non-error hint, e.g. that Accessibility is missing.
    @Published var notice: String?
    @Published private(set) var isBusy = false

    let environments: [SnapEnvironment]
    let hotkeyLabel: String

    var onSend: (ComposerState) -> Void = { _ in }
    var onCancel: () -> Void = {}

    init(environments: [SnapEnvironment], state: ComposerState, hotkeyLabel: String) {
        self.environments = environments
        self.hotkeyLabel = hotkeyLabel
        self.state = state
    }

    var currentEnvironment: SnapEnvironment? {
        environments.indices.contains(state.environmentIndex) ? environments[state.environmentIndex] : nil
    }

    func update(_ transform: (ComposerState) -> ComposerState) {
        state = transform(state)
    }

    func setText(_ text: String) {
        guard text != state.text else { return }
        update { $0.withText(text) }
        errorMessage = nil
    }

    func setBusy(_ busy: Bool) {
        isBusy = busy
    }

    /// Returns true when the action was handled and the key event is consumed.
    func perform(_ action: KeyAction) -> Bool {
        switch action {
        case .send:
            send()
        case .toggleWorktree:
            update { $0.togglingWorktree() }
        case .nextEnvironment:
            update { $0.selectingNextEnvironment() }
        case .previousEnvironment:
            update { $0.selectingPreviousEnvironment() }
        case .cancel:
            onCancel()
        case .insertNewline, .passThrough:
            return false
        }
        return true
    }

    func send() {
        guard state.canSend, !isBusy else {
            NSSound.beep()
            return
        }
        onSend(state)
    }
}
