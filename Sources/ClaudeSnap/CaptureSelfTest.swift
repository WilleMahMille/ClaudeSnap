import AppKit
import ClaudeSnapCore

/// claudesnap://selftest?drags=8&ms=300 replays drags through the session's
/// own drag handling, so capture timing can be measured without a mouse.
/// The timings land in the "timing" log (see CaptureTiming). Off unless
/// turned on with:
/// defaults write io.github.willemahmille.claudesnap CaptureSelfTest -bool true
@MainActor
enum CaptureSelfTest {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "CaptureSelfTest") }

    private static let tick: Duration = .milliseconds(8)
    private static let pause: Duration = .milliseconds(900)

    static func run(on session: SnapSession, url: URL) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String, _ fallback: Int) -> Int {
            query.first { $0.name == name }?.value.flatMap(Int.init) ?? fallback
        }
        if url.path == "/chips" {
            runChips(
                on: session, toggles: min(20, max(1, value("toggles", 7))), gapMs: min(500, max(16, value("ms", 70))),
                createPRFirst: value("prfirst", 0) == 1
            )
            return
        }
        let drags = min(20, max(1, value("drags", 1)))
        let dragMs = min(3000, max(16, value("ms", 300)))
        Task {
            try? await Task.sleep(for: pause)
            for index in 0..<drags {
                await drag(on: session, index: index, milliseconds: dragMs)
                try? await Task.sleep(for: pause)
            }
        }
    }

    /// Spams Worktree and turns Create PR on once (before or after), like
    /// clicking the chips, while recording the controls row frame by frame
    /// into ~/Library/Caches/ClaudeSnapSelfTest/chips.
    private static func runChips(on session: SnapSession, toggles: Int, gapMs: Int, createPRFirst: Bool) {
        Task {
            try? await Task.sleep(for: pause)
            let folder = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Caches/ClaudeSnapSelfTest/chips")
            try? FileManager.default.removeItem(at: folder)
            let recorder = WindowRecorder(folder: folder)
            if let number = session.composerWindowNumber {
                do {
                    try await recorder.start(
                        windowNumber: number,
                        region: CGRect(x: 90, y: ComposerPanel.height - 52, width: 340, height: 48),
                        scale: NSScreen.main?.backingScaleFactor ?? 2
                    )
                } catch {
                    Log.timing.error("chips: recorder failed: \(String(describing: error), privacy: .public)")
                }
            }
            try? await Task.sleep(for: .milliseconds(200))
            if createPRFirst { toggleCreatePR(on: session) }
            for _ in 0..<toggles {
                Log.timing.info("chips: toggle Worktree")
                session.simulateToggle(worktree: true)
                try? await Task.sleep(for: .milliseconds(gapMs))
            }
            if !createPRFirst { toggleCreatePR(on: session) }
            try? await Task.sleep(for: .milliseconds(800))
            await recorder.stop()
            Log.timing.info("chips: recording done")
        }
    }

    private static func toggleCreatePR(on session: SnapSession) {
        Log.timing.info("chips: toggle Create PR")
        session.simulateToggle(worktree: false)
    }

    /// Quartz global coordinates on the main display.
    private static func drag(on session: SnapSession, index: Int, milliseconds: Int) async {
        let start = CGPoint(x: 300 + CGFloat(index % 4) * 60, y: 200 + CGFloat(index % 3) * 40)
        let size = CGSize(width: 320, height: 200)
        let steps = max(2, milliseconds / 8)
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let rect = CGRect(origin: start, size: CGSize(width: size.width * t, height: size.height * t))
            session.simulate(.selectionChanged(anchor: start, rect: rect))
            try? await Task.sleep(for: tick)
        }
        session.simulate(.selectionFinished(anchor: start, rect: CGRect(origin: start, size: size)))
    }

    /// claudesnap://selftest/reopen?cycles=N&lines=L types L lines into the
    /// field, then closes and reopens the composer N times, logging the
    /// height the text needs against the height shown after each reopen.
    /// `toggle` presses the hotkey; `current` is the open session, if any.
    static func runReopen(
        url: URL, current: @escaping @MainActor () -> SnapSession?, toggle: @escaping @MainActor () -> Void
    ) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String, _ fallback: Int) -> Int {
            query.first { $0.name == name }?.value.flatMap(Int.init) ?? fallback
        }
        let cycles = min(20, max(1, value("cycles", 5)))
        let lines = min(12, max(1, value("lines", 3)))
        let wrap = value("wrap", 0) == 1
        let text = wrap
            ? String(repeating: "A long line of text that wraps in the field. ", count: lines * 2)
            : (1...lines).map { "Line \($0) of the prompt" }.joined(separator: "\n")
        Task {
            if current() == nil { toggle() }
            try? await Task.sleep(for: pause)
            current()?.simulateText(text)
            try? await Task.sleep(for: pause)
            probe(current(), label: "typed")
            for cycle in 1...cycles {
                if current() != nil { toggle() }  // closes, keeping the draft
                try? await Task.sleep(for: .milliseconds(400))
                if current() == nil { toggle() }  // opens with the draft
                var elapsed = 0
                for delay in [0, 16, 50, 150, 400, 900] {
                    try? await Task.sleep(for: .milliseconds(delay - elapsed))
                    elapsed = delay
                    probe(current(), label: "reopen \(cycle) +\(delay)ms")
                }
            }
            Log.timing.info("reopen: done")
        }
    }

    private static func probe(_ session: SnapSession?, label: String) {
        guard let heights = session?.editorHeights else {
            Log.timing.info("reopen: \(label, privacy: .public) no editor")
            return
        }
        let ok = heights.shown + 0.5 >= min(heights.needed, 180)
        Log.timing.info("reopen: \(label, privacy: .public) needed \(heights.needed, privacy: .public) shown \(heights.shown, privacy: .public) \(ok ? "ok" : "CLIPPED", privacy: .public)")
    }
}
