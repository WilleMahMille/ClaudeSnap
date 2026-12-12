import AppKit
import SwiftUI

/// Borderless, non-activating floating panel hosting the composer. Like
/// Spotlight, it takes keyboard focus without activating ClaudeSnap, so the
/// app you were in stays frontmost.
final class ComposerPanel: NSPanel {
    private static let bottomMargin: CGFloat = 32

    init(model: ComposerModel) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 120),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let host = NSHostingController(rootView: ComposerView(model: model))
        host.sizingOptions = [.preferredContentSize]
        contentViewController = host
        // Size before the first frame is shown, so it never visibly jumps.
        host.view.layoutSubtreeIfNeeded()
        setContentSize(host.view.fittingSize)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Bottom center of the screen under the mouse. The panel grows upward as
    /// screenshots are added, because its bottom-left origin stays fixed.
    func present() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            setFrameOrigin(NSPoint(
                x: (visible.midX - frame.width / 2).rounded(),
                y: visible.minY + Self.bottomMargin
            ))
        }
        makeKeyAndOrderFront(nil)
    }
}
