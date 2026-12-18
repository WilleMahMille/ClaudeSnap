import ClaudeSnapCore
import SwiftUI

/// A thin glass bar: one input row, with screenshots and messages stacking
/// above it. It sits at the bottom of its window, so it grows upward.
struct ComposerView: View {
    nonisolated static let rootSpace = "composerRoot"
    static let growAnimation = Animation.spring(duration: 0.35, bounce: 0.15)

    @ObservedObject var model: ComposerModel
    @State private var editorHeight: CGFloat
    @State private var clearHovered = false

    /// A reopened draft starts at its full height, not one line: the field
    /// can only measure itself once it is laid out, a frame later.
    init(model: ComposerModel) {
        self.model = model
        _editorHeight = State(
            initialValue: ComposerTextEditor.fittingHeight(of: model.state.text, width: Self.contentWidth)
        )
    }

    static let width: CGFloat = 620
    private static let lineHeight: CGFloat = 22
    private static let maxEditorHeight: CGFloat = 180
    private static let controlHeight: CGFloat = 28
    private static let sendHeight: CGFloat = 26
    private static let sidePadding: CGFloat = 15
    /// The width inside the bar's side padding.
    static let contentWidth = width - 2 * sidePadding
    /// Above the text, the first line's own leading needs a little more room.
    private static let textTopPadding: CGFloat = 17

    /// Thumbnails already reserve room above themselves for their ✕ badges,
    /// so the padding shrinks to keep the gap above them equal to the sides.
    private var topPadding: CGFloat {
        model.state.attachments.isEmpty ? Self.textTopPadding : Self.sidePadding - AttachmentTile.badgeOverhang
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.state.attachments.isEmpty {
                AttachmentStrip(
                    attachments: model.state.attachments,
                    hidden: model.arriving,
                    previewing: model.previewing,
                    selected: model.selectedAttachment,
                    onOpen: { model.onPreview($0) },
                    onRemove: { model.removeAttachment($0) },
                    onPlaced: { url, frame in model.reportThumbnailFrame(frame, for: url) }
                )
                .transition(.opacity)
            }
            if let message = model.errorMessage ?? model.notice {
                MessageLine(message: message, isError: model.errorMessage != nil)
            }
            inputRow
        }
        .padding(.horizontal, Self.sidePadding)
        .padding(.top, topPadding)
        .padding(.bottom, 14)
        .frame(width: Self.width)
        .modifier(GlassBarBackground())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.rootSpace)) } action: {
            model.reportBarFrame($0)
        }
        .animation(Self.growAnimation, value: model.state.attachments)
        .environment(\.colorScheme, .dark)
    }

    /// Full-width text on top, controls on their own line below.
    private var inputRow: some View {
        VStack(alignment: .leading, spacing: 9) {
            editor
            HStack(spacing: 8) {
                // Tight: the selector's own 2 pt padding plus 3 pt here.
                HStack(spacing: 3) {
                    FolderSelector(
                        environments: model.environments,
                        index: model.state.environmentIndex,
                        roll: model.environmentRoll,
                        menuOpen: model.folderMenu != nil,
                        onToggleMenu: { model.toggleFolderMenu() },
                        onPlaced: { model.reportSelectorFrame($0) }
                    )
                    optionChips
                }
                Spacer(minLength: 0)
                if hasContent {
                    clearButton.transition(.scale(scale: 0.8).combined(with: .opacity))
                }
                sendButton
            }
            .frame(height: Self.controlHeight)
            .animation(BarMotion.spring, value: hasContent)
            // The selector's width springs to the new folder's name; the
            // chips beside it ride along instead of jumping.
            .animation(BarMotion.spring, value: model.state.environmentIndex)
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
                onKeyAction: { model.perform($0) },
                onThumbnailKey: { model.onThumbnailKey($0, $1) },
                onMenuKey: { model.handleFolderMenuKey($0, modifiers: $1) }
            )
            .frame(height: min(max(editorHeight, Self.lineHeight), Self.maxEditorHeight))
        }
    }

    private var sendButton: some View {
        SendButton(ready: hasContent, height: Self.sendHeight, action: model.send)
    }

    private var hasContent: Bool {
        !model.state.text.isEmpty || !model.state.attachments.isEmpty
    }

    private var optionChips: some View {
        let supported = model.currentEnvironment?.supportsWorktree ?? false
        return OptionChips(
            worktreeOn: supported && model.state.useWorktree,
            worktreeSupported: supported,
            createPROn: model.state.createPR,
            onToggleWorktree: { model.update { $0.togglingWorktree() } },
            onToggleCreatePR: { model.update { $0.togglingCreatePR() } }
        )
    }

    /// Only there when there is something to clear.
    private var clearButton: some View {
        Button {
            _ = model.perform(.clearContext)
        } label: {
            HStack(spacing: 5) {
                Text("Clear")
                KeyHint(keys: "⌘C")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(clearHovered ? Theme.textButtonHover : Theme.secondary)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: clearHovered)
        }
        .buttonStyle(.plain)
        .onHover { clearHovered = $0 }
        .help("Clear text and screenshots (⌘C)")
    }
}

