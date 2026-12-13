import AppKit

/// Calls `onLost` when keyboard focus leaves the composer for good: another
/// app comes to the front (⌘Tab, Dock, Mission Control), or another app's
/// window takes the keyboard (Spotlight, Raycast). Focus moving between
/// ClaudeSnap's own windows does not count, and neither does the app that
/// was in front when the composer opened becoming active again (a send
/// that failed hands focus back to it, possibly after the composer reopened).
@MainActor
final class FocusWatch {
    private weak var panel: NSPanel?
    private let ignoredApps: Set<pid_t>
    private let onLost: () -> Void
    private var tokens: [any NSObjectProtocol] = []

    init(panel: NSPanel, ignoring apps: [NSRunningApplication], onLost: @escaping () -> Void) {
        self.panel = panel
        self.ignoredApps = Set(apps.map(\.processIdentifier))
        self.onLost = onLost
        tokens = [
            NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.panelResignedKey() }
            },
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier
                MainActor.assumeIsolated { self?.appActivated(pid: pid) }
            },
        ]
    }

    /// Stops watching. Safe to call more than once.
    func stop() {
        tokens.forEach { token in
            NotificationCenter.default.removeObserver(token)
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        tokens = []
    }

    private func appActivated(pid: pid_t?) {
        guard !tokens.isEmpty, let pid, !ignoredApps.contains(pid) else { return }
        lost()
    }

    /// Checked a turn later: AppKit can briefly move key status while
    /// SwiftUI updates, and the panel takes it straight back.
    private func panelResignedKey() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.tokens.isEmpty, let panel = self.panel else { return }
            let keyIsElsewhere = !panel.isKeyWindow && NSApp.keyWindow == nil
            if keyIsElsewhere { self.lost() }
        }
    }

    private func lost() {
        stop()
        onLost()
    }
}
