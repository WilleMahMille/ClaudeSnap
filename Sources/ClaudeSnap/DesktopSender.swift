import AppKit
import ClaudeSnapCore

/// Starts and sends a new session in Claude Desktop's Code tab without
/// bringing the app forward: every step goes through Accessibility (press
/// New, choose the folder, set Worktree, set the text, press Send), and each
/// step is checked before the next.
@MainActor
enum DesktopSender {
    static let bundleID = "com.anthropic.claudefordesktop"
    private static let promptDescription = "Prompt"
    private static let pageSearchDepth = 14

    enum SendError: Error, CustomStringConvertible {
        case noAccessibility
        case dialogOpen
        case newSessionNotReady
        case newSessionHasText
        case folderUnavailable(String)
        case folderNameShared(String)
        case environmentUnavailable(String)
        case worktreeNotSet
        case environmentWorktreeDiffers(String, isOn: Bool)
        case textNotAccepted
        case notSent

        var description: String {
            switch self {
            case .noAccessibility:
                return "ClaudeSnap needs Accessibility permission to send to Claude Desktop (System Settings › Privacy & Security › Accessibility)."
            case .dialogOpen:
                return "Claude Desktop is showing a dialog. Deal with it there, then send again."
            case .newSessionNotReady:
                return "Claude Desktop didn't open a new Code session within \(openTimeout.components.seconds / 60) minutes."
            case .newSessionHasText:
                return "Claude Desktop's new-session box already has text in it. Send or clear it there, then send again."
            case .folderUnavailable(let folder):
                return "Couldn't choose \(folder) in Claude Desktop's Folder menu. Start one session in it from Claude Desktop, then send again."
            case .folderNameShared(let folder):
                return "Several folders are called \(DesktopFolder.recentName(for: folder)), and Claude Desktop shows only the name. Save \(folder) as an environment there, then pick that environment here."
            case .environmentUnavailable(let name):
                return "Couldn't choose the environment \(name) in Claude Desktop. Start one session in it from Claude Desktop, then send again."
            case .worktreeNotSet:
                return "Couldn't set the Worktree option in Claude Desktop."
            case .environmentWorktreeDiffers(let name, let isOn):
                return "Worktree is \(isOn ? "on" : "off") for \(name) in Claude Desktop, and ClaudeSnap couldn't change it. Change it there (Environment › Environments › \(name) settings) or press ⌘T here, then send again."
            case .textNotAccepted:
                return "Claude Desktop didn't accept the prompt text."
            case .notSent:
                return "The prompt is in a new Claude Desktop session but wasn't sent. Send it from there."
            }
        }
    }

    nonisolated static let openTimeout: Duration = .seconds(180)
    static let failureDump = SendLog.fileURL.deletingLastPathComponent().appendingPathComponent("claude-ax-failure.txt")

    static func send(_ launch: DesktopLaunch, home: String) async throws {
        SendLog.step("Claude Desktop \(claudeVersion()): folder=\(launch.folder) environment=\(launch.claudeEnvironment ?? "none") worktree=\(launch.useWorktree) prompt=\(launch.prompt.count) chars")
        guard AXIsProcessTrusted() else { throw SendError.noAccessibility }
        do {
            let (_, page) = try await openNewSession()
            let controls = { page.descendants() }
            if let name = launch.claudeEnvironment {
                try await chooseEnvironment(name, controls: controls)
            } else {
                try await chooseFolder(launch.folder, home: home, root: root(), controls: controls)
            }
            try await setWorktree(launch.useWorktree, environment: launch.claudeEnvironment, root: root(), controls: controls)
            guard let field = await poll(timeout: .seconds(2), { controls().first { isPromptField($0) && !hasText($0) } }) else {
                throw SendError.newSessionNotReady
            }
            try await submit(launch.prompt, in: field)
            SendLog.step("sent; frontmost app: \(SendLog.frontmost())")
        } catch {
            dumpTree(to: failureDump)
            SendLog.step("saved Claude Desktop's accessibility tree to \(failureDump.path)")
            throw error
        }
    }

