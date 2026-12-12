import AppKit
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

    /// Where the thumbnail of `url` sits, in Cocoa screen coordinates.
    func thumbnailFrame(for url: URL) -> NSRect? {
        model.thumbnailFrames[url].map(screenRect(fromRoot:))
    }

    /// Converts from the SwiftUI root space (top-left origin) to the screen.
    private func screenRect(fromRoot rect: CGRect) -> NSRect {
        NSRect(x: frame.minX + rect.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Moves (without showing) to the bottom center of the screen under the mouse.
    func place() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            setFrameOrigin(NSPoint(x: (visible.midX - frame.width / 2).rounded(), y: visible.minY + Self.bottomMargin))
        }
    }

    /// Shows it with the text field focused.
    func show() {
        makeKeyAndOrderFront(nil)
        focusEditor()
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

    private static func findEditor(in view: NSView) -> ComposerTextView? {
        if let editor = view as? ComposerTextView { return editor }
        for subview in view.subviews {
            if let editor = findEditor(in: subview) { return editor }
        }
        return nil
    }
}
