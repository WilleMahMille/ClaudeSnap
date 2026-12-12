import ClaudeSnapCore
import SwiftUI

/// A thin glass bar: one input row, with screenshots and messages stacking
/// above it. It sits at the bottom of its window, so it grows upward.
struct ComposerView: View {
    nonisolated static let rootSpace = "composerRoot"
    static let growAnimation = Animation.spring(duration: 0.35, bounce: 0.15)

    @ObservedObject var model: ComposerModel
    @State private var editorHeight: CGFloat = ComposerView.lineHeight

    static let width: CGFloat = 620
    private static let lineHeight: CGFloat = 22
    private static let maxEditorHeight: CGFloat = 180
    private static let controlHeight: CGFloat = 28
    private static let sendHeight: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.state.attachments.isEmpty {
                AttachmentStrip(
                    attachments: model.state.attachments,
                    hidden: model.arriving,
                    onOpen: { model.onPreview($0) },
                    onRemove: { index in model.update { $0.removingAttachment(at: index) } },
                    onPlaced: { url, frame in model.reportThumbnailFrame(frame, for: url) }
                )
                .transition(.opacity)
            }
            if let message = model.errorMessage ?? model.notice {
                MessageLine(message: message, isError: model.errorMessage != nil)
            }
            inputRow
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: Self.width)
        .modifier(GlassBarBackground())
        .background { FrozenBackdrop(image: model.backdrop) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.rootSpace)) } action: {
            model.reportBarFrame($0)
        }
        .animation(Self.growAnimation, value: model.state.attachments)
        .environment(\.colorScheme, .dark)
    }

    /// Full-width text on top, controls on their own line below.
    private var inputRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            editor
            HStack(spacing: 10) {
                environmentMenu
                Divider().frame(height: 12).overlay(Theme.divider)
                worktreeToggle
                Spacer(minLength: 0)
                sendButton
            }
            .frame(height: Self.controlHeight)
        }
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if model.state.text.isEmpty {
                Text(model.state.attachments.isEmpty ? "Ask Claude Code…" : "Ask about the screenshot…")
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
            .frame(height: min(max(editorHeight, Self.lineHeight), Self.maxEditorHeight))
        }
    }

    private var sendButton: some View {
        Button(action: model.send) {
            HStack(spacing: 6) {
                Text("Send")
                if model.isBusy {
                    Image(systemName: "hourglass").font(.system(size: 10, weight: .semibold))
                } else {
                    KeyHint(keys: "↩", color: Theme.text.opacity(0.6))
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 11)
            .frame(height: Self.sendHeight)
            .modifier(SendGlass())
        }
        .buttonStyle(.plain)
        .disabled(model.isBusy)
        .help("Send (Return)")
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
            Text(model.currentEnvironment?.name ?? "No environment")
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .modifier(BarLabel(color: Theme.secondary))
        .help(model.currentEnvironment.map { "\($0.kind.title): \($0.folder)" } ?? "")
        .withKeyHint("⌘E")
    }

    private var worktreeToggle: some View {
        let supported = model.currentEnvironment?.supportsWorktree ?? false
        let active = supported && model.state.useWorktree
        return Button {
            model.update { $0.togglingWorktree() }
        } label: {
            Text("Worktree")
        }
        .buttonStyle(.plain)
        .modifier(BarLabel(color: active ? Theme.accent : Theme.secondary))
        .help(supported ? "Start Claude in a new git worktree" : "Worktrees need a Claude Code environment")
        .withKeyHint("⌘T")
        .disabled(!supported)
        .opacity(supported ? 1 : 0.4)
    }
}

private struct AttachmentStrip: View {
    let attachments: [URL]
    let hidden: Set<URL>
    let onOpen: (URL) -> Void
    let onRemove: (Int) -> Void
    let onPlaced: (URL, CGRect) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(attachments.enumerated()), id: \.offset) { index, url in
                    ZStack(alignment: .topTrailing) {
                        Button { onOpen(url) } label: { Thumbnail(url: url) }
                            .buttonStyle(.plain)
                            .help("Show screenshot")
                            .onGeometryChange(for: CGRect.self) {
                                $0.frame(in: .named(ComposerView.rootSpace))
                            } action: { onPlaced(url, $0) }
                        Button { onRemove(index) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.7))
                        }
                        .buttonStyle(.plain)
                        .padding(3)
                        .help("Remove screenshot")
                    }
                    .opacity(hidden.contains(url) ? 0 : 1)
                }
            }
        }
        .frame(height: 56)
    }
}

private struct Thumbnail: View {
    let url: URL

    var body: some View {
        Group {
            if let image = ThumbnailCache.shared.image(for: url) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo").foregroundStyle(Theme.secondary)
            }
        }
        .frame(width: 76, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.15)))
    }
}

/// The send button's surface: always a soft orange-tinted glass. With
/// nothing to send, pressing it just beeps.
private struct SendGlass: ViewModifier {
    private static let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(Theme.sendTint).interactive(), in: Self.shape)
        } else {
            content.background(Theme.sendTint, in: Self.shape)
        }
    }
}

/// The part of the opening-time screen snapshot that lies under the bar,
/// so the glass above it looks see-through but never changes colour.
private struct FrozenBackdrop: View {
    let image: CGImage?

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .named(ComposerView.rootSpace))
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: ComposerView.width, height: ComposerPanel.height)
                    .offset(x: -frame.minX, y: -frame.minY)
            } else {
                Theme.backdropFallback
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.barCornerRadius, style: .continuous))
    }
}

/// An error or notice above the input. Selectable, with a copy button,
/// because errors are often worth pasting somewhere.
private struct MessageLine: View {
    let message: String
    let isError: Bool
    @State private var copied = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(message)
                .font(.callout)
                .foregroundStyle(isError ? Theme.error : Theme.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(message, forType: .string)
                copied = true
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            }
            .buttonStyle(.plain)
            .help("Copy message")
        }
        .onChange(of: message) { copied = false }
    }
}

/// A shortcut shown faintly next to the control it triggers.
private struct KeyHint: View {
    let keys: String
    var color: Color = Theme.tertiary

    var body: some View {
        Text(keys)
            .font(.system(size: 11, weight: .regular))
            .foregroundStyle(color)
            .accessibilityLabel("Shortcut \(keys)")
    }
}

private extension View {
    func withKeyHint(_ keys: String) -> some View {
        HStack(spacing: 5) {
            self
            KeyHint(keys: keys)
        }
    }
}

/// Plain text control in the bar: no pill, just colour.
private struct BarLabel: ViewModifier {
    let color: Color

    func body(content: Content) -> some View {
        content
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(color)
            .contentShape(Rectangle())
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
        case .terminal: return "Claude Code CLI (background)"
        case .desktop: return "Claude Desktop"
        }
    }
}
