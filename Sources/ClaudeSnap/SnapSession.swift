import AppKit
import ClaudeSnapCore

/// What survives closing the composer without sending.
struct SnapDraft {
    let state: ComposerState
    let folder: SnapFolder?
}

/// One open composer. Never activates ClaudeSnap: the composer is a
/// non-activating panel, and if launching steals focus it is handed back.
@MainActor
final class SnapSession {
    private let config: SnapConfig
    private let preferences: Preferences
    private let model: ComposerModel
    private let onFinish: (SnapDraft?) -> Void
    private let interceptor = MouseInterceptor()
    private var panel: ComposerPanel?
    private var overlays: [SelectionOverlay] = []
    private var folder: SnapFolder?
    private var previousApp: NSRunningApplication?
    private var isOpen = false

    init(config: SnapConfig, preferences: Preferences, draft: SnapDraft?, onFinish: @escaping (SnapDraft?) -> Void) {
        self.config = config
        self.preferences = preferences
        self.onFinish = onFinish
        self.folder = draft?.folder
        let state = draft.map { Self.adapt($0.state, environmentCount: config.environments.count) }
            ?? ComposerState(
                environmentCount: config.environments.count,
                environmentIndex: preferences.environmentIndex(in: config.environments),
                useWorktree: preferences.useWorktree(fallback: config.worktreeByDefault)
            )
        model = ComposerModel(environments: config.environments, state: state, hotkeyLabel: config.hotkey)
        model.onSend = { [weak self] state in self?.send(state) }
        model.onCancel = { [weak self] in self?.cancel() }
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        previousApp = NSWorkspace.shared.frontmostApplication
        if !ScreenCapturer.hasPermission { ScreenCapturer.requestPermission() }
        if !MouseInterceptor.hasAccessibility { MouseInterceptor.requestAccessibility() }

        overlays = NSScreen.screens.map(SelectionOverlay.init(screen:))
        interceptor.isOnComposer = { [weak self] point in self?.composerContains(point) ?? false }
        interceptor.onEffect = { [weak self] effect in self?.handle(effect) }
        interceptor.start()
        if interceptor.mode == .observing {
            model.notice = "Allow ClaudeSnap in Privacy & Security › Accessibility so drags don't also reach the app below."
        }

        let panel = ComposerPanel(model: model)
        self.panel = panel
        panel.present()
    }

    /// Closes and keeps the draft for next time.
    func cancel() {
        guard isOpen else { return }
        close()
        onFinish(SnapDraft(state: model.state, folder: folder))
    }

    // MARK: - Selection

    private func composerContains(_ point: CGPoint) -> Bool {
        guard let panel else { return false }
        let quartzFrame = ScreenGeometry.flipped(panel.frame, primaryHeight: ScreenCapturer.primaryHeight)
        return quartzFrame.contains(point)
    }

    private func handle(_ effect: DragTracker.Effect) {
        switch effect {
        case let .selectionChanged(_, rect):
            showDim(rect)
        case let .selectionFinished(anchor, rect):
            showDim(nil)
            Task { await attachCapture(of: rect, anchor: anchor) }
        case .selectionCancelled:
            showDim(nil)
        case .replayClick:
            break
        }
    }

    /// - Parameter rect: Quartz global coordinates, or nil to hide the dim.
    private func showDim(_ rect: CGRect?) {
        let cocoa = rect.map { ScreenGeometry.flipped($0, primaryHeight: ScreenCapturer.primaryHeight) }
        overlays.forEach { $0.show(selection: cocoa) }
    }

    private func attachCapture(of rect: CGRect, anchor: CGPoint) async {
        do {
            let image = try await ScreenCapturer.capture(rect: rect, anchor: anchor)
            let url = try ensureFolder().writePNG(image)
            model.update { $0.addingAttachment(url) }
            model.errorMessage = nil
        } catch {
            Log.capture.error("Capture failed: \(String(describing: error), privacy: .public)")
            model.errorMessage = String(describing: error)
        }
    }

    // MARK: - Sending

    private func send(_ state: ComposerState) {
        guard let environment = model.currentEnvironment else { return }
        let request = SnapRequest(
            text: state.text,
            attachments: state.attachments,
            useWorktree: state.useWorktree && environment.supportsWorktree,
            environment: environment
        )
        model.setBusy(true)
        Task {
            do {
                let folder = try ensureFolder()
                let plan = try LaunchPlanner.plan(
                    request, config: config,
                    home: FileManager.default.homeDirectoryForCurrentUser.path,
                    promptFile: folder.promptFile
                )
                try await Launcher.execute(plan, folder: folder, keepFocusOn: previousApp)
                preferences.remember(environment: environment, useWorktree: state.useWorktree)
                close()
                onFinish(nil)
            } catch {
                Log.launch.error("Send failed: \(String(describing: error), privacy: .public)")
                model.errorMessage = String(describing: error)
                model.setBusy(false)
            }
        }
    }

    private func ensureFolder() throws -> SnapFolder {
        if let folder { return folder }
        let created = try SnapFolder.create(in: ConfigStore.snapsDirectory)
        folder = created
        return created
    }

    private func close() {
        isOpen = false
        interceptor.stop()
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
        panel?.orderOut(nil)
        panel = nil
    }

    /// Re-fits a saved draft if the number of environments changed since.
    private static func adapt(_ state: ComposerState, environmentCount: Int) -> ComposerState {
        ComposerState(
            environmentCount: environmentCount,
            environmentIndex: state.environmentIndex,
            useWorktree: state.useWorktree,
            text: state.text,
            attachments: state.attachments.filter { FileManager.default.fileExists(atPath: $0.path) }
        )
    }
}
