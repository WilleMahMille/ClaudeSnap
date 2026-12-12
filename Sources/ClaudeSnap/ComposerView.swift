import ClaudeSnapCore
import SwiftUI

struct ComposerView: View {
    @ObservedObject var model: ComposerModel
    @State private var editorHeight: CGFloat = 22

    private static let minEditorHeight: CGFloat = 22
    private static let maxEditorHeight: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.state.attachments.isEmpty {
                AttachmentStrip(attachments: model.state.attachments) { index in
                    model.update { $0.removingAttachment(at: index) }
                }
            }
            editor
            if let message = model.errorMessage ?? model.notice {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(model.errorMessage == nil ? Theme.secondary : Theme.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            toolbar
        }
        .padding(16)
        .frame(width: 640)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.panelBorder)
        )
        .environment(\.colorScheme, .dark)
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if model.state.text.isEmpty {
                Text(model.state.attachments.isEmpty
                     ? "Ask Claude Code… drag anywhere on screen to add a screenshot"
                     : "Ask Claude about this screenshot…")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.leading, 5)
                    .padding(.top, 2)
                    .allowsHitTesting(false)
            }
            ComposerTextEditor(
                text: model.state.text,
                contentHeight: $editorHeight,
                onTextChange: { model.setText($0) },
                onKeyAction: { model.perform($0) }
            )
            .frame(height: min(max(editorHeight, Self.minEditorHeight), Self.maxEditorHeight))
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            environmentMenu
            worktreeToggle

            Spacer(minLength: 8)

            Text("↩ send  ·  ⌘↩ new line")
                .font(.caption)
                .foregroundStyle(Theme.tertiary)

            Button(action: model.send) {
                Image(systemName: model.isBusy ? "hourglass" : "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 30, height: 30)
                    .background(model.state.canSend ? Theme.accent : Theme.sendDisabled, in: Circle())
                    .foregroundStyle(model.state.canSend ? Color.black : Theme.secondary)
            }
            .buttonStyle(.plain)
            .disabled(!model.state.canSend || model.isBusy)
            .help("Send (Return)")
        }
    }

    private var environmentMenu: some View {
        Menu {
            ForEach(Array(model.environments.enumerated()), id: \.offset) { index, env in
                Button {
                    model.update { $0.selectingEnvironment(at: index) }
                } label: {
                    Label(env.name, systemImage: index == model.state.environmentIndex ? "checkmark" : env.symbolName)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: model.currentEnvironment?.symbolName ?? "folder")
                Text(model.currentEnvironment?.name ?? "No environment")
                Text("⌘E").foregroundStyle(Theme.tertiary)
            }
            .foregroundStyle(Theme.text)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .modifier(PillBackground(active: false))
        .help(model.currentEnvironment.map { "\($0.kind.title): \($0.folder)" } ?? "")
    }

    private var worktreeToggle: some View {
        let supported = model.currentEnvironment?.supportsWorktree ?? false
        let active = supported && model.state.useWorktree
        return Button {
            model.update { $0.togglingWorktree() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.triangle.branch")
                Text("Worktree")
                Text("⌘T").foregroundStyle(active ? Theme.accent.opacity(0.6) : Theme.tertiary)
            }
        }
        .buttonStyle(PillButtonStyle(active: active))
        .disabled(!supported)
        .opacity(supported ? 1 : 0.45)
        .help(supported ? "Start Claude in a new git worktree" : "Worktrees need a Terminal environment")
    }
}

private struct AttachmentStrip: View {
    let attachments: [URL]
    let onRemove: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(attachments.enumerated()), id: \.offset) { index, url in
                    ZStack(alignment: .topTrailing) {
                        Thumbnail(url: url)
                        Button { onRemove(index) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.7))
                        }
                        .buttonStyle(.plain)
                        .padding(3)
                        .help("Remove screenshot")
                    }
                }
            }
        }
        .frame(height: 72)
    }
}

private struct Thumbnail: View {
    let url: URL

    var body: some View {
        Group {
            if let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo").foregroundStyle(Theme.secondary)
            }
        }
        .frame(width: 96, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.panelBorder))
    }
}

private struct PillBackground: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(active ? Theme.accent : Theme.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(active ? Theme.pillActive : Theme.pill, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? Theme.accent.opacity(0.55) : Color.clear))
    }
}

private struct PillButtonStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(PillBackground(active: active))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension SnapEnvironment {
    var symbolName: String {
        switch kind {
        case .terminal: return "terminal"
        case .desktop: return "macwindow"
        }
    }
}

extension EnvironmentKind {
    var title: String {
        switch self {
        case .terminal: return "Terminal"
        case .desktop: return "Claude Desktop (draft)"
        }
    }
}
