import AppKit
import ClaudeSnapCore
@preconcurrency import ScreenCaptureKit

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

    /// Asking ScreenCaptureKit for the display list takes tens to hundreds of
    /// milliseconds, so it is asked once and kept until the displays change.
    /// Only a list that includes ClaudeSnap itself is kept, because captures
    /// must leave out ClaudeSnap's own windows.
    private static var cachedContent: SCShareableContent?

    /// Fetches the display list ahead of the first capture, and takes one
    /// tiny throwaway capture: ScreenCaptureKit's first capture is slow
    /// enough to stall the first drag otherwise.
    static func prefetch() {
        guard hasPermission else { return }
        Task {
            _ = try? await shareableContent()
            let started = CACurrentMediaTime()
            guard let main = NSScreen.screens.first, let id = main.displayID else { return }
            let corner = CGPoint(x: CGDisplayBounds(id).minX, y: CGDisplayBounds(id).minY)
            _ = try? await capture(rect: CGRect(origin: corner, size: CGSize(width: 1, height: 1)), anchor: corner)
            Log.timing.info("capture warm-up took \(Int((CACurrentMediaTime() - started) * 1000), privacy: .public) ms")
        }
    }

    /// Forgets the display list, e.g. after a display is added or removed.
    static func invalidate() {
        cachedContent = nil
    }

    private static func shareableContent(fresh: Bool = false) async throws -> SCShareableContent {
        if !fresh, let cachedContent { return cachedContent }
        let content: SCShareableContent
        do {
            // All windows, not only on-screen ones: ClaudeSnap may have none
            // on screen yet, and must still be listed to be left out.
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            throw CaptureError.failed(error.localizedDescription)
        }
        if content.applications.contains(where: \.isClaudeSnap) { cachedContent = content }
        return content
    }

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

        do {
            return try await capture(local, of: displayID, scale: screen.backingScaleFactor, content: shareableContent())
        } catch {
            // The kept display list may be stale (a display changed): retry once with a fresh one.
            invalidate()
            return try await capture(local, of: displayID, scale: screen.backingScaleFactor, content: shareableContent(fresh: true))
        }
    }

    /// Off the main actor: building the filter and taking the shot stalls the
    /// outline for tens of milliseconds at the start of a drag otherwise.
    @concurrent
    private nonisolated static func capture(
        _ local: CGRect, of displayID: CGDirectDisplayID, scale: CGFloat, content: SCShareableContent
    ) async throws -> CGImage {
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.offScreen
        }
        let ownApps = content.applications.filter(\.isClaudeSnap)
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])

        let configuration = SCStreamConfiguration()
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

private extension SCRunningApplication {
    var isClaudeSnap: Bool { bundleIdentifier == Bundle.main.bundleIdentifier }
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
