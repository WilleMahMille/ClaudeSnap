import AppKit
import QuartzCore

/// Shows an attached screenshot at full size (scaled down to fit) above the
/// composer. Clicking it, or Esc in the composer, closes it. It never takes
/// keyboard focus, so typing keeps going to the composer.
///
/// Like Quick Look, it zooms out of its thumbnail when it opens and shrinks
/// back into it when it closes.
final class ImagePreviewPanel: NSPanel {
    private static let openDuration: TimeInterval = 0.22
    private static let closeDuration: TimeInterval = 0.18
    /// Fast start, gentle settle.
    private static let easing = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
    private static let screenFraction: CGFloat = 0.8
    private static let gapAboveComposer: CGFloat = 16
    private static let cornerRadius: CGFloat = 12

    private let onClose: () -> Void

    /// - Returns: nil when the file cannot be read as an image.
    init?(url: URL, above composerFrame: NSRect, on screen: NSScreen, onClose: @escaping () -> Void) {
        guard let image = ThumbnailCache.shared.image(for: url),
              let pixels = image.representations.first.map({ CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) }),
              pixels.width > 0, pixels.height > 0 else { return nil }
        self.onClose = onClose

        let visible = screen.visibleFrame
        let available = NSRect(
            x: visible.minX, y: composerFrame.maxY + Self.gapAboveComposer,
            width: visible.width, height: visible.maxY - composerFrame.maxY - Self.gapAboveComposer
        )
        let size = Self.fittedSize(
            pointSize: CGSize(width: pixels.width / screen.backingScaleFactor, height: pixels.height / screen.backingScaleFactor),
            within: CGSize(width: available.width * Self.screenFraction, height: available.height * Self.screenFraction)
        )
        let frame = NSRect(
            x: (available.midX - size.width / 2).rounded(),
            y: (available.minY + (available.height - size.height) / 2).rounded(),
            width: size.width, height: size.height
        )

        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let imageView = NSImageView(frame: NSRect(origin: .zero, size: size))
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.autoresizingMask = [.width, .height]
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = Self.cornerRadius
        imageView.layer?.masksToBounds = true
        imageView.layer?.borderWidth = 1
        imageView.layer?.borderColor = NSColor.white.withAlphaComponent(0.15).cgColor
        imageView.toolTip = "Click to close"
        contentView = imageView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func mouseDown(with event: NSEvent) {
        onClose()
    }

    /// Shows it, zooming out of `thumbnail` (screen coordinates) if given.
    func present(from thumbnail: NSRect?) {
        guard let thumbnail else {
            orderFrontRegardless()
            return
        }
        let target = frame
        setFrame(thumbnail, display: false)
        alphaValue = 0.4
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.openDuration
            context.timingFunction = Self.easing
            animator().setFrame(target, display: true)
            animator().alphaValue = 1
        }
    }

    /// Hides it, shrinking into `thumbnail` if given, else fading out.
    func dismiss(to thumbnail: NSRect?) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.closeDuration
            context.timingFunction = Self.easing
            if let thumbnail { animator().setFrame(thumbnail, display: true) }
            animator().alphaValue = thumbnail == nil ? 0 : 0.6
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.orderOut(nil) }
        }
    }

    /// Native size, shrunk proportionally if it does not fit. Never enlarged.
    private static func fittedSize(pointSize: CGSize, within bounds: CGSize) -> CGSize {
        let scale = min(1, bounds.width / pointSize.width, bounds.height / pointSize.height)
        return CGSize(width: (pointSize.width * scale).rounded(), height: (pointSize.height * scale).rounded())
    }
}