private struct AttachmentStrip: View {
    let attachments: [URL]
    let hidden: Set<URL>
    let previewing: URL?
    let selected: URL?
    let onOpen: (URL) -> Void
    let onRemove: (URL) -> Void
    let onPlaced: (URL, CGRect) -> Void

    static let grid = WrapGrid(itemSize: CGSize(width: Thumbnail.width, height: Thumbnail.height), spacing: 10)
    /// More rows than this scroll, so the bar never outgrows its window.
    private static let maxVisibleRows = 2
    /// The grid's own width: the bar's content, less the room kept on the
    /// right for the ✕ badges (the ring's room on the left hangs outside).
    private static let gridWidth = ComposerView.contentWidth - AttachmentTile.badgeOverhang

    private var rows: Int {
        Self.grid.rows(count: attachments.count, columns: Self.grid.columns(fitting: Self.gridWidth))
    }

    private var visibleHeight: CGFloat {
        Self.grid.height(rows: min(rows, Self.maxVisibleRows)) + AttachmentTile.badgeOverhang + Thumbnail.ringOutset
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                WrapLayout(grid: Self.grid) {
                    ForEach(attachments, id: \.self) { url in
                        AttachmentTile(
                            url: url,
                            isPreviewing: previewing == url,
                            isSelected: selected == url,
                            onOpen: { onOpen(url) },
                            onRemove: { onRemove(url) },
                            onPlaced: { onPlaced(url, $0) }
                        )
                        .opacity(hidden.contains(url) ? 0 : 1)
                        .id(url)
                    }
                }
                // Room for the ✕ badges, which sit half outside each tile, and
                // for the selection ring around a tile.
                .padding(.top, AttachmentTile.badgeOverhang)
                .padding(.trailing, AttachmentTile.badgeOverhang)
                .padding([.leading, .bottom], Thumbnail.ringOutset)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDisabled(rows <= Self.maxVisibleRows)
            .frame(height: visibleHeight)
            // A new screenshot lands in view, even past the visible rows.
            .onChange(of: attachments.last) { _, last in
                guard let last else { return }
                withAnimation(ComposerView.growAnimation) { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
        // The ring's room hangs outside the strip, so the tiles still line
        // up with the text and the gap below them stays the same.
        .padding([.leading, .bottom], -Thumbnail.ringOutset)
    }
}

/// One thumbnail with its ✕. The ✕ is a separate, always-on-top hit target
/// with a generous round tap area, not a button stacked inside the tile's.
private struct AttachmentTile: View {
    static let badgeOverhang: CGFloat = 6
    private static let badgeSize: CGFloat = 17
    private static let badgeHitSize: CGFloat = 26
    /// The badge's centre sits this far in from the tile's top-right corner.
    private static let badgeInset: CGFloat = 3.5

    let url: URL
    let isPreviewing: Bool
    let isSelected: Bool
    let onOpen: () -> Void
    let onRemove: () -> Void
    let onPlaced: (CGRect) -> Void

    var body: some View {
        Thumbnail(url: url, highlighted: isPreviewing || isSelected)
            .animation(.easeOut(duration: 0.15), value: isPreviewing || isSelected)
            .contentShape(RoundedRectangle(cornerRadius: Thumbnail.cornerRadius, style: .continuous))
            .onTapGesture(perform: onOpen)
            .help("Show screenshot")
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(ComposerView.rootSpace))
            } action: { onPlaced($0) }
            .overlay(alignment: .topTrailing) { removeBadge }
    }

