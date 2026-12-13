import AppKit
import ClaudeSnapCore

/// Observable wrapper around the immutable ComposerState.
@MainActor
final class ComposerModel: ObservableObject {
    @Published private(set) var state: ComposerState
    @Published var errorMessage: String?
    /// Non-error hint, e.g. that Accessibility is missing.
    @Published var notice: String?
    /// The screenshot shown large above the bar, if any.
    @Published var previewing: URL?
    /// Which way the folder name last rolled; see RollDirection.
    @Published private(set) var environmentRoll: RollDirection = .up
    /// The folder drop-down, while it is open.
    @Published private(set) var folderMenu: FolderMenuState?
    /// Where the folder selector sits, in the root space; the drop-down
    /// opens out of it.
    @Published private(set) var selectorFrame: CGRect = .zero
    /// The thumbnail the keyboard is on; nil while typing in the text.
    @Published var selectedAttachment: URL?
    /// Screenshots still flying into the bar; their thumbnails stay hidden.
    @Published private(set) var arriving: Set<URL> = []
    /// Layout reported by the view, in its root coordinate space. Not
    /// published: it is read on demand and must not trigger re-renders.
    private(set) var barFrame: CGRect = .zero
    private(set) var thumbnailFrames: [URL: CGRect] = [:]
    private(set) var folderMenuFrame: CGRect = .zero

    let environments: [SnapEnvironment]
    let hotkeyLabel: String

    var onSend: (ComposerState) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var onPreview: (URL) -> Void = { _ in }
    /// A thumbnail key (nil: any other key) and whether the caret is on the
    /// first line. Returns whether it was handled (false: the text gets it).
    var onThumbnailKey: (ThumbnailKey?, Bool) -> Bool = { _, _ in false }
    var onAttachmentRemoved: (URL) -> Void = { _ in }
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

    func removeAttachment(_ url: URL) {
        update { $0.removingAttachment(url) }
        thumbnailFrames.removeValue(forKey: url)
        onAttachmentRemoved(url)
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

    func reportSelectorFrame(_ frame: CGRect) {
        if frame != selectorFrame { selectorFrame = frame }
    }

    func reportFolderMenuFrame(_ frame: CGRect) {
        folderMenuFrame = frame
    }

    // MARK: - Folder drop-down

    func toggleFolderMenu() {
        folderMenu = folderMenu == nil && !environments.isEmpty
            ? FolderMenuState(count: environments.count, current: state.environmentIndex)
            : nil
    }

    func closeFolderMenu() {
        folderMenu = nil
    }

    func highlightFolder(_ index: Int) {
        folderMenu = folderMenu?.highlighting(index)
    }

    func pickFolder(_ index: Int) {
        folderMenu = nil
        pickEnvironment(at: index)
    }

    /// Keys while the drop-down is open: ↑/↓ move, Return picks, Esc closes.
    /// Any other key closes it and goes on to the text. Returns whether the
    /// key was used.
    func handleFolderMenuKey(_ input: KeyInput, modifiers: KeyModifiers) -> Bool {
        guard let menu = folderMenu else { return false }
        switch (input, modifiers.isEmpty) {
        case (.upArrow, true): folderMenu = menu.moving(.up)
        case (.downArrow, true): folderMenu = menu.moving(.down)
        case (.returnKey, true): pickFolder(menu.highlighted)
        case (.escape, _): closeFolderMenu()
        default:
            closeFolderMenu()
            return false
        }
        return true
    }

    func reportThumbnailFrame(_ frame: CGRect, for url: URL) {
        thumbnailFrames[url] = frame
    }

    func pickEnvironment(at index: Int) {
        changeEnvironment(.pick) { $0.selectingEnvironment(at: index) }
    }

    /// Sets the roll direction before the change, so the view animates the
    /// new name in from the right side.
    private func changeEnvironment(_ intent: RollDirection.Intent, _ transform: (ComposerState) -> ComposerState) {
        let next = transform(state)
        guard next.environmentIndex != state.environmentIndex else { return }
        environmentRoll = RollDirection.forChange(from: state.environmentIndex, to: next.environmentIndex, intent: intent)
        state = next
    }

    /// Returns true when the action was handled and the key event is consumed.
    func perform(_ action: KeyAction) -> Bool {
        switch action {
        case .send:
            send()
        case .toggleWorktree:
            update { $0.togglingWorktree() }
        case .toggleCreatePR:
            update { $0.togglingCreatePR() }
        case .nextEnvironment:
            changeEnvironment(.next) { $0.selectingNextEnvironment() }
        case .previousEnvironment:
            changeEnvironment(.previous) { $0.selectingPreviousEnvironment() }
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
        guard state.canSend else {
            NSSound.beep()
            return
        }
        onSend(state)
    }
}
