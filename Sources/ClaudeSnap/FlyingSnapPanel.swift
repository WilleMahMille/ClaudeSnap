import AppKit
import QuartzCore

/// The captured region, lifted off the screen where it was selected and
/// flown (and shrunk) into its thumbnail slot in the bar.
///
/// The slot moves while the bar grows, so the flight is driven frame by
/// frame and re-aims at the slot's current position on every tick. It
/// always lands exactly on the thumbnail.
final class FlyingSnapPanel: NSPanel {
    static let duration: TimeInterval = 0.38
    private static let endCornerRadius: CGFloat = 10
    private static let tick: TimeInterval = 1.0 / 120

    private let imageLayerView = NSView()
    private var timer: Timer?
    private(set) var isFlying = false

    /// - Parameter frame: the selected region, in Cocoa screen coordinates.
    init(image: CGImage, frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 3)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        imageLayerView.wantsLayer = true
        imageLayerView.autoresizingMask = [.width, .height]
        imageLayerView.frame = NSRect(origin: .zero, size: frame.size)
        if let layer = imageLayerView.layer {
            layer.contents = image
            layer.contentsGravity = .resizeAspectFill
            layer.masksToBounds = true
            layer.cornerCurve = .continuous
        }
        contentView = imageLayerView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Flies to wherever `target()` says the slot is now (Cocoa screen
    /// coordinates), then calls `completion`. Nil keeps the last aim.
    func fly(to target: @escaping @MainActor () -> NSRect?, completion: @escaping @MainActor () -> Void) {
        guard !isFlying else { return }
        isFlying = true
        let start = frame
        var aim = target()
        // The slot is usually known within a frame; the clock starts then,
        // so the flight never jumps.
        var began: CFTimeInterval? = aim == nil ? nil : CACurrentMediaTime()

        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] timer in
            let finished: Bool = MainActor.assumeIsolated {
                guard let self else { return true }
                aim = target() ?? aim
                guard let aim else { return false }
                let now = CACurrentMediaTime()
                let startedAt = began ?? now
                began = startedAt
                let progress = min(1, (now - startedAt) / Self.duration)
                let eased = Self.ease(progress)
                self.setFrame(Self.interpolate(start, aim, eased), display: true)
                self.imageLayerView.layer?.cornerRadius = Self.endCornerRadius * eased
                guard progress >= 1 else { return false }
                self.timer = nil
                completion()
                return true
            }
            if finished { timer.invalidate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    override func orderOut(_ sender: Any?) {
        timer?.invalidate()
        timer = nil
        super.orderOut(sender)
    }

    /// Ease-out cubic: leaves quickly, settles gently into the slot.
    private static func ease(_ t: Double) -> CGFloat {
        CGFloat(1 - pow(1 - t, 3))
    }

    private static func interpolate(_ a: NSRect, _ b: NSRect, _ t: CGFloat) -> NSRect {
        NSRect(
            x: a.minX + (b.minX - a.minX) * t,
            y: a.minY + (b.minY - a.minY) * t,
            width: a.width + (b.width - a.width) * t,
            height: a.height + (b.height - a.height) * t
        )
    }
}
