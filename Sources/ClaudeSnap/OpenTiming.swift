import QuartzCore

/// Logs how long each stage of opening the composer takes, measured from the
/// hotkey. Read with:
/// log show --last 5m --info --predicate 'subsystem == "io.github.willemahmille.claudesnap" AND category == "timing"'
@MainActor
enum OpenTiming {
    private static var start: CFTimeInterval?

    static func begin() {
        start = CACurrentMediaTime()
    }

    static func mark(_ stage: String) {
        guard let start else { return }
        let ms = Int(((CACurrentMediaTime() - start) * 1000).rounded())
        Log.timing.info("open +\(ms, privacy: .public) ms: \(stage, privacy: .public)")
    }
}
