import AppKit
import ClaudeSnapCore
import ScreenCaptureKit

enum CaptureError: Error, CustomStringConvertible {
    case permissionDenied
    case offScreen
    case failed(String)

    var description: String {
        switch self {
        case .permissionDenied:
            return "ClaudeSnap needs Screen Recording permission. Allow it in System Settings › Privacy & Security › Screen & System Audio Recording, then try again."
        case .offScreen:
            return "The selection is not on any display."
        case .failed(let detail):
            return "Screen capture failed: \(detail)"
        }
    }
}

@MainActor
enum ScreenCapturer {
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the system prompt the first time; afterwards it only reports.
    @discardableResult
    static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    /// Captures a region live, as it is on screen now, leaving out ClaudeSnap's
    /// own windows (composer and selection dim).
    ///
    /// - Parameters:
    ///   - rect: global Quartz coordinates (origin top-left of the primary display).
    ///   - anchor: where the drag began; picks the display when the rect spans several.
    static func capture(rect: CGRect, anchor: CGPoint) async throws -> CGImage {
        guard hasPermission || requestPermission() else { throw CaptureError.permissionDenied }
        guard let screen = screen(containing: anchor) ?? screen(containing: CGPoint(x: rect.midX, y: rect.midY)),
              let displayID = screen.displayID,
              let local = ScreenGeometry.localRect(rect, in: CGDisplayBounds(displayID)) else {
            throw CaptureError.offScreen
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.failed(error.localizedDescription)
        }
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.offScreen
        }
        let ownApps = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])

        let configuration = SCStreamConfiguration()
        let scale = screen.backingScaleFactor
        configuration.sourceRect = local
        configuration.width = max(1, Int((local.width * scale).rounded()))
        configuration.height = max(1, Int((local.height * scale).rounded()))
        configuration.showsCursor = false
        configuration.captureResolution = .best
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        } catch {
            throw CaptureError.failed(error.localizedDescription)
        }
    }

    /// The whole display under `point`, for cropping selections out of later.
    static func captureDisplay(containing point: CGPoint) async throws -> DisplayShot {
        guard let id = screen(containing: point)?.displayID else { throw CaptureError.offScreen }
        let bounds = CGDisplayBounds(id)
        let image = try await capture(rect: bounds, anchor: point)
        return DisplayShot(image: image, bounds: bounds)
    }

    /// - Parameter point: global Quartz coordinates.
    static func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { screen in
            guard let id = screen.displayID else { return false }
            return CGDisplayBounds(id).contains(point)
        }
    }

    /// Height of the primary display, for flipping Quartz and Cocoa coordinates.
    static var primaryHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

/// A capture of one whole display, taken while the user is still dragging,
/// so letting go only needs a crop.
struct DisplayShot {
    let image: CGImage
    /// Global Quartz points.
    let bounds: CGRect

    /// The selection's pixels, or nil if it is not on this display.
    func crop(_ rect: CGRect) -> CGImage? {
        guard bounds.contains(CGPoint(x: rect.midX, y: rect.midY)) else { return nil }
        let pixels = SelectionGeometry.pixelCrop(
            ofGlobal: rect, inDisplay: bounds,
            imagePixelSize: CGSize(width: image.width, height: image.height)
        )
        guard pixels.width >= 1, pixels.height >= 1 else { return nil }
        return image.cropping(to: pixels)
    }
}
