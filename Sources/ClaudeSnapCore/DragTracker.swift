import CoreGraphics

/// Decides, event by event, whether a left-button gesture is a click (handed
/// back to the app below) or a drag (a screenshot selection). Points are in
/// global screen coordinates; the tracker never mutates, it returns the next one.
public struct DragTracker: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        /// Mouse is down outside the composer; not yet known if it is a drag.
        case pending(start: CGPoint)
        case selecting(start: CGPoint)
        /// Gesture belongs to the composer itself; leave it alone.
        case passingThrough
    }

    public enum Input: Equatable, Sendable {
        case down(CGPoint, onComposer: Bool)
        case dragged(CGPoint)
        case up(CGPoint)
    }

    public enum Effect: Equatable, Sendable {
        /// Re-post the held mouse-down and this mouse-up: it was a plain click.
        case replayClick
        case selectionChanged(anchor: CGPoint, rect: CGRect)
        case selectionFinished(anchor: CGPoint, rect: CGRect)
        case selectionCancelled
    }

    public struct Step: Equatable, Sendable {
        public let next: DragTracker
        /// True when the original event must not reach other apps.
        public let consumeEvent: Bool
        public let effect: Effect?
    }

    /// Movement, in points, after which a press counts as a drag.
    public static let dragThreshold: CGFloat = 2

    public let phase: Phase

    public init(phase: Phase = .idle) {
        self.phase = phase
    }

    public func handle(_ input: Input) -> Step {
        switch (phase, input) {
        case (_, .down(let point, let onComposer)):
            return onComposer
                ? Step(next: DragTracker(phase: .passingThrough), consumeEvent: false, effect: nil)
                : Step(next: DragTracker(phase: .pending(start: point)), consumeEvent: true, effect: nil)

        case (.pending(let start), .dragged(let point)):
            guard Self.distance(start, point) >= Self.dragThreshold else {
                return Step(next: self, consumeEvent: true, effect: nil)
            }
            return selecting(from: start, to: point)

        case (.pending, .up):
            return Step(next: DragTracker(), consumeEvent: true, effect: .replayClick)

        case (.selecting(let start), .dragged(let point)):
            return selecting(from: start, to: point)

        case (.selecting(let start), .up(let point)):
            let rect = SelectionGeometry.rect(from: start, to: point)
            let effect: Effect = SelectionGeometry.isUsable(rect)
                ? .selectionFinished(anchor: start, rect: rect)
                : .selectionCancelled
            return Step(next: DragTracker(), consumeEvent: true, effect: effect)

        case (.passingThrough, .up), (.idle, .up):
            return Step(next: DragTracker(), consumeEvent: false, effect: nil)

        case (.passingThrough, .dragged), (.idle, .dragged):
            return Step(next: self, consumeEvent: false, effect: nil)
        }
    }

    private func selecting(from start: CGPoint, to point: CGPoint) -> Step {
        Step(
            next: DragTracker(phase: .selecting(start: start)),
            consumeEvent: true,
            effect: .selectionChanged(anchor: start, rect: SelectionGeometry.rect(from: start, to: point))
        )
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(b.x - a.x, b.y - a.y)
    }
}

/// Conversions between Quartz global coordinates (origin top-left of the
/// primary display, used by CGEvent and ScreenCaptureKit) and Cocoa ones
/// (origin bottom-left, used by NSWindow and NSScreen).
public enum ScreenGeometry {
    public static func flipped(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func flipped(_ point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    /// The part of a global rect on one display, relative to that display's
    /// top-left corner. Nil when they do not overlap.
    public static func localRect(_ rect: CGRect, in displayBounds: CGRect) -> CGRect? {
        let overlap = rect.intersection(displayBounds)
        guard !overlap.isNull, !overlap.isEmpty else { return nil }
        return overlap.offsetBy(dx: -displayBounds.minX, dy: -displayBounds.minY)
    }
}
