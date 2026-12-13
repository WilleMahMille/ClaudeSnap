import AppKit
import ApplicationServices
import ClaudeSnapCore

/// While the composer is open, watches left-button gestures anywhere on screen.
/// Drags become screenshot selections and never reach other apps; plain clicks
/// are held for the length of the press and then replayed unchanged.
///
/// Intercepting needs Accessibility permission (an active CGEvent tap). Without
/// it, a passive global monitor still sees drags, but the app below sees them too.
@MainActor
final class MouseInterceptor {
    enum Mode: String {
        case off
        /// Active event tap: drags are swallowed, clicks pass through.
        case intercepting
        /// Passive monitor: drags still select, but are not swallowed.
        case observing
    }

    /// Marks events ClaudeSnap re-posts so its own tap lets them through.
    static let replayMarker: Int64 = 0x434C_534E

    var isOnComposer: (CGPoint) -> Bool = { _ in false }
    /// False holds a plain click back instead of passing it to the app below.
    var shouldReplayClick: () -> Bool = { true }
    var onEffect: (DragTracker.Effect) -> Void = { _ in }

    private(set) var mode: Mode = .off
    private var tracker = DragTracker()
    private var heldMouseDown: CGEvent?
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var globalMonitor: Any?

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// Shows the system Accessibility prompt if ClaudeSnap is not trusted yet.
    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func start() {
        guard mode == .off else { return }
        if startTap() {
            mode = .intercepting
        } else {
            startMonitor()
            mode = .observing
        }
        Log.app.info("Mouse interceptor mode: \(self.mode.rawValue, privacy: .public)")
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        tap = nil
        runLoopSource = nil
        globalMonitor = nil
        heldMouseDown = nil
        tracker = DragTracker()
        mode = .off
    }

    /// Feeds one event to the tracker. Returns whether it must be swallowed.
    private func process(type: CGEventType, event: CGEvent) -> Bool {
        guard event.getIntegerValueField(.eventSourceUserData) != Self.replayMarker,
              let input = input(for: type, at: event.location) else { return false }
        let step = tracker.handle(input)
        tracker = step.next
        if type == .leftMouseDown, step.consumeEvent { heldMouseDown = event.copy() }
        switch step.effect {
        case .replayClick?:
            if shouldReplayClick() {
                replayClick(endingWith: event)
            } else {
                heldMouseDown = nil
            }
            onEffect(.replayClick)
        case let effect?:
            onEffect(effect)
        case nil:
            break
        }
        return mode == .intercepting && step.consumeEvent
    }

    private func input(for type: CGEventType, at point: CGPoint) -> DragTracker.Input? {
        switch type {
        case .leftMouseDown: return .down(point, onComposer: isOnComposer(point))
        case .leftMouseDragged: return .dragged(point)
        case .leftMouseUp: return .up(point)
        default: return nil
        }
    }

    private func replayClick(endingWith mouseUp: CGEvent) {
        guard mode == .intercepting, let down = heldMouseDown, let up = mouseUp.copy() else { return }
        heldMouseDown = nil
        for event in [down, up] {
            event.setIntegerValueField(.eventSourceUserData, value: Self.replayMarker)
        }
        for event in [down, up] {
            event.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Event tap

    private func startTap() -> Bool {
        guard Self.hasAccessibility else { return false }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let interceptor = Unmanaged<MouseInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
                // The tap's run loop source is on the main run loop.
                nonisolated(unsafe) let tapEvent = event
                let swallow = MainActor.assumeIsolated { interceptor.handleTap(type: type, event: tapEvent) }
                return swallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            Log.app.error("CGEvent.tapCreate failed even though Accessibility is granted")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        runLoopSource = source
        return true
    }

    /// Returns true when the event must be swallowed.
    private func handleTap(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        return process(type: type, event: event)
    }

    // MARK: - Passive fallback

    private func startMonitor() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            guard let cgEvent = event.cgEvent else { return }
            MainActor.assumeIsolated { _ = self?.process(type: cgEvent.type, event: cgEvent) }
        }
    }
}
