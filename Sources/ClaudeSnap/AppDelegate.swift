import AppKit
import ClaudeSnapCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var config = SnapConfig.defaults
    private let hotKeys = HotKeyCenter()
    private let preferences = Preferences()
    private var statusItem: NSStatusItem?
    private var session: SnapSession?
    /// Kept when the composer is closed without sending; cleared after a send.
    private var draft: SnapDraft?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        installStatusItem()
        reloadConfig(reportProblems: true)
    }

    /// claudesnap://snap opens the composer (handy for launchers like Raycast).
    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme == "claudesnap" }) else { return }
        startSnap()
    }

    /// The hotkey toggles: a second press closes the open composer (keeping the draft).
    @objc func startSnap() {
        if let session {
            session.cancel()
            return
        }
        // Re-read Claude Desktop's folders on every open, so new ones show up.
        let effective = DesktopFolderScanner.effectiveConfig(config)
        let newSession = SnapSession(config: effective, preferences: preferences, draft: draft) { [weak self] remaining in
            self?.draft = remaining
            self?.session = nil
        }
        session = newSession
        newSession.open()
    }

    @objc private func reloadConfigFromMenu() {
        reloadConfig(reportProblems: true)
    }

    private func reloadConfig(reportProblems: Bool) {
        let result = ConfigStore.load()
        config = result.config
        if let problem = result.problem, reportProblems {
            showAlert(title: "ClaudeSnap config problem", message: problem)
        }
        registerHotKey()
        statusItem?.menu = makeMenu()
    }

    private func registerHotKey() {
        do {
            let spec = try HotkeySpec.parse(config.hotkey)
            try hotKeys.register(spec) { [weak self] in self?.startSnap() }
        } catch {
            Log.app.error("Hotkey failed: \(String(describing: error), privacy: .public)")
            showAlert(
                title: "Could not set the ClaudeSnap hotkey",
                message: "\(config.hotkey): \(error)\n\nChange \"hotkey\" in \(ConfigStore.configURL.path) and choose Reload Config."
            )
        }
    }

    // MARK: - Menu bar

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "ClaudeSnap")
        item.menu = makeMenu()
        statusItem = item
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("New Snap (\(config.hotkey))", #selector(startSnap)))
        menu.addItem(.separator())
        menu.addItem(item("Edit Config…", #selector(openConfig)))
        menu.addItem(item("Reload Config", #selector(reloadConfigFromMenu)))
        menu.addItem(item("Show Snaps Folder", #selector(openSnapsFolder)))
        menu.addItem(item("Open Send Log", #selector(openSendLog)))
        menu.addItem(item("Screen Recording Settings…", #selector(openScreenRecordingSettings)))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit ClaudeSnap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }

    @objc private func openConfig() {
        _ = ConfigStore.load() // creates the file on first use
        NSWorkspace.shared.open(ConfigStore.configURL)
    }

    @objc private func openSendLog() {
        if !FileManager.default.fileExists(atPath: SendLog.fileURL.path) {
            SendLog.step("log created")
        }
        NSWorkspace.shared.open(SendLog.fileURL)
    }

    @objc private func openSnapsFolder() {
        try? FileManager.default.createDirectory(at: ConfigStore.snapsDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(ConfigStore.snapsDirectory)
    }

    @objc private func openScreenRecordingSettings() {
        ScreenCapturer.requestPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

/// A hidden main menu so standard editing shortcuts (copy, paste, undo…)
/// work in the composer even though the app has no Dock icon.
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu?.addItem(NSMenuItem(title: "Quit ClaudeSnap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }
}
