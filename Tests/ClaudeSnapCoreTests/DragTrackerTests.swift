import CoreGraphics
import Testing
@testable import ClaudeSnapCore

@Suite("Click vs. drag")
struct DragTrackerTests {
    private let origin = CGPoint(x: 100, y: 100)

    private func run(_ inputs: [DragTracker.Input]) -> [DragTracker.Step] {
        var tracker = DragTracker()
        var steps: [DragTracker.Step] = []
        for input in inputs {
            let step = tracker.handle(input)
            steps.append(step)
            tracker = step.next
        }
        return steps
    }

    @Test("A plain click is held, then replayed to the app below")
    func clickIsReplayed() {
        let steps = run([.down(origin, onComposer: false), .up(origin)])
        #expect(steps.map(\.consumeEvent) == [true, true])
        #expect(steps[0].effect == nil)
        #expect(steps[1].effect == .replayClick)
        #expect(steps[1].next == DragTracker())
    }

    @Test("Jitter under 2 points is still a click")
    func jitterIsClick() {
        let steps = run([
            .down(origin, onComposer: false),
            .dragged(CGPoint(x: 101, y: 101)),
            .up(CGPoint(x: 101, y: 101)),
        ])
        #expect(steps[1].effect == nil)
        #expect(steps[2].effect == .replayClick)
    }

    @Test("Moving 2 points starts a selection")
    func twoPointsStartsSelection() {
        let steps = run([
            .down(origin, onComposer: false),
            .dragged(CGPoint(x: 102, y: 100)),
        ])
        #expect(steps[1].effect == .selectionChanged(anchor: origin, rect: CGRect(x: 100, y: 100, width: 2, height: 0)))
    }

    @Test("A drag becomes a selection and ends in a screenshot")
    func dragSelects() {
        let end = CGPoint(x: 300, y: 250)
        let steps = run([
            .down(origin, onComposer: false),
            .dragged(CGPoint(x: 120, y: 110)),
            .dragged(end),
            .up(end),
        ])
        let allConsumed = steps.allSatisfy(\.consumeEvent)
        #expect(allConsumed)
        #expect(steps[1].effect == .selectionChanged(anchor: origin, rect: CGRect(x: 100, y: 100, width: 20, height: 10)))
        #expect(steps[2].effect == .selectionChanged(anchor: origin, rect: CGRect(x: 100, y: 100, width: 200, height: 150)))
        #expect(steps[3].effect == .selectionFinished(anchor: origin, rect: CGRect(x: 100, y: 100, width: 200, height: 150)))
        #expect(steps[3].next == DragTracker())
    }

    @Test("A thin drag is cancelled instead of producing a sliver")
    func thinDragCancels() {
        let steps = run([
            .down(origin, onComposer: false),
            .dragged(CGPoint(x: 160, y: 101)),
            .up(CGPoint(x: 160, y: 101)),
        ])
        #expect(steps[2].effect == .selectionCancelled)
    }

    @Test("Mouse use inside the composer is never intercepted")
    func composerPassesThrough() {
        let steps = run([
            .down(origin, onComposer: true),
            .dragged(CGPoint(x: 300, y: 300)),
            .up(CGPoint(x: 300, y: 300)),
        ])
        #expect(steps.map(\.consumeEvent) == [false, false, false])
        let noEffects = steps.allSatisfy { $0.effect == nil }
        #expect(noEffects)
        #expect(steps[2].next == DragTracker())
    }

    @Test("Stray drags and ups without a down pass through")
    func strayEvents() {
        let steps = run([.dragged(origin), .up(origin)])
        #expect(steps.map(\.consumeEvent) == [false, false])
    }

    @Test("A new down while a click is pending restarts from the new point")
    func doubleDown() {
        let second = CGPoint(x: 50, y: 50)
        let steps = run([.down(origin, onComposer: false), .down(second, onComposer: false)])
        #expect(steps[1].next == DragTracker(phase: .pending(start: second)))
        #expect(steps[1].consumeEvent)
    }
}

@Suite("Screen geometry")
struct ScreenGeometryTests {
    @Test("Flipping between top-left and bottom-left origins is its own inverse")
    func flip() {
        let cg = CGRect(x: 10, y: 20, width: 100, height: 50)
        let cocoa = ScreenGeometry.flipped(cg, primaryHeight: 1000)
        #expect(cocoa == CGRect(x: 10, y: 930, width: 100, height: 50))
        #expect(ScreenGeometry.flipped(cocoa, primaryHeight: 1000) == cg)
    }

    @Test("Global selection maps to display-local points, clipped to the display")
    func localRect() {
        let display = CGRect(x: 1470, y: 0, width: 1920, height: 1080)
        let local = ScreenGeometry.localRect(CGRect(x: 1400, y: 100, width: 200, height: 100), in: display)
        #expect(local == CGRect(x: 0, y: 100, width: 130, height: 100))
        #expect(ScreenGeometry.localRect(CGRect(x: 0, y: 0, width: 10, height: 10), in: display) == nil)
    }
}
