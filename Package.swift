// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClaudeSnap",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ClaudeSnap", targets: ["ClaudeSnap"]),
    ],
    targets: [
        // Pure, AppKit-free logic: everything that can be unit tested.
        .target(name: "ClaudeSnapCore"),
        // The menu bar app: capture overlay, composer panel, hotkey, launching.
        .executableTarget(
            name: "ClaudeSnap",
            dependencies: ["ClaudeSnapCore"]
        ),
        .testTarget(
            name: "ClaudeSnapCoreTests",
            dependencies: ["ClaudeSnapCore"]
        ),
    ]
)
