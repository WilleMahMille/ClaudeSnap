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
    /// Screenshots still flying into the bar; their thumbnails stay hidden.
    @Published private(set) var arriving: Set<URL> = []
    /// What was on screen behind the window when it opened; the glass sits
    /// on it so its colour stays fixed. Nil until captured, or if that fails.
    @Published var backdrop: CGImage?

    /// Layout reported by the view, in its root coordinate space. Not
    /// published: it is read on demand and must not trigger re-renders.
    private(set) var barFrame: CGRect = .zero
    private(set) var thumbnailFrames: [URL: CGRect] = [:]

    let environments: [SnapEnvironment]
    let hotkeyLabel: String

    var onSend: (ComposerState) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var onPreview: (URL) -> Void = { _ in }
    var onContextCleared: () -> Void = {}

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

    /// Adds a screenshot whose thumbnail stays hidden until `landed(_:)`.
    func addArriving(_ url: URL) {
        arriving.insert(url)
        update { $0.addingAttachment(url) }
    }

    func landed(_ url: URL) {
        arriving.remove(url)
    }

    func reportBarFrame(_ frame: CGRect) {
        barFrame = frame
    }

    func reportThumbnailFrame(_ frame: CGRect, for url: URL) {
        thumbnailFrames[url] = frame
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
        case .clearContext:
            update { $0.clearingContext() }
            errorMessage = nil
            onContextCleared()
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
