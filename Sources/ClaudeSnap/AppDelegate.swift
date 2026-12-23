import AppKit
import ClaudeSnapCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var config = SnapConfig.defaults
    private let hotKeys = HotKeyCenter()
    private let preferences = Preferences()
    private let catalog = EnvironmentCatalog()
    private lazy var settingsModel = SettingsModel(preferences: preferences)
    private lazy var settingsWindow = SettingsWindowController(model: settingsModel)
    private var statusItem: NSStatusItem?
    private var session: SnapSession?
    /// Kept when the composer is closed without sending; cleared after a send.
    private var draft: SnapDraft?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make(settingsTarget: self)
        catalog.onChange = { [weak self] in
            guard let self else { return }
            settingsModel.reload(environments: catalog.allEnvironments)
        }
        installStatusItem()
        reloadConfig(reportProblems: true)
        // Warm up what opening the composer needs, so the first open is instant.
        ScreenCapturer.prefetch()
        ComposerPanel.prewarm()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                ScreenCapturer.invalidate()
                ScreenCapturer.prefetch()
            }
        }
    }

    /// claudesnap://snap opens the composer (handy for launchers like Raycast).
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.scheme == "claudesnap" }) else { return }
        if url.host == "selftest", CaptureSelfTest.isEnabled {
            if url.path == "/reopen" {
                CaptureSelfTest.runReopen(url: url, current: { [weak self] in self?.session }) { [weak self] in
                    self?.startSnap()
                }
                return
            }
            if session == nil { startSnap() }
            if let session { CaptureSelfTest.run(on: session, url: url) }
            return
        }
        if url.host == "probe", CaptureSelfTest.isEnabled {
            let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
            Task { await DesktopSender.probeMenus(query) }
            return
        }
        startSnap()
    }

    /// The hotkey toggles: a second press closes the open composer (keeping the draft).
    @objc func startSnap() {
        if let session {
            session.cancel()
            return
        }
        OpenTiming.begin()
        let effective = catalog.config(disabledFolders: preferences.disabledFolders)
        // Re-read Claude Desktop's folders in the background, for next time.
        catalog.refresh()
        OpenTiming.mark("environments ready")
        let newSession = SnapSession(config: effective, preferences: preferences, draft: draft) { [weak self] remaining in
            self?.draft = remaining
            self?.session = nil
        }
        session = newSession
        newSession.open()
    }

    @objc func openSettings() {
        catalog.refresh()
        settingsModel.reload(environments: catalog.allEnvironments)
        settingsWindow.show()
    }

    @objc private func reloadConfigFromMenu() {
        reloadConfig(reportProblems: true)
    }

    private func reloadConfig(reportProblems: Bool) {
        let result = ConfigStore.load()
        config = result.config
        catalog.reset(to: config)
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
        let settings = item("Settings…", #selector(openSettings))
        settings.keyEquivalent = ","
        menu.addItem(settings)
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
@MainActor
enum MainMenu {
    /// The app menu is what shows at the top left while Settings is open.
    static func make(settingsTarget: AppDelegate) -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "ClaudeSnap")
        let settings = NSMenuItem(title: "Settings…", action: #selector(AppDelegate.openSettings), keyEquivalent: ",")
        settings.target = settingsTarget
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide ClaudeSnap", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit ClaudeSnap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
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

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        window.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowItem.submenu = window
        main.addItem(windowItem)
        NSApp.windowsMenu = window
        return main
    }
}
