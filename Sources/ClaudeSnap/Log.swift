import os

enum Log {
    static let app = Logger(subsystem: "io.github.willemahmille.claudesnap", category: "app")
    static let capture = Logger(subsystem: "io.github.willemahmille.claudesnap", category: "capture")
    static let launch = Logger(subsystem: "io.github.willemahmille.claudesnap", category: "launch")
    static let timing = Logger(subsystem: "io.github.willemahmille.claudesnap", category: "timing")
}
