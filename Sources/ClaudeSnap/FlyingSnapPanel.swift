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
    private var stats = FlightStats(created: 0, aimKnownAtStart: false)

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
        stats = FlightStats(created: CACurrentMediaTime(), aimKnownAtStart: aim != nil)

        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] timer in
            let finished: Bool = MainActor.assumeIsolated {
                guard let self else { return true }
                let tickStart = CACurrentMediaTime()
                aim = target() ?? aim
                guard let aim else { return false }
                let now = CACurrentMediaTime()
                self.stats.tick(at: now)
                let startedAt = began ?? now
                began = startedAt
                let progress = min(1, (now - startedAt) / Self.duration)
                let eased = Self.ease(progress)
                self.setFrame(Self.interpolate(start, aim, eased), display: true)
                self.imageLayerView.layer?.cornerRadius = Self.endCornerRadius * eased
                self.stats.work(CACurrentMediaTime() - tickStart)
                guard progress >= 1 else { return false }
                Log.timing.info("flight \(self.stats.summary(began: startedAt), privacy: .public)")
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

/// How smoothly a flight ran: tick count, the longest gap between ticks
/// (a gap well over the 8 ms tick is a dropped frame), and the longest time
/// one tick spent moving the window.
struct FlightStats: Sendable {
    let created: CFTimeInterval
    let aimKnownAtStart: Bool
    private var ticks = 0
    private var last: CFTimeInterval?
    private var maxGap: CFTimeInterval = 0
    private var gapsOver20ms = 0
    private var maxWork: CFTimeInterval = 0
    private var totalWork: CFTimeInterval = 0

    init(created: CFTimeInterval, aimKnownAtStart: Bool) {
        self.created = created
        self.aimKnownAtStart = aimKnownAtStart
    }

    mutating func tick(at now: CFTimeInterval) {
        if let last {
            let gap = now - last
            maxGap = max(maxGap, gap)
            if gap > 0.02 { gapsOver20ms += 1 }
        }
        last = now
        ticks += 1
    }

    mutating func work(_ seconds: CFTimeInterval) {
        maxWork = max(maxWork, seconds)
        totalWork += seconds
    }

    func summary(began: CFTimeInterval) -> String {
        func ms(_ s: CFTimeInterval) -> String { String(format: "%.1f", s * 1000) }
        let avg = ticks > 0 ? totalWork / Double(ticks) : 0
        return "ticks=\(ticks) aimAtStart=\(aimKnownAtStart) waitForSlot=\(ms(began - created))ms "
            + "maxGap=\(ms(maxGap))ms gaps>20ms=\(gapsOver20ms) maxTickWork=\(ms(maxWork))ms avgTickWork=\(ms(avg))ms"
    }
}
