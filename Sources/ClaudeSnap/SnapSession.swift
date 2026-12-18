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
///
/// Sending closes the composer at once and sends in the background; if the
/// send fails, the composer opens again with the draft and the error.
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
    private var focusWatch: FocusWatch?

    init(config: SnapConfig, preferences: Preferences, draft: SnapDraft?, onFinish: @escaping (SnapDraft?) -> Void) {
        self.config = config
        self.preferences = preferences
        self.onFinish = onFinish
        self.folder = draft?.folder
        let state = draft.map { Self.adapt($0, environments: config.environments) }
            ?? ComposerState(
                environmentCount: config.environments.count,
                environmentIndex: preferences.environmentIndex(in: config.environments),
                useWorktree: preferences.useWorktree(fallback: config.worktreeByDefault),
                createPR: preferences.createPR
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
        model.onPreview = { [weak self] url in self?.togglePreview(url) }
        model.onThumbnailKey = { [weak self] key, firstLine in
            self?.handleThumbnailKey(key, caretOnFirstLine: firstLine) ?? false
        }
        model.onAttachmentRemoved = { [weak self] url in
            guard let self else { return }
            if model.selectedAttachment == url { model.selectedAttachment = nil }
            if model.previewing == url { closePreview(animated: false) }
        }
        model.onContextCleared = { [weak self] in
            self?.model.selectedAttachment = nil
            self?.closePreview()
        }
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        previousApp = NSWorkspace.shared.frontmostApplication
        if !ScreenCapturer.hasPermission { ScreenCapturer.requestPermission() }
        if !MouseInterceptor.hasAccessibility { MouseInterceptor.requestAccessibility() }

        overlays = NSScreen.screens.map(SelectionOverlay.init(screen:))
        // Up from the start, empty, so the first drag only moves layers.
        overlays.forEach { $0.show(selection: nil) }
        interceptor.isOnComposer = { [weak self] point in self?.ownWindowsContain(point) ?? false }
        // With a preview open, a click elsewhere only closes the preview.
        interceptor.shouldReplayClick = { [weak self] in
            guard let self else { return true }
            return preview == nil && model.folderMenu == nil
        }
        interceptor.onEffect = { [weak self] effect in self?.handle(effect) }
        interceptor.start()
        if interceptor.mode == .observing {
            model.notice = "Allow ClaudeSnap in Privacy & Security › Accessibility so drags don't also reach the app below."
        }

        let panel = ComposerPanel(model: model)
        self.panel = panel
        panel.setFrameOrigin(ComposerPanel.targetFrame().origin)
        OpenTiming.mark("panel built")
        panel.show(animated: preferences.animateOpening)
        OpenTiming.mark("shown")
        focusWatch = FocusWatch(panel: panel, ignoring: [.current] + [previousApp].compactMap { $0 }) { [weak self] in self?.cancel() }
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
        [panel?.barFrame, panel?.folderMenuFrame, preview?.frame].compactMap { $0 }
    }

    private func ownWindowsContain(_ point: CGPoint) -> Bool {
        return ownWindowFrames.contains { frame in
            ScreenGeometry.flipped(frame, primaryHeight: ScreenCapturer.primaryHeight).contains(point)
        }
    }

    // MARK: - Preview

    /// Clicking a thumbnail selects it and opens it; clicking the one that
    /// is already open closes it again.
    private func togglePreview(_ url: URL) {
        model.selectedAttachment = url
        if model.previewing == url { closePreview() } else { showPreview(url) }
    }

    /// Opens `url` large. It zooms out of its thumbnail unless another
    /// preview was already open, which it then simply replaces.
    private func showPreview(_ url: URL) {
        let replacing = preview != nil
        closePreview(animated: false)
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        preview = ImagePreviewPanel(url: url, above: panel.barFrame, on: screen) { [weak self] in
            self?.closePreview()
        }
        guard let preview else { return }
        preview.present(from: replacing ? nil : panel.thumbnailFrame(for: url))
        model.previewing = url
        panel.focusEditor()
    }

    /// Closes the preview, shrinking it back into its thumbnail if animated.
    private func closePreview(animated: Bool = true) {
        guard let closing = preview else { return }
        preview = nil
        if animated {
            closing.dismiss(to: model.previewing.flatMap { panel?.thumbnailFrame(for: $0) })
        } else {
            closing.orderOut(nil)
        }
        model.previewing = nil
    }

    /// Keyboard on the thumbnails; see ThumbnailNavigator. A nil key (typing,
    /// or a click in the text) puts the keyboard back in the text.
    private func handleThumbnailKey(_ key: ThumbnailKey?, caretOnFirstLine: Bool) -> Bool {
        guard let key else {
            model.selectedAttachment = nil
            return false
        }
        let step = ThumbnailNavigator.handle(
            key,
            focus: ThumbnailFocus(selected: model.selectedAttachment, previewing: model.previewing),
            attachments: model.state.attachments,
            caretOnFirstLine: caretOnFirstLine
        )
        guard step.consumed else { return false }
        apply(step)
        return true
    }

    private func apply(_ step: ThumbnailNavigator.Step) {
        let wanted = step.focus.previewing
        if wanted != model.previewing {
            if let wanted { showPreview(wanted) } else { closePreview() }
        }
        model.selectedAttachment = step.focus.selected
        if let removed = step.remove { model.removeAttachment(removed) }
    }

    /// For the self-test's recorder.
    var composerWindowNumber: Int? { panel?.windowNumber }

    /// For the self-test: the text field's needed and shown heights.
    var editorHeights: (needed: CGFloat, shown: CGFloat)? { panel?.editorHeights }

    /// For the self-test: the same as typing `text` into the field.
    func simulateText(_ text: String) {
        model.setText(text)
    }

    /// For the self-test: the same state change as clicking a chip.
    func simulateToggle(worktree: Bool) {
        model.update { worktree ? $0.togglingWorktree() : $0.togglingCreatePR() }
    }

    /// For the capture self-test: the same path a real drag takes.
    func simulate(_ effect: DragTracker.Effect) {
        handle(effect)
    }

    private func handle(_ effect: DragTracker.Effect) {
        switch effect {
        case let .selectionChanged(anchor, rect):
            if displayShot == nil {
                CaptureTiming.dragBegan()
                displayShot = Task {
                    let shot = try? await ScreenCapturer.captureDisplay(containing: anchor)
                    CaptureTiming.displayShotReady(succeeded: shot != nil)
                    return shot
                }
                CaptureTiming.dragMark("display shot started")
            }
            showDim(rect)
            CaptureTiming.dragMark("outline updated")
        case let .selectionFinished(anchor, rect):
            // The outline stays up until the lifted image covers it, so
            // there is no frame with neither on screen.
            CaptureTiming.released()
            let shot = displayShot
            displayShot = nil
            Task { await attachCapture(of: rect, anchor: anchor, shot: shot) }
        case .selectionCancelled:
            displayShot = nil
            showDim(nil)
        case .replayClick:
            // A plain click elsewhere. With the folder drop-down or a preview
            // open it was held back and only closes that; otherwise it has
            // gone through to that app, and the composer closes.
            if model.folderMenu != nil {
                model.closeFolderMenu()
            } else if preview != nil {
                closePreview()
            } else {
                cancel()
            }
        }
    }

    /// - Parameter rect: Quartz global coordinates, or nil to hide the dim.
    private func showDim(_ rect: CGRect?) {
        let cocoa = rect.map { ScreenGeometry.flipped($0, primaryHeight: ScreenCapturer.primaryHeight) }
        // The dim leaves the bar's own area clear: the glass shows the live
        // screen, and dimming behind it would darken the bar mid-drag.
        let keepClear = [panel?.barFrame].compactMap { $0 }
        overlays.forEach { $0.show(selection: cocoa, keepClear: keepClear) }
    }

    /// Normally instant: the display was captured during the drag, so this is
    /// only a crop. Falls back to a fresh capture of just the region.
    private func attachCapture(of rect: CGRect, anchor: CGPoint, shot: Task<DisplayShot?, Never>?) async {
        do {
            let image: CGImage
            let display = await shot?.value
            CaptureTiming.mark("display shot awaited")
            if let cropped = display?.crop(rect) {
                image = cropped
                CaptureTiming.mark("cropped \(image.width)x\(image.height)")
            } else {
                image = try await ScreenCapturer.capture(rect: rect, anchor: anchor)
                CaptureTiming.mark("fallback capture \(image.width)x\(image.height)")
            }
            let url = try ensureFolder().reserveScreenshotURL()
            CaptureTiming.mark("url reserved")
            ThumbnailCache.shared.store(image, for: url)
            model.errorMessage = nil
            startFlight(of: image, from: rect, url: url)
            CaptureTiming.mark("flight aimed")
            panel?.focusEditor()
            CaptureTiming.mark("editor focused")
            try await Self.writeInBackground(image, to: url)
            CaptureTiming.mark("png written")
        } catch {
            hideDimUnlessDragging()
            Log.capture.error("Capture failed: \(String(describing: error), privacy: .public)")
            model.errorMessage = String(describing: error)
        }
    }

    /// A new drag may already have started while the capture was cropped;
    /// its outline stays.
    private func hideDimUnlessDragging() {
        guard displayShot == nil else { return }
        showDim(nil)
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
        // Swapped in the same pass: no frame shows neither.
        hideDimUnlessDragging()
        CaptureTiming.mark("flight ordered front, dim hidden")
        flights[url] = flight
        model.addArriving(url)
        let layoutStart = CACurrentMediaTime()
        panel?.layoutNow()
        Log.timing.info("bar layout for new slot took \(Int((CACurrentMediaTime() - layoutStart) * 1000), privacy: .public) ms")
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
        CaptureTiming.mark("landed")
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
            createPR: state.createPR,
            environment: environment
        )
        SendLog.begin("env=\(environment.name) kind=\(environment.kind.rawValue) worktree=\(request.useWorktree) createPR=\(request.createPR) screenshots=\(request.attachments.count) text=\(state.text.count) chars")
        model.errorMessage = nil
        close()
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
                preferences.remember(environment: environment, useWorktree: state.useWorktree, createPR: state.createPR)
                onFinish(nil)
            } catch {
                SendLog.failure(String(describing: error))
                reopen(after: error)
            }
        }
    }

    /// Brings the composer back with the unsent draft and what went wrong.
    private func reopen(after error: Error) {
        model.errorMessage = "Couldn't send: \(SendFailure.message(for: error))"
        open()
    }

    private func ensureFolder() throws -> SnapFolder {
        if let folder { return folder }
        let created = try SnapFolder.create(in: ConfigStore.snapsDirectory)
        folder = created
        return created
    }

    private func close() {
        isOpen = false
        model.closeFolderMenu()
        focusWatch?.stop()
        focusWatch = nil
        interceptor.stop()
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
        landAllFlights()
        closePreview(animated: false)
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
            createPR: state.createPR,
            text: state.text,
            attachments: state.attachments.filter { FileManager.default.fileExists(atPath: $0.path) }
        )
    }
}
