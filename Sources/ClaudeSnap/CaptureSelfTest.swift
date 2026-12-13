import AppKit
import ClaudeSnapCore

/// claudesnap://selftest?drags=8&ms=300 replays drags through the session's
/// own drag handling, so capture timing can be measured without a mouse.
/// The timings land in the "timing" log (see CaptureTiming). Off unless
/// turned on with:
/// defaults write io.github.willemahmille.claudesnap CaptureSelfTest -bool true
@MainActor
enum CaptureSelfTest {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "CaptureSelfTest") }

    private static let tick: Duration = .milliseconds(8)
    private static let pause: Duration = .milliseconds(900)

    static func run(on session: SnapSession, url: URL) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String, _ fallback: Int) -> Int {
            query.first { $0.name == name }?.value.flatMap(Int.init) ?? fallback
        }
        let drags = min(20, max(1, value("drags", 1)))
        let dragMs = min(3000, max(16, value("ms", 300)))
        Task {
            try? await Task.sleep(for: pause)
            for index in 0..<drags {
                await drag(on: session, index: index, milliseconds: dragMs)
                try? await Task.sleep(for: pause)
            }
        }
    }

    /// Quartz global coordinates on the main display.
    private static func drag(on session: SnapSession, index: Int, milliseconds: Int) async {
        let start = CGPoint(x: 300 + CGFloat(index % 4) * 60, y: 200 + CGFloat(index % 3) * 40)
        let size = CGSize(width: 320, height: 200)
        let steps = max(2, milliseconds / 8)
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let rect = CGRect(origin: start, size: CGSize(width: size.width * t, height: size.height * t))
            session.simulate(.selectionChanged(anchor: start, rect: rect))
            try? await Task.sleep(for: tick)
        }
        session.simulate(.selectionFinished(anchor: start, rect: CGRect(origin: start, size: size)))
    }
}
