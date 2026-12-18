import AppKit
import QuartzCore
import ClaudeSnapCore
import SwiftUI

/// Borderless, non-activating floating panel hosting the composer bar. Like
/// Spotlight, it takes keyboard focus without activating ClaudeSnap, so the
/// app you were in stays frontmost.
///
/// The window has a fixed size and is transparent; the glass bar sits at its
/// bottom edge. That lets SwiftUI animate the bar growing upward, which a
/// resizing window cannot do smoothly. Clicks on the transparent part go
/// through to whatever is below.
final class ComposerPanel: NSPanel {
    private static let bottomMargin: CGFloat = 32
    static let height: CGFloat = 420

    private let model: ComposerModel

    init(model: ComposerModel) {
        self.model = model
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: ComposerView.width, height: Self.height),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        appearance = NSAppearance(named: .darkAqua)
        isOpaque = false
        backgroundColor = .clear
        // The window shadow follows the window's square bounds, not the
        // rounded glass, and shows as a dark square outline. Glass has its own edge.
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let root = ComposerView(model: model)
            .frame(width: ComposerView.width, height: Self.height, alignment: .bottom)
            .overlay { FolderDropdownLayer(model: model) }
            .coordinateSpace(name: ComposerView.rootSpace)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: ComposerView.width, height: Self.height)
        contentView = host
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// ClaudeSnap is never the active app, so Edit menu shortcuts may not
    /// reach selectable text outside the input (like an error). Send ⌘C to
    /// whatever has focus. The input field handles its own keys first.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command, event.charactersIgnoringModifiers == "c",
              !(firstResponder is ComposerTextView) else { return false }
        return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
    }

    /// The glass bar itself, in Cocoa screen coordinates.
    var barFrame: NSRect { screenRect(fromRoot: model.barFrame) }

    /// The open folder drop-down, in Cocoa screen coordinates.
    var folderMenuFrame: NSRect? {
        model.folderMenu == nil ? nil : screenRect(fromRoot: model.folderMenuFrame)
    }

    /// Lays the bar out now rather than at the next display refresh, so a
    /// just-added thumbnail reports its slot at once.
    func layoutNow() {
        contentView?.layoutSubtreeIfNeeded()
    }

    /// Where the thumbnail of `url` sits, in Cocoa screen coordinates.
    func thumbnailFrame(for url: URL) -> NSRect? {
        model.thumbnailFrames[url].map(screenRect(fromRoot:))
    }

    /// Converts from the SwiftUI root space (top-left origin) to the screen.
    private func screenRect(fromRoot rect: CGRect) -> NSRect {
        NSRect(x: frame.minX + rect.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Where the panel goes: bottom center of the screen under the mouse.
    static func targetFrame() -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let size = NSSize(width: ComposerView.width, height: height)
        guard let visible = screen?.visibleFrame else { return NSRect(origin: .zero, size: size) }
        let origin = NSPoint(x: (visible.midX - size.width / 2).rounded(), y: visible.minY + bottomMargin)
        return NSRect(origin: origin, size: size)
    }

    /// Builds and draws one invisible panel, so SwiftUI and the glass are
    /// warmed up and the first real open is as fast as the later ones.
    static func prewarm() {
        let model = ComposerModel(environments: [], state: ComposerState(environmentCount: 0), hotkeyLabel: "")
        let panel = ComposerPanel(model: model)
        panel.alphaValue = 0
        panel.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        DispatchQueue.main.async { panel.orderOut(nil) }
    }

    private static let openDuration: TimeInterval = 0.1
    private static let openRise: CGFloat = 10

    /// Shows it with the text field focused. Animated, it fades in while
    /// rising a few points into place: quick enough not to slow anything
    /// down, just so the bar does not pop out of nowhere.
    func show(animated: Bool) {
        guard animated else {
            makeKeyAndOrderFront(nil)
            focusEditor()
            return
        }
        let target = frame.origin
        alphaValue = 0
        setFrameOrigin(NSPoint(x: target.x, y: target.y - Self.openRise))
        makeKeyAndOrderFront(nil)
        focusEditor()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.openDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrameOrigin(target)
        }
    }

    /// Puts the caret in the text field. Done again on the next run loop turn
    /// because SwiftUI can move the first responder while it finishes layout.
    func focusEditor() {
        makeKey()
        moveFocusToEditor()
        DispatchQueue.main.async { [weak self] in self?.moveFocusToEditor() }
    }

    private func moveFocusToEditor() {
        guard let editor = contentView.flatMap(Self.findEditor(in:)), firstResponder !== editor else { return }
        makeFirstResponder(editor)
    }

    /// For the self-test: the height the text needs and the height shown.
    var editorHeights: (needed: CGFloat, shown: CGFloat)? {
        guard let editor = contentView.flatMap(Self.findEditor(in:)),
              let container = editor.textContainer, let layout = editor.layoutManager,
              let scroll = editor.enclosingScrollView else { return nil }
        layout.ensureLayout(for: container)
        let needed = ceil(layout.usedRect(for: container).height + editor.textContainerInset.height * 2)
        return (needed, scroll.frame.height)
    }

    private static func findEditor(in view: NSView) -> ComposerTextView? {
        if let editor = view as? ComposerTextView { return editor }
        for subview in view.subviews {
            if let editor = findEditor(in: subview) { return editor }
        }
        return nil
    }
}
