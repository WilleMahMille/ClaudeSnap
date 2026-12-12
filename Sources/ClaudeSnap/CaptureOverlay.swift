import AppKit
import ClaudeSnapCore

/// Click-through window covering one screen. Invisible until a drag starts,
/// then dims the screen except for the selection.
final class SelectionOverlay: NSPanel {
    private let selectionView: SelectionView

    init(screen: NSScreen) {
        selectionView = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = selectionView
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// - Parameters:
    ///   - selection: in global Cocoa coordinates, or nil to hide.
    ///   - keepClear: ClaudeSnap's own windows, never dimmed, so the glass
    ///     behind them does not change colour mid-drag.
    func show(selection: CGRect?, keepClear: [CGRect] = []) {
        guard let selection else {
            orderOut(nil)
            return
        }
        let toLocal = { (rect: CGRect) in rect.offsetBy(dx: -self.frame.minX, dy: -self.frame.minY) }
        selectionView.keepClear = keepClear.map(toLocal)
        selectionView.selection = toLocal(selection)
        if !isVisible { orderFrontRegardless() }
    }
}

final class SelectionView: NSView {
    private static let dimAlpha: CGFloat = 0.25

    /// In view coordinates.
    var selection: CGRect = .zero {
        didSet { needsDisplay = true }
    }

    /// Areas left undimmed, in view coordinates.
    var keepClear: [CGRect] = []

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let cutout = selection.intersection(bounds)

        context.setFillColor(NSColor.black.withAlphaComponent(Self.dimAlpha).cgColor)
        context.fill(bounds)
        for rect in keepClear + [cutout] where !rect.isNull {
            context.clear(rect)
        }

        guard !cutout.isNull, !cutout.isEmpty else { return }
        context.setStrokeColor(Theme.accentNS.cgColor)
        context.setLineWidth(1)
        context.stroke(cutout.insetBy(dx: 0.5, dy: 0.5))
        drawSizeLabel(for: cutout)
    }

    private func drawSizeLabel(for rect: CGRect) {
        let label = "\(Int(rect.width)) × \(Int(rect.height))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = label.size(withAttributes: attributes)
        let origin = CGPoint(x: rect.minX, y: max(rect.minY - size.height - 6, 2))
        let background = CGRect(origin: origin, size: size).insetBy(dx: -4, dy: -2)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: background, xRadius: 4, yRadius: 4).fill()
        label.draw(at: origin, withAttributes: attributes)
    }
}
