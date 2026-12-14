import AppKit
import ClaudeSnapCore
import SwiftUI

/// What the Settings window shows and changes. Settings are saved as they
/// are toggled, like macOS's own settings windows.
@MainActor
final class SettingsModel: ObservableObject {
    @Published private(set) var environments: [SnapEnvironment] = []
    @Published private(set) var disabledFolders: Set<String> = []
    @Published var animateOpening: Bool {
        didSet { preferences.animateOpening = animateOpening }
    }
    private let preferences: Preferences

    init(preferences: Preferences) {
        self.preferences = preferences
        animateOpening = preferences.animateOpening
    }

    func reload(environments: [SnapEnvironment]) {
        self.environments = environments
        disabledFolders = preferences.disabledFolders
    }

    func isEnabled(_ environment: SnapEnvironment) -> Bool {
        !disabledFolders.contains(environment.folder)
    }

    /// The last environment that is on cannot be turned off.
    func canToggle(_ environment: SnapEnvironment) -> Bool {
        !isEnabled(environment)
            || EnvironmentFilter.canDisable(environment, in: environments, disabledFolders: disabledFolders)
    }

    func setEnabled(_ enabled: Bool, for environment: SnapEnvironment) {
        guard enabled || canToggle(environment) else { return }
        preferences.setEnvironment(folder: environment.folder, enabled: enabled)
        disabledFolders = preferences.disabledFolders
    }
}

/// A standard titled window. While it is open ClaudeSnap acts as a regular
/// app (Dock icon, its own menu at the top left with Settings… ⌘,), and
/// goes back to being menu-bar only when it closes.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private static let size = NSSize(width: 460, height: 420)

    private let model: SettingsModel
    private var window: NSWindow?

    init(model: SettingsModel) {
        self.model = model
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ClaudeSnap Settings"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
        window.setContentSize(Self.size)
        window.delegate = self
        return window
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

private struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle("Animate opening", isOn: $model.animateOpening)
            } header: {
                Text("Composer")
            } footer: {
                Text("A quick fade and rise (0.1 s) when the bar appears.")
                    .foregroundStyle(.secondary)
            }
            Section {
                if model.environments.isEmpty {
                    Text("No environments yet. Start a Code session in Claude Desktop, or add folders to config.json.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.environments, id: \.folder) { environment in
                    Toggle(isOn: binding(for: environment)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(environment.name)
                            Text(environment.location)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .disabled(!model.canToggle(environment))
                }
            } header: {
                Text("Environments")
            } footer: {
                Text("Turned-off environments are skipped by ⌘E and hidden from the composer's folder menu. At least one stays on.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 300)
    }

    private func binding(for environment: SnapEnvironment) -> Binding<Bool> {
        Binding(
            get: { model.isEnabled(environment) },
            set: { model.setEnabled($0, for: environment) }
        )
    }
}
