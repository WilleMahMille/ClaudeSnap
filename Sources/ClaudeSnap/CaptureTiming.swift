import QuartzCore

/// Logs how long each stage of a capture takes, measured from letting go of
/// the drag. Read with:
/// log show --last 5m --info --predicate 'subsystem == "io.github.willemahmille.claudesnap" AND category == "timing"'
@MainActor
enum CaptureTiming {
    private static var dragStart: CFTimeInterval?
    private static var release: CFTimeInterval?
    private static var dim = DimStats()
    /// When the first redraws of a drag landed, in ms from drag start.
    private static var firstDraws: [Int] = []
    private static let firstDrawsLogged = 6
    private static var dragMarks = 0

    static func dragBegan() {
        dragStart = CACurrentMediaTime()
        release = nil
        dim = DimStats()
        firstDraws = []
        dragMarks = 0
    }

    /// A step of the drag's first moments, e.g. the overlay ordered front.
    static func dragMark(_ stage: String) {
        guard let dragStart, release == nil, dragMarks < firstDrawsLogged else { return }
        dragMarks += 1
        Log.timing.info("drag +\(milliseconds(since: dragStart), privacy: .public) ms: \(stage, privacy: .public)")
    }

    /// One redraw of the outline and dim during a drag.
    static func dimDrawn(took seconds: CFTimeInterval) {
        dim = dim.adding(seconds, at: CACurrentMediaTime())
        guard let dragStart, firstDraws.count < firstDrawsLogged else { return }
        firstDraws.append(milliseconds(since: dragStart))
        if firstDraws.count == firstDrawsLogged {
            Log.timing.info("drag first redraws at \(firstDraws.map(String.init).joined(separator: ", "), privacy: .public) ms")
        }
    }

    /// The whole-display capture taken during the drag has finished.
    static func displayShotReady(succeeded: Bool) {
        guard let dragStart else { return }
        let ms = milliseconds(since: dragStart)
        let pending = release == nil ? "before release" : "after release"
        Log.timing.info("capture display shot \(succeeded ? "ready" : "failed", privacy: .public) +\(ms, privacy: .public) ms from drag start (\(pending, privacy: .public))")
    }

    static func released() {
        release = CACurrentMediaTime()
        mark("released; drag \(dim.summary)")
    }

    static func mark(_ stage: String) {
        guard let release else { return }
        Log.timing.info("capture +\(milliseconds(since: release), privacy: .public) ms: \(stage, privacy: .public)")
    }

    static func finish(_ stage: String) {
        mark(stage)
        release = nil
        dragStart = nil
    }

    private static func milliseconds(since start: CFTimeInterval) -> Int {
        Int(((CACurrentMediaTime() - start) * 1000).rounded())
    }
}

/// How costly the outline's redraws were during one drag.
struct DimStats {
    private(set) var count = 0
    private var total: CFTimeInterval = 0
    private var longest: CFTimeInterval = 0
    private var last: CFTimeInterval?
    private var longestGap: CFTimeInterval = 0

    func adding(_ seconds: CFTimeInterval, at now: CFTimeInterval) -> DimStats {
        var next = self
        next.count += 1
        next.total += seconds
        next.longest = max(longest, seconds)
        if let last { next.longestGap = max(longestGap, now - last) }
        next.last = now
        return next
    }

    var summary: String {
        func ms(_ s: CFTimeInterval) -> String { String(format: "%.1f", s * 1000) }
        let avg = count > 0 ? total / Double(count) : 0
        return "redraws=\(count) avg=\(ms(avg))ms max=\(ms(longest))ms maxGapBetween=\(ms(longestGap))ms"
    }
}
