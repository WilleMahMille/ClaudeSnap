import AppKit
import ClaudeSnapCore

/// Click-through window covering one screen. It stays on screen, empty, for
/// as long as the composer is open, so a drag never waits for a full-screen
/// window to appear; during a drag it dims the screen except the selection.
final class SelectionOverlay: NSPanel {
    private let selectionView: SelectionView

    init(screen: NSScreen) {
        selectionView = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size), scale: screen.backingScaleFactor)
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
    ///   - selection: in global Cocoa coordinates, or nil to show nothing.
    ///   - keepClear: ClaudeSnap's own windows, never dimmed, so the glass
    ///     behind them does not change colour mid-drag.
    func show(selection: CGRect?, keepClear: [CGRect] = []) {
        let toLocal = { (rect: CGRect) in rect.offsetBy(dx: -self.frame.minX, dy: -self.frame.minY) }
        selectionView.update(selection: selection.map(toLocal), keepClear: keepClear.map(toLocal))
        if !isVisible { orderFrontRegardless() }
    }
}

/// The dim, outline and size label as Core Animation layers. The window
/// server composites them, so moving the selection redraws nothing on the
/// CPU; a full-screen bitmap redrawn every mouse move stalled each drag's
/// first frames.
final class SelectionView: NSView {
    private static let dimAlpha: CGFloat = 0.25
    /// The dim eases in over this when a drag starts, rather than snapping on.
    private static let dimFadeIn: CFTimeInterval = 0.12
    private static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)

    private let dimLayer = CAShapeLayer()
    private let outlineLayer = CAShapeLayer()
    private let labelBackground = CALayer()
    private let labelLayer = CATextLayer()

    init(frame: NSRect, scale: CGFloat) {
        super.init(frame: frame)
        let root = CALayer()
        layer = root
        wantsLayer = true

        dimLayer.fillColor = NSColor.black.withAlphaComponent(Self.dimAlpha).cgColor
        outlineLayer.fillColor = nil
        outlineLayer.strokeColor = Theme.accentNS.cgColor
        outlineLayer.lineWidth = 1
        labelBackground.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        labelBackground.cornerRadius = 4
        labelLayer.font = Self.labelFont
        labelLayer.fontSize = Self.labelFont.pointSize
        labelLayer.foregroundColor = NSColor.white.cgColor
        labelLayer.contentsScale = scale
        labelBackground.addSublayer(labelLayer)
        [dimLayer, outlineLayer, labelBackground].forEach(root.addSublayer)
        update(selection: nil, keepClear: [])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// - Parameters:
    ///   - selection: in view coordinates, or nil to show nothing.
    ///   - keepClear: areas left undimmed, with the bar's rounded corners.
    func update(selection: CGRect?, keepClear: [CGRect]) {
        let started = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {
            CATransaction.commit()
            if selection != nil { CaptureTiming.dimDrawn(took: CACurrentMediaTime() - started) }
        }

        let cutout = selection.map { $0.intersection(bounds) } ?? .null
        let visible = selection != nil
        if visible, dimLayer.isHidden { fadeInDim() }
        dimLayer.isHidden = !visible
        let hasCutout = !cutout.isNull && !cutout.isEmpty
        outlineLayer.isHidden = !hasCutout
        labelBackground.isHidden = !hasCutout
        guard visible else { return }

        dimLayer.path = Self.dimPath(bounds: bounds, cutout: cutout, keepClear: keepClear)
        guard hasCutout else { return }
        outlineLayer.path = CGPath(rect: cutout.insetBy(dx: 0.5, dy: 0.5), transform: nil)
        placeLabel(for: cutout)
    }

    /// Only the grey fades; the outline and label are there from the first
    /// frame, so the selection still tracks the mouse at once.
    private func fadeInDim() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = Self.dimFadeIn
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        dimLayer.add(fade, forKey: "fadeIn")
    }

    /// The whole screen less the selection and the kept-clear areas.
    private static func dimPath(bounds: CGRect, cutout: CGRect, keepClear: [CGRect]) -> CGPath {
        let holes = keepClear
            .filter { !$0.isNull && !$0.isEmpty }
            .map { rect -> CGPath in
                let radius = min(Theme.barCornerRadius, rect.width / 2, rect.height / 2)
                return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            }
            + (cutout.isNull || cutout.isEmpty ? [] : [CGPath(rect: cutout, transform: nil)])
        let screen = CGPath(rect: bounds, transform: nil)
        guard let first = holes.first else { return screen }
        let allHoles = holes.dropFirst().reduce(first) { $0.union($1) }
        return screen.subtracting(allHoles)
    }

    private func placeLabel(for rect: CGRect) {
        let text = "\(Int(rect.width)) × \(Int(rect.height))"
        let size = (text as NSString).size(withAttributes: [.font: Self.labelFont])
        let origin = CGPoint(x: rect.minX, y: max(rect.minY - size.height - 6, 2))
        labelBackground.frame = CGRect(origin: origin, size: size).insetBy(dx: -4, dy: -2)
        labelLayer.string = text
        labelLayer.frame = CGRect(origin: CGPoint(x: 4, y: 2), size: size)
    }
}
