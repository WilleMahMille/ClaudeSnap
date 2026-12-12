import AppKit
import ClaudeSnapCore

/// What survives closing the composer without sending.
struct SnapDraft {
    let state: ComposerState
    let folder: SnapFolder?
    /// The chosen environment's folder: the list is re-read (and re-ordered)
    /// on every open, so the position alone could point elsewhere.
    let environmentFolder: String?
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
    private var preview: ImagePreviewPanel?
    /// Screenshots on their way into the bar, by file.
    private var flights: [URL: FlyingSnapPanel] = [:]
    /// Whole-display capture started when a drag begins.
    private var displayShot: Task<DisplayShot?, Never>?
    private var folder: SnapFolder?
    private var previousApp: NSRunningApplication?
    private var isOpen = false

    init(config: SnapConfig, preferences: Preferences, draft: SnapDraft?, onFinish: @escaping (SnapDraft?) -> Void) {
        self.config = config
        self.preferences = preferences
        self.onFinish = onFinish
        self.folder = draft?.folder
        let state = draft.map { Self.adapt($0, environments: config.environments) }
            ?? ComposerState(
                environmentCount: config.environments.count,
                environmentIndex: preferences.environmentIndex(in: config.environments),
                useWorktree: preferences.useWorktree(fallback: config.worktreeByDefault)
            )
        model = ComposerModel(environments: config.environments, state: state, hotkeyLabel: config.hotkey)
        if config.environments.isEmpty {
            model.errorMessage = "No folders to send to: Claude Desktop has no Code sessions yet, and config.json lists no environments."
        }
        model.onSend = { [weak self] state in self?.send(state) }
        // Esc closes an open preview first, then the composer.
        model.onCancel = { [weak self] in
            guard let self else { return }
            if preview != nil { closePreview() } else { cancel() }
        }
        model.onPreview = { [weak self] url in self?.showPreview(url) }
        model.onContextCleared = { [weak self] in self?.closePreview() }
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        previousApp = NSWorkspace.shared.frontmostApplication
        if !ScreenCapturer.hasPermission { ScreenCapturer.requestPermission() }
        if !MouseInterceptor.hasAccessibility { MouseInterceptor.requestAccessibility() }

        overlays = NSScreen.screens.map(SelectionOverlay.init(screen:))
        interceptor.isOnComposer = { [weak self] point in self?.ownWindowsContain(point) ?? false }
        interceptor.onEffect = { [weak self] effect in self?.handle(effect) }
        interceptor.start()
        if interceptor.mode == .observing {
            model.notice = "Allow ClaudeSnap in Privacy & Security › Accessibility so drags don't also reach the app below."
        }

        let panel = ComposerPanel(model: model)
        self.panel = panel
        panel.place()
        Task { await showWithFrozenBackdrop(panel) }
    }

    /// Liquid Glass re-tints itself from whatever is behind it. To keep the
    /// colour the bar opened with, the glass sits on a snapshot of the screen
    /// behind the window, taken once, just before it appears.
    private func showWithFrozenBackdrop(_ panel: ComposerPanel) async {
        let frame = ScreenGeometry.flipped(panel.frame, primaryHeight: ScreenCapturer.primaryHeight)
        do {
            model.backdrop = try await ScreenCapturer.capture(rect: frame, anchor: CGPoint(x: frame.midX, y: frame.midY))
        } catch {
            Log.capture.error("Backdrop capture failed: \(String(describing: error), privacy: .public)")
        }
        guard isOpen, self.panel === panel else { return }
        panel.show()
    }

    /// Closes and keeps the draft for next time.
    func cancel() {
        guard isOpen else { return }
        close()
        onFinish(SnapDraft(state: model.state, folder: folder, environmentFolder: model.currentEnvironment?.folder))
    }

    // MARK: - Selection

    /// Frames of the composer and preview, in Cocoa coordinates.
    private var ownWindowFrames: [CGRect] {
        [panel?.barFrame, preview?.frame].compactMap { $0 }
    }

    private func ownWindowsContain(_ point: CGPoint) -> Bool {
        ownWindowFrames.contains { frame in
            ScreenGeometry.flipped(frame, primaryHeight: ScreenCapturer.primaryHeight).contains(point)
        }
    }

    // MARK: - Preview

    private func showPreview(_ url: URL) {
        closePreview()
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        preview = ImagePreviewPanel(url: url, above: panel.barFrame, on: screen) { [weak self] in
            self?.closePreview()
        }
        preview?.orderFrontRegardless()
        panel.focusEditor()
    }

    private func closePreview() {
        preview?.orderOut(nil)
        preview = nil
    }