    private var removeBadge: some View {
        Button(action: onRemove) {
            Image(systemName: "xmark")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: Self.badgeSize, height: Self.badgeSize)
                .background(Circle().fill(Color(white: 38.0 / 255).opacity(0.9)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
                .frame(width: Self.badgeHitSize, height: Self.badgeHitSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Remove screenshot")
        .offset(x: Self.badgeHitSize / 2 - Self.badgeInset, y: -(Self.badgeHitSize / 2 - Self.badgeInset))
        .zIndex(1)
    }
}

private struct Thumbnail: View {
    static let width: CGFloat = 76
    static let height: CGFloat = 56
    static let cornerRadius: CGFloat = 10
    /// The selection ring: a dark gap, then orange, outside the tile.
    static let ringOutset: CGFloat = 4
    private static let ringLine: CGFloat = 2

    let url: URL
    var highlighted = false

    var body: some View {
        Group {
            if let image = ThumbnailCache.shared.image(for: url) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo").foregroundStyle(Theme.secondary)
            }
        }
        .frame(width: Self.width, height: Self.height)
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
        )
        .overlay { ring.opacity(highlighted ? 1 : 0) }
    }

    private var ring: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Self.cornerRadius + Self.ringLine, style: .continuous)
                .strokeBorder(Theme.ringGap, lineWidth: Self.ringLine)
                .padding(-Self.ringLine)
            RoundedRectangle(cornerRadius: Self.cornerRadius + Self.ringOutset, style: .continuous)
                .strokeBorder(Theme.accent, lineWidth: Self.ringLine)
                .padding(-Self.ringOutset)
        }
        .allowsHitTesting(false)
    }
}

/// A glass capsule: orange when there is something to send, a quiet grey
/// when there isn't (pressing it then just beeps). It brightens under the
/// mouse only when it is ready.
private struct SendButton: View {
    let ready: Bool
    let height: CGFloat
    let action: () -> Void
    @State private var hovering = false

    private var tint: Color {
        guard ready else { return Theme.sendIdleTint }
        return hovering ? Theme.sendHoverTint : Theme.sendTint
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text("Send")
                Text("↩").accessibilityHidden(true)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(ready ? Color.white : Theme.sendIdleText)
            .padding(.horizontal, 12)
            .frame(height: height)
            .modifier(SendGlass(tint: tint))
            .animation(.easeOut(duration: 0.2), value: tint)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Send (Return)")
    }
}

/// The send button's surface.
private struct SendGlass: ViewModifier {
    let tint: Color

    func body(content: Content) -> some View {
        let shape = Capsule()
        if #available(macOS 26.0, *) {
            // Glass behind the label, not around it, so the label's colour
            // never adapts to the background (see GlassBarBackground).
            content.background {
                shape.fill(.clear).glassEffect(.regular.tint(tint).interactive(), in: shape)
            }
        } else {
            content.background(tint, in: shape)
        }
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

extension SnapEnvironment {
    var location: String {
        sshHost.map { "\($0):\(folder)" } ?? folder
    }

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
