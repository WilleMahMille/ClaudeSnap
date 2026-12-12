import AppKit
import ClaudeSnapCore

/// Starts and sends a new session in Claude Desktop's Code tab without
/// bringing the app forward: every step goes through Accessibility (press
/// New, choose the folder, set Worktree, set the text, press Send), and each
/// step is checked before the next.
@MainActor
enum DesktopSender {
    static let bundleID = "com.anthropic.claudefordesktop"
    /// Shown only in a brand-new session's prompt; guards against ever
    /// typing into an existing conversation.
    static let newSessionPlaceholder = "Describe a task or ask a question"
    private static let promptDescription = "Prompt"
    private static let controlsDepth = 8

    enum SendError: Error, CustomStringConvertible {
        case notRunning
        case noAccessibility
        case dialogOpen
        case noNewButton
        case newSessionNotReady
        case newSessionHasText
        case folderUnavailable(String)
        case worktreeNotSet
        case textNotAccepted
        case notSent

        var description: String {
            switch self {
            case .notRunning:
                return "Claude Desktop isn't running. Open it, then send again."
            case .noAccessibility:
                return "ClaudeSnap needs Accessibility permission to send to Claude Desktop (System Settings › Privacy & Security › Accessibility)."
            case .dialogOpen:
                return "Claude Desktop is showing a dialog. Deal with it there, then send again."
            case .noNewButton:
                return "Couldn't find Claude Desktop's New button. Is the Code tab available?"
            case .newSessionNotReady:
                return "Claude Desktop didn't open a new Code session in time."
            case .newSessionHasText:
                return "Claude Desktop's new-session box already has text in it. Send or clear it there, then send again."
            case .folderUnavailable(let folder):
                return "Couldn't choose \(folder) in Claude Desktop's Folder menu. Start one session in it from Claude Desktop, then send again."
            case .worktreeNotSet:
                return "Couldn't set the Worktree option in Claude Desktop."
            case .textNotAccepted:
                return "Claude Desktop didn't accept the prompt text."
            case .notSent:
                return "The prompt is in a new Claude Desktop session but wasn't sent. Send it from there."
            }
        }
    }

    static func send(_ launch: DesktopLaunch, home: String) async throws {
        SendLog.step("Claude Desktop: folder=\(launch.folder) worktree=\(launch.useWorktree) prompt=\(launch.prompt.count) chars")
        guard AXIsProcessTrusted() else { throw SendError.noAccessibility }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            throw SendError.notRunning
        }
        SendLog.step("Claude Desktop pid \(app.processIdentifier), active=\(app.isActive)")
        let root = AXNode.application(pid: app.processIdentifier)
        // Electron only builds its accessibility tree once asked to.
        root.set("AXManualAccessibility", to: kCFBooleanTrue)