    private func handle(_ effect: DragTracker.Effect) {
        switch effect {
        case let .selectionChanged(anchor, rect):
            if displayShot == nil {
                displayShot = Task { try? await ScreenCapturer.captureDisplay(containing: anchor) }
            }
            showDim(rect)
        case let .selectionFinished(anchor, rect):
            showDim(nil)
            Task { await attachCapture(of: rect, anchor: anchor) }
        case .selectionCancelled:
            displayShot = nil
            showDim(nil)
        case .replayClick:
            // A plain click elsewhere: it has gone through to that app; close.
            cancel()
        }
    }

    /// - Parameter rect: Quartz global coordinates, or nil to hide the dim.
    private func showDim(_ rect: CGRect?) {
        let cocoa = rect.map { ScreenGeometry.flipped($0, primaryHeight: ScreenCapturer.primaryHeight) }
        // The bar sits above the dim; its colour comes from the frozen
        // backdrop, so dimming behind it changes nothing.
        overlays.forEach { $0.show(selection: cocoa) }
    }

    /// Normally instant: the display was captured during the drag, so this is
    /// only a crop. Falls back to a fresh capture of just the region.
    private func attachCapture(of rect: CGRect, anchor: CGPoint) async {
        let shot = await displayShot?.value
        displayShot = nil
        do {
            let cropped = shot?.crop(rect)
            let image: CGImage
            if let cropped {
                image = cropped
            } else {
                image = try await ScreenCapturer.capture(rect: rect, anchor: anchor)
            }
            let url = try ensureFolder().reserveScreenshotURL()
            ThumbnailCache.shared.store(image, for: url)
            model.errorMessage = nil
            startFlight(of: image, from: rect, url: url)
            panel?.focusEditor()
            try await Self.writeInBackground(image, to: url)
        } catch {
            Log.capture.error("Capture failed: \(String(describing: error), privacy: .public)")
            model.errorMessage = String(describing: error)
        }
    }

    private nonisolated static func writeInBackground(_ image: CGImage, to url: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            try SnapFolder.writePNG(image, to: url)
        }.value
    }

    // MARK: - Flight into the bar

    /// Lifts the captured region off the screen and flies it into its slot
    /// at once; the flight follows the slot as the bar grows to make room.
    private func startFlight(of image: CGImage, from quartzRect: CGRect, url: URL) {
        let start = ScreenGeometry.flipped(quartzRect, primaryHeight: ScreenCapturer.primaryHeight)
        let flight = FlyingSnapPanel(image: image, frame: start)
        Log.capture.info("Flight starts at \(NSStringFromRect(start), privacy: .public)")
        flight.orderFrontRegardless()
        flights[url] = flight
        model.addArriving(url)
        flight.fly(to: { [weak self] in self?.panel?.thumbnailFrame(for: url) }) { [weak self] in
            self?.land(url)
        }
        // If the slot is never reported (e.g. the strip failed to lay out),
        // do not leave the screenshot hanging in mid-air.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, flights[url] === flight else { return }
            land(url)
        }
    }

    private func land(_ url: URL) {
        if let flight = flights[url] {
            let slot = panel?.thumbnailFrame(for: url).map { NSStringFromRect($0) } ?? "none"
            let bar = panel.map { NSStringFromRect($0.barFrame) } ?? "none"
            Log.capture.info("Flight landed at \(NSStringFromRect(flight.frame), privacy: .public); slot \(slot, privacy: .public); bar \(bar, privacy: .public)")
        }
        flights.removeValue(forKey: url)?.orderOut(nil)
        model.landed(url)
    }

    private func landAllFlights() {
        flights.keys.forEach(land)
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
        SendLog.begin("env=\(environment.name) kind=\(environment.kind.rawValue) worktree=\(request.useWorktree) screenshots=\(request.attachments.count) text=\(state.text.count) chars")
        Task {
            do {
                let folder = try ensureFolder()
                let plan = try LaunchPlanner.plan(
                    request, config: config,
                    home: FileManager.default.homeDirectoryForCurrentUser.path,
                    promptFile: folder.promptFile
                )
                try await Launcher.execute(plan, folder: folder, keepFocusOn: previousApp)
                SendLog.step("done; frontmost app: \(SendLog.frontmost())")
                preferences.remember(environment: environment, useWorktree: state.useWorktree)
                close()
                onFinish(nil)
            } catch {
                SendLog.failure(String(describing: error))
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
        landAllFlights()
        closePreview()
        panel?.orderOut(nil)
        panel = nil
    }

    /// Re-fits a saved draft if the number of environments changed since.
    private static func adapt(_ draft: SnapDraft, environments: [SnapEnvironment]) -> ComposerState {
        let state = draft.state
        let index = environments.firstIndex { $0.folder == draft.environmentFolder } ?? state.environmentIndex
        return ComposerState(
            environmentCount: environments.count,
            environmentIndex: index,
            useWorktree: state.useWorktree,
            text: state.text,
            attachments: state.attachments.filter { FileManager.default.fileExists(atPath: $0.path) }
        )
    }
}