    // MARK: - Steps

    private static func runningClaude() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }
    }

    private static func root() -> AXNode {
        guard let app = runningClaude() else { return AXNode(element: AXUIElementCreateSystemWide()) }
        let root = AXNode.application(pid: app.processIdentifier)
        // Electron only builds its accessibility tree once asked to.
        root.set("AXManualAccessibility", to: kCFBooleanTrue)
        return root
    }

    private static func openNewSession() async throws -> (field: AXNode, page: AXNode) {
        let deadline = ContinuousClock.now + openTimeout
        var attempt = 0
        while ContinuousClock.now < deadline {
            attempt += 1
            guard runningClaude() != nil else {
                await launchClaude()
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            let root = root()
            let tree = root.descendants()
            if tree.contains(where: { $0.role == "AXSheet" || $0.label.hasPrefix("Trust workspace") }) {
                throw SendError.dialogOpen
            }
            if promptFields(in: root).contains(where: { hasText($0) && newSessionPage(of: $0) != nil }) {
                throw SendError.newSessionHasText
            }
            if pressNew(in: tree, root: root, useLink: attempt > 2) {
                if let found = await poll(timeout: .seconds(15), { newSessionPrompt(in: root) }) {
                    SendLog.step("new-session prompt ready")
                    return found
                }
                if promptFields(in: root).contains(where: { hasText($0) && newSessionPage(of: $0) != nil }) {
                    throw SendError.newSessionHasText
                }
                SendLog.step("the new session didn't appear; trying again")
            } else {
                SendLog.step("found no way to open a new session (\(tree.count) elements); trying again")
            }
            try? await Task.sleep(for: .seconds(2))
        }
        throw SendError.newSessionNotReady
    }

    private static func launchClaude() async {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        SendLog.step("Claude Desktop isn't running; starting it")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func pressNew(in tree: [AXNode], root: AXNode, useLink: Bool) -> Bool {
        let isNewButton = { (node: AXNode) in
            ["AXButton", "AXLink"].contains(node.role) && (node.label == "New" || node.label.hasPrefix("New session in "))
        }
        if let button = tree.first(where: isNewButton) {
            SendLog.step("pressed \"\(button.label)\": \(button.press())")
            return true
        }
        if useLink, let link = URL(string: "claude://code/new") {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.open(link, configuration: configuration)
            SendLog.step("opened claude://code/new")
            return true
        }
        let menuItem = root.nodes("AXMenuBar").flatMap { $0.descendants() }
            .first { $0.role == "AXMenuItem" && $0.string(kAXTitleAttribute) == "New Session" }
        if let menuItem {
            SendLog.step("pressed File › New Session: \(menuItem.press())")
            return true
        }
        return false
    }

    private static func newSessionPrompt(in root: AXNode) -> (field: AXNode, page: AXNode)? {
        for field in promptFields(in: root) where !hasText(field) {
            if let page = newSessionPage(of: field) { return (field, page) }
        }
        return nil
    }

    private static func newSessionPage(of field: AXNode) -> AXNode? {
        var node = field
        for _ in 0..<pageSearchDepth {
            guard let parent = node.parent else { return nil }
            node = parent
            let below = node.descendants()
            guard below.filter(isPromptField).count == 1 else { return nil }
            if below.contains(where: { $0.role == "AXHeading" && $0.label == "New session" }) {
                return node
            }
        }
        return nil
    }

    private static func hasText(_ field: AXNode) -> Bool {
        !(field.string(kAXValueAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func promptFields(in root: AXNode) -> [AXNode] {
        root.descendants().filter(isPromptField)
    }

    private static func isPromptField(_ node: AXNode) -> Bool {
        node.role == "AXTextArea" && node.string(kAXDescriptionAttribute) == promptDescription
    }

    private static func picker(in controls: [AXNode]) -> AXNode? {
        controls.first {
            $0.role == "AXPopUpButton"
                && ($0.label.hasPrefix("Folder: ") || $0.label.hasPrefix(DesktopEnvironmentName.pickerPrefix))
        }
    }

    private static func chooseFolder(_ folder: String, home: String, root: AXNode, controls: @escaping () -> [AXNode]) async throws {
        let name = DesktopFolder.recentName(for: folder)
        if DesktopFolder.sharesName(folder, with: DesktopFolderScanner.recentFolders()) {
            throw SendError.folderNameShared(folder)
        }
        let names = knownEnvironmentNames(plus: name)
        let showsTarget = {
            controls().contains {
                DesktopFolder.pickerShows($0.label, folder: folder, home: home)
                    || DesktopEnvironmentName.shownInPicker($0.label, among: names) == name
            }
        }
        let picker = { Self.picker(in: controls()) }
        let pickerLabel = { picker()?.label ?? "no folder picker" }
        SendLog.step("folder picker shows \"\(pickerLabel())\"")
        if showsTarget() { return }
        let picked = await pickFromRecentList(name, among: names, controls: controls, done: showsTarget)
        if !picked, await pickFromFolderMenu(name, root: root, picker: picker, done: showsTarget) == false {
            SendLog.step("no matching folder; picker shows \"\(pickerLabel())\"")
            throw SendError.folderUnavailable(folder)
        }
        SendLog.step("folder picker now shows \"\(pickerLabel())\"")
    }

    private static func knownEnvironmentNames(plus name: String) -> Set<String> {
        Set(DesktopFolderScanner.presetEnvironments().compactMap(\.claudeEnvironment)).union([name])
    }

    private static func chooseEnvironment(_ name: String, controls: @escaping () -> [AXNode]) async throws {
        let names = knownEnvironmentNames(plus: name)
        let picker = { Self.picker(in: controls()) }
        let showsTarget = { picker().flatMap { DesktopEnvironmentName.shownInPicker($0.label, among: names) } == name }
        SendLog.step("environment picker shows \"\(picker()?.label ?? "no environment picker")\"")
        if showsTarget() { return }
        if await pickFromRecentList(name, among: names, controls: controls, done: showsTarget) { return }
        if await pickFromEnvironmentsMenu(name, among: names, root: root(), picker: picker, done: showsTarget) { return }
        SendLog.step("no matching environment; picker shows \"\(picker()?.label ?? "no environment picker")\"")
        throw SendError.environmentUnavailable(name)
    }

    /// The short list of recent folders or environments on the new-session screen.
    private static func pickFromRecentList(
        _ name: String, among names: Set<String>, controls: () -> [AXNode], done: @escaping () -> Bool
    ) async -> Bool {
        let lists = controls().filter {
            $0.role == "AXList" && ($0.label == "Recent folders" || $0.label.localizedCaseInsensitiveContains("environments"))
        }
        guard let button = lists.flatMap({ $0.descendants() })
            .first(where: { $0.role == "AXButton" && DesktopEnvironmentName.match($0.label, among: names) == name }) else {
            SendLog.step("\"\(name)\" not in the recent list")
            return false
        }
        SendLog.step("pressed \"\(button.label)\" in the recent list: \(button.press())")
        return await poll(timeout: .seconds(15), { done() ? true : nil }) != nil
    }

    /// Claude Desktop 19: the Environment menu's Environments submenu lists every saved environment.
    private static func pickFromEnvironmentsMenu(
        _ name: String, among names: Set<String>, root: AXNode, picker: () -> AXNode?, done: @escaping () -> Bool
    ) async -> Bool {
        guard let menuButton = picker() else { return false }
        SendLog.step("opened Environment menu: \(menuButton.press())")
        let items = { root.nodes(kAXWindowsAttribute).flatMap { $0.descendants() }.filter { $0.role.hasPrefix("AXMenuItem") } }
        let title = { (item: AXNode) in item.string(kAXTitleAttribute) ?? "" }
        let findItem = { items().first { DesktopEnvironmentName.match(title($0), among: names) == name && title($0).contains("environment") } }
        var item = await poll(timeout: .milliseconds(300), findItem)
        if item == nil, let submenu = await poll(timeout: .seconds(2), { items().first { title($0) == "Environments" } }) {
            SendLog.step("opened Environments submenu: \(submenu.press())")
            item = await poll(timeout: .seconds(2), findItem)
        }
        if let item {
            SendLog.step("pressed \"\(title(item))\" in the Environment menu: \(item.press())")
            if await poll(timeout: .seconds(15), { done() ? true : nil }) != nil { return true }
        } else {
            SendLog.step("\"\(name)\" not in the Environments menu: \(items().map(title))")
        }
        if !items().isEmpty {
            SendLog.step("closed Environment menu: \(picker()?.press() ?? false)")
        }
        return false
    }

    /// The Folder menu under the prompt: every recent folder, plus a search field.
    private static func pickFromFolderMenu(
        _ name: String, root: AXNode, picker: () -> AXNode?, done: () -> Bool
    ) async -> Bool {
        guard let menuButton = picker() else { return false }
        SendLog.step("opened Folder menu: \(menuButton.press())")
        let windows = { root.nodes(kAXWindowsAttribute).flatMap { $0.descendants() } }
        let findItem = { windows().first { $0.role == "AXMenuItem" && DesktopEnvironmentName.match($0.label, among: [name]) == name } }
        var item = await poll(timeout: .seconds(2), findItem)
        if item == nil, let search = windows().first(where: { $0.role == "AXTextField" && ["Search folders…", "Search"].contains($0.label) }) {
            SendLog.step("\"\(name)\" not listed; searching: \(search.set(kAXValueAttribute, to: name as CFString))")
            item = await poll(timeout: .seconds(2), findItem)
        }
        if let item {
            SendLog.step("pressed \"\(name)\" in the Folder menu: \(item.press())")
            if await poll(timeout: .seconds(2), { done() ? true : nil }) != nil { return true }
        }
        // Leave Claude Desktop as it was: close the menu if it is still open.
        if windows().contains(where: { $0.role.hasPrefix("AXMenuItem") && $0.label == "Open a folder" }) {
            SendLog.step("closed Folder menu: \(picker()?.press() ?? false)")
        }
        return false
    }

    private static func setWorktree(_ wanted: Bool, environment: String?, root: AXNode, controls: @escaping () -> [AXNode]) async throws {
        let checkbox = { controls().first { $0.role == "AXCheckBox" && $0.label == "Worktree" } }
        if let box = checkbox(), let current = box.number(kAXValueAttribute) {
            SendLog.step("Worktree is \(current == 1 ? "on" : "off"), want \(wanted ? "on" : "off")")
            if (current == 1) == wanted { return }
            box.press()
            let done = await poll(timeout: .seconds(1)) { checkbox()?.number(kAXValueAttribute).map { ($0 == 1) == wanted } == true ? true : nil }
            guard done != nil else { throw SendError.worktreeNotSet }
            return SendLog.step("Worktree switched \(wanted ? "on" : "off")")
        }
        let runsOnPrefix = "Runs on: "
        let picker = { controls().first { $0.role == "AXPopUpButton" && $0.label.hasPrefix(runsOnPrefix) } }
        guard let shown = await poll(timeout: .seconds(1), { picker()?.label }) else {
            if let environment, let saved = DesktopFolderScanner.savedWorktree(for: environment) {
                SendLog.step("no Runs on menu; \(environment) is saved with Worktree \(saved ? "on" : "off"), want \(wanted ? "on" : "off")")
                if saved == wanted { return }
                let environmentPicker = { Self.picker(in: controls()) }
                let names = knownEnvironmentNames(plus: environment)
                let showsTarget = { environmentPicker().flatMap { DesktopEnvironmentName.shownInPicker($0.label, among: names) } == environment }
                guard await saveWorktree(wanted, for: environment, root: root, picker: environmentPicker) else {
                    throw SendError.environmentWorktreeDiffers(environment, isOn: saved)
                }
                guard await pickFromEnvironmentsMenu(environment, among: names, root: root, picker: environmentPicker, done: showsTarget) else {
                    throw SendError.environmentUnavailable(environment)
                }
                return
            }
            if wanted { throw SendError.worktreeNotSet }
            return SendLog.step("no Worktree option; not needed")
        }
        SendLog.step("\"\(shown)\", want Worktree \(wanted ? "on" : "off")")
        if wanted && shown == runsOnPrefix + "Worktree" { return }
        let items = { root.nodes(kAXWindowsAttribute).flatMap { $0.descendants() }.filter { $0.role.hasPrefix("AXMenuItem") } }
        let worktreeItem = { items().first { $0.string(kAXTitleAttribute) == "Worktree" } }
        let isOn = { worktreeItem()?.number(kAXValueAttribute).map { $0 == 1 } }
        let closeMenu = {
            guard worktreeItem() != nil else { return }
            SendLog.step("closed Runs on menu: \(picker()?.press() ?? false)")
            _ = await poll(timeout: .seconds(1)) { worktreeItem() == nil ? true : nil }
        }
        let openMenu = {
            guard worktreeItem() == nil else { return }
            SendLog.step("opened Runs on menu: \(picker()?.press() ?? false)")
            _ = await poll(timeout: .seconds(2), worktreeItem)
        }
        await openMenu()
        SendLog.step("Runs on menu items: \(items().map(\.label))")
        guard let item = worktreeItem(), let current = isOn() else {
            await closeMenu()
            if wanted || shown == runsOnPrefix + "Worktree" { throw SendError.worktreeNotSet }
            return SendLog.step("no Worktree item; not needed")
        }
        SendLog.step("Worktree item is \(current ? "on" : "off")")
        if current != wanted {
            SendLog.step("pressed \"Worktree\" in the Runs on menu: \(item.press())")
            if await poll(timeout: .seconds(1), { isOn() == wanted ? true : nil }) == nil {
                await openMenu()
            }
        }
        let confirmed = await poll(timeout: .seconds(2)) { isOn() == wanted ? true : nil } != nil
        await closeMenu()
        if confirmed {
            return SendLog.step("Worktree is \(wanted ? "on" : "off"); Runs on shows \"\(picker()?.label ?? "")\"")
        }
        SendLog.step("Worktree item still \(isOn().map { $0 ? "on" : "off" } ?? "unknown")")
        throw SendError.worktreeNotSet
    }

    private static func saveWorktree(_ wanted: Bool, for environment: String, root: AXNode, picker: () -> AXNode?) async -> Bool {
        let nodes = { root.nodes(kAXWindowsAttribute).flatMap { $0.descendants() } }
        let dialog = { nodes().first { $0.role == "AXGroup" && $0.label == "Edit environment" } }
        guard dialog() == nil else {
            SendLog.step("environment settings are already open; left them alone")
            return false
        }
        let settingsButton = { nodes().first { $0.role == "AXButton" && $0.label == "\(environment), settings" } }
        SendLog.step("opened Environment menu: \(picker()?.press() ?? false)")
        let submenu = await poll(timeout: .seconds(2)) {
            nodes().first { $0.role.hasPrefix("AXMenuItem") && $0.string(kAXTitleAttribute) == "Environments" }
        }
        SendLog.step("opened Environments submenu: \(submenu?.press() ?? false)")
        guard let button = await poll(timeout: .seconds(2), settingsButton) else {
            SendLog.step("no settings button for \"\(environment)\"; closed the menu: \(picker()?.press() ?? false)")
            return false
        }
        SendLog.step("opened \(environment)'s settings: \(button.press())")
        let inDialog = { (role: String, matches: (AXNode) -> Bool) in
            (dialog()?.descendants() ?? []).filter { $0.role == role && matches($0) }
        }
        let boxes = { inDialog("AXCheckBox") { $0.label.hasPrefix("Worktree for ") } }
        let press = { (title: String) in inDialog("AXButton") { $0.label == title }.first?.press() ?? false }
        let isOn = { boxes().first?.number(kAXValueAttribute).map { $0 == 1 } }
        _ = await poll(timeout: .seconds(5)) { boxes().first }
        let named = !inDialog("AXTextField") { $0.label == "Name" && $0.string(kAXValueAttribute) == environment }.isEmpty
        guard named, boxes().count == 1 else {
            SendLog.step("settings show \(boxes().count) Worktree boxes, name matches: \(named); cancelled: \(press("Cancel"))")
            return false
        }
        if isOn() != wanted { SendLog.step("pressed the Worktree box: \(boxes().first?.press() ?? false)") }
        guard await poll(timeout: .seconds(2), { isOn() == wanted ? true : nil }) != nil else {
            SendLog.step("the Worktree box didn't change; cancelled: \(press("Cancel"))")
            return false
        }
        SendLog.step("saved the settings: \(press("Save"))")
        let done = await poll(timeout: .seconds(5)) {
            dialog() == nil && DesktopFolderScanner.savedWorktree(for: environment) == wanted ? true : nil
        }
        if dialog() != nil { SendLog.step("settings still open; cancelled: \(press("Cancel"))") }
        SendLog.step("\(environment) is now saved with Worktree \(wanted ? "on" : "off"): \(done != nil)")
        return done != nil
    }

    private static func submit(_ prompt: String, in field: AXNode) async throws {
        let setOK = field.set(kAXValueAttribute, to: prompt as CFString)
        SendLog.step("set prompt text: \(setOK)")
        guard setOK else { throw SendError.textNotAccepted }
        // The editor may store line breaks differently, so compare the words.
        let accepted = await poll(timeout: .seconds(1)) {
            PromptText.sameWords(field.string(kAXValueAttribute) ?? "", prompt) ? true : nil
        }
        guard accepted != nil else {
            let shown = field.string(kAXValueAttribute) ?? "nil"
            SendLog.step("prompt reads back as \(shown.debugDescription), expected \(prompt.debugDescription)")
            field.set(kAXValueAttribute, to: "" as CFString)
            throw SendError.textNotAccepted
        }
        // The Send button only appears once the field has text.
        let send = await poll(timeout: .seconds(2)) {
            (1...8).lazy
                .compactMap { field.ancestor(levels: $0).descendants(limit: 400).first { $0.role == "AXButton" && $0.label == "Send" } }
                .first
        }
        SendLog.step("prompt text confirmed")
        guard let send else {
            SendLog.step("no Send button appeared")
            throw SendError.notSent
        }
        let pressed = send.press()
        SendLog.step("pressed Send: \(pressed)")
        guard pressed else { throw SendError.notSent }
        let cleared = await poll(timeout: .seconds(4)) {
            (field.string(kAXValueAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? true : nil
        }
        guard cleared != nil else {
            SendLog.step("prompt still holds text after Send")
            throw SendError.notSent
        }
        SendLog.step("prompt cleared: Claude Desktop took the message")
    }

    private static func claudeVersion() -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let version = Bundle(url: url)?.infoDictionary?["CFBundleShortVersionString"] as? String else { return "?" }
        return version
    }

    /// claudesnap://probe opens a new session and writes each new-session menu's
    /// accessibility tree next to the send log, to see what a Claude update changed.
    static func probeMenus(_ query: [String: String] = [:]) async {
        let dir = SendLog.fileURL.deletingLastPathComponent()
        SendLog.step("──── probe: Claude Desktop \(claudeVersion())")
        guard AXIsProcessTrusted(), let (_, page) = try? await openNewSession() else {
            return SendLog.step("probe: no new session")
        }
        let root = root()
        let controls = { page.descendants() }
        if query["env"] != nil || query["folder"] != nil {
            let env = query["env"] ?? query["folder"] ?? ""
            do {
                if let folder = query["folder"] {
                    try await chooseFolder(folder, home: NSHomeDirectory(), root: root, controls: controls)
                } else {
                    try await chooseEnvironment(env, controls: controls)
                }
                if let worktree = query["worktree"] { try await setWorktree(worktree == "1", environment: query["env"], root: root, controls: controls) }
                SendLog.step("probe: set env=\(env) worktree=\(query["worktree"] ?? "-")")
                SendLog.step("probe: prompt still on the page: \(controls().contains { isPromptField($0) && !hasText($0) })")
            } catch {
                SendLog.step("probe: FAILED \(error)")
            }
            SendLog.step("probe: pickers \(controls().filter { $0.role == "AXPopUpButton" }.map(\.label))")
            dumpTree(to: dir.appendingPathComponent("probe-page.txt"))
            return
        }
        dumpTree(to: dir.appendingPathComponent("probe-page.txt"))
        for (prefix, file, submenu) in [("Environment: ", "probe-environment.txt", "Environments"), ("Runs on: ", "probe-runs-on.txt", "Other machines")] as [(String, String, String?)] {
            let picker = { controls().first { $0.role == "AXPopUpButton" && $0.label.hasPrefix(prefix) } }
            guard let button = picker() else {
                SendLog.step("probe: no \(prefix) picker")
                continue
            }
            SendLog.step("probe: opened \(button.label): \(button.press())")
            try? await Task.sleep(for: .milliseconds(800))
            dumpTree(to: dir.appendingPathComponent(file))
            let items = { root.nodes(kAXWindowsAttribute).flatMap { $0.descendants() }.filter { $0.role.hasPrefix("AXMenuItem") || $0.role == "AXButton" && $0.label.isEmpty == false } }
            SendLog.step("probe: \(prefix) items \(items().filter { $0.role.hasPrefix("AXMenuItem") }.map(\.label))")
            if let submenu, let item = items().first(where: { $0.string(kAXTitleAttribute) == submenu }) {
                SendLog.step("probe: pressed \(submenu): \(item.press())")
                try? await Task.sleep(for: .milliseconds(800))
                dumpTree(to: dir.appendingPathComponent("probe-\(submenu.lowercased().replacingOccurrences(of: " ", with: "-")).txt"))
                SendLog.step("probe: after \(submenu) items \(items().filter { $0.role.hasPrefix("AXMenuItem") }.map(\.label))")
            }
            if let source = CGEventSource(stateID: .combinedSessionState), let app = runningClaude() {
                for keyDown in [true, false] { CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: keyDown)?.postToPid(app.processIdentifier) }
            }
            try? await Task.sleep(for: .milliseconds(500))
            if items().contains(where: { $0.role.hasPrefix("AXMenuItem") && $0.string(kAXTitleAttribute) != nil && picker() != nil }) {
                SendLog.step("probe: closed with picker press: \(picker()?.press() ?? false)")
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        SendLog.step("probe: done")
    }

    private static func dumpTree(to url: URL) {
        var lines = ["Claude Desktop \(claudeVersion())"]
        func walk(_ node: AXNode, _ depth: Int) {
            guard lines.count < 40_000, depth < 80 else { return }
            var parts = [node.role]
            let textRoles = ["AXStaticText", "AXTextArea", "AXTextField"]
            let attributes = [("title", kAXTitleAttribute), ("desc", kAXDescriptionAttribute)]
                + (textRoles.contains(node.role) ? [] : [("value", kAXValueAttribute)])
            for (key, attribute) in attributes {
                if let text = node.string(attribute), !text.isEmpty {
                    parts.append("\(key)=\"\(text.prefix(80).replacingOccurrences(of: "\n", with: " "))\"")
                }
            }
            if node.string(kAXValueAttribute) == nil, let number = node.number(kAXValueAttribute) {
                parts.append("value#=\(number)")
            }
            lines.append(String(repeating: "  ", count: depth) + parts.joined(separator: " "))
            node.children.forEach { walk($0, depth + 1) }
        }
        walk(root(), 0)
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// Re-checks `probe` every 100 ms until it returns a value or time runs out.
    private static func poll<T>(timeout: Duration, _ probe: () -> T?) async -> T? {
        let deadline = ContinuousClock.now + timeout
        while true {
            if let value = probe() { return value }
            guard ContinuousClock.now < deadline else { return nil }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