        let field = try await openNewSession(root)
        let controls = { field.ancestor(levels: controlsDepth).descendants() }
        try await chooseFolder(launch.folder, home: home, root: root, controls: controls)
        try await setWorktree(launch.useWorktree, controls: controls)
        try await submit(launch.prompt, in: field)
        SendLog.step("sent; frontmost app: \(SendLog.frontmost())")
    }

    // MARK: - Steps

    private static func openNewSession(_ root: AXNode) async throws -> AXNode {
        let tree = root.descendants()
        SendLog.step("read Claude Desktop's window tree (\(tree.count) elements)")
        if tree.contains(where: { $0.role == "AXSheet" || $0.label.hasPrefix("Trust workspace") }) {
            throw SendError.dialogOpen
        }
        guard let newButton = tree.first(where: { ["AXButton", "AXLink"].contains($0.role) && $0.label == "New" }) else {
            throw SendError.noNewButton
        }
        SendLog.step("pressed New: \(newButton.press())")
        guard let field = await poll(timeout: .seconds(5), { newSessionPrompt(in: root) }) else {
            // Never overwrite text someone left in the new-session box.
            let prompts = promptFields(in: root)
            SendLog.step("no empty new-session prompt; prompt fields: \(prompts.map(describe))")
            if prompts.contains(where: isNewSession) {
                throw SendError.newSessionHasText
            }
            throw SendError.newSessionNotReady
        }
        SendLog.step("new-session prompt ready")
        return field
    }

    private static func newSessionPrompt(in root: AXNode) -> AXNode? {
        promptFields(in: root).first { node in
            node.string("AXPlaceholderValue") == newSessionPlaceholder
                && (node.string(kAXValueAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private static func promptFields(in root: AXNode) -> [AXNode] {
        root.descendants().filter { $0.role == "AXTextArea" && $0.string(kAXDescriptionAttribute) == promptDescription }
    }

    /// A prompt box on the "New session" screen, whatever it holds.
    private static func isNewSession(_ field: AXNode) -> Bool {
        field.ancestor(levels: controlsDepth).descendants().contains { $0.role == "AXHeading" && $0.label == "New session" }
    }

    private static func describe(_ field: AXNode) -> String {
        let text = field.string(kAXValueAttribute) ?? ""
        return "placeholder=\(field.string("AXPlaceholderValue") ?? "none") text=\(text.count) chars newSessionScreen=\(isNewSession(field))"
    }

    private static func chooseFolder(_ folder: String, home: String, root: AXNode, controls: @escaping () -> [AXNode]) async throws {
        let showsTarget = { controls().contains { DesktopFolder.pickerShows($0.label, folder: folder, home: home) } }
        let picker = { controls().first { $0.role == "AXPopUpButton" && $0.label.hasPrefix("Folder: ") } }
        let pickerLabel = { picker()?.label ?? "no folder picker" }
        SendLog.step("folder picker shows \"\(pickerLabel())\"")
        if showsTarget() { return }
        let name = DesktopFolder.recentName(for: folder)
        let picked = await pickFromRecentList(name, controls: controls, done: showsTarget)
        if !picked, await pickFromFolderMenu(name, root: root, picker: picker, done: showsTarget) == false {
            SendLog.step("no matching folder; picker shows \"\(pickerLabel())\"")
            throw SendError.folderUnavailable(folder)
        }
        SendLog.step("folder picker now shows \"\(pickerLabel())\"")
    }

    /// The short "Recent folders" list on the new-session screen.
    private static func pickFromRecentList(_ name: String, controls: () -> [AXNode], done: () -> Bool) async -> Bool {
        guard let recent = controls()
            .first(where: { $0.role == "AXList" && $0.label == "Recent folders" })?
            .descendants()
            .first(where: { $0.role == "AXButton" && $0.label == name }) else {
            SendLog.step("\"\(name)\" not in the Recent folders list")
            return false
        }
        SendLog.step("pressed \"\(name)\" in Recent folders: \(recent.press())")
        return await poll(timeout: .seconds(2), { done() ? true : nil }) != nil
    }

    /// The Folder menu under the prompt: every recent folder, plus a search field.
    private static func pickFromFolderMenu(
        _ name: String, root: AXNode, picker: () -> AXNode?, done: () -> Bool
    ) async -> Bool {
        guard let menuButton = picker() else { return false }
        SendLog.step("opened Folder menu: \(menuButton.press())")
        let windows = { root.nodes(kAXWindowsAttribute).flatMap { $0.descendants() } }
        let findItem = { windows().first { $0.role == "AXMenuItem" && $0.label == name } }
        var item = await poll(timeout: .seconds(2), findItem)
        if item == nil, let search = windows().first(where: { $0.role == "AXTextField" && $0.label == "Search folders…" }) {
            SendLog.step("\"\(name)\" not listed; searching: \(search.set(kAXValueAttribute, to: name as CFString))")
            item = await poll(timeout: .seconds(2), findItem)
        }
        if let item {
            SendLog.step("pressed \"\(name)\" in the Folder menu: \(item.press())")
            if await poll(timeout: .seconds(2), { done() ? true : nil }) != nil { return true }
        }
        // Leave Claude Desktop as it was: close the menu if it is still open.
        if windows().contains(where: { $0.role == "AXMenuItem" && $0.label == "Open a folder" }) {
            SendLog.step("closed Folder menu: \(picker()?.press() ?? false)")
        }
        return false
    }

    private static func setWorktree(_ wanted: Bool, controls: @escaping () -> [AXNode]) async throws {
        let checkbox = { controls().first { $0.role == "AXCheckBox" && $0.label == "Worktree" } }
        guard let box = checkbox(), let current = box.number(kAXValueAttribute) else { throw SendError.worktreeNotSet }
        SendLog.step("Worktree is \(current == 1 ? "on" : "off"), want \(wanted ? "on" : "off")")
        if (current == 1) == wanted { return }
        box.press()
        let done = await poll(timeout: .seconds(1)) { checkbox()?.number(kAXValueAttribute).map { ($0 == 1) == wanted } == true ? true : nil }
        guard done != nil else { throw SendError.worktreeNotSet }
        SendLog.step("Worktree switched \(wanted ? "on" : "off")")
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
            field.ancestor(levels: 5).descendants().first { $0.role == "AXButton" && $0.label == "Send" }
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
