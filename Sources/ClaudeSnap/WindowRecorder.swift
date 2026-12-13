import AppKit
import CoreImage
@preconcurrency import ScreenCaptureKit

/// Self-test only: records a region of one of ClaudeSnap's own windows as
/// PNG frames, so an animation can be checked frame by frame without a
/// screen recording.
final class WindowRecorder: NSObject, SCStreamOutput, @unchecked Sendable {
    private let folder: URL
    private let queue = DispatchQueue(label: "claudesnap.selftest.recorder")
    private let context = CIContext()
    private var stream: SCStream?
    private var count = 0

    init(folder: URL) {
        self.folder = folder
    }

    /// - Parameter region: in window points, top-left origin.
    func start(windowNumber: Int, region: CGRect, scale: CGFloat) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == CGWindowID(windowNumber) }) else {
            throw CaptureError.failed("self-test window \(windowNumber) not found")
        }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = region
        configuration.width = Int(region.width * scale)
        configuration.height = Int(region.height * scale)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 120)
        configuration.showsCursor = false
        let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: configuration, delegate: nil)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, Self.isComplete(sampleBuffer), let pixels = sampleBuffer.imageBuffer else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        guard let cgImage = context.createCGImage(image, from: image.extent),
              let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else { return }
        let ms = Int((sampleBuffer.presentationTimeStamp.seconds * 1000).rounded())
        let name = String(format: "f%04d_%d.png", count, ms)
        count += 1
        try? png.write(to: folder.appendingPathComponent(name))
    }

    /// Idle frames repeat the last one; only frames with new content count.
    private static func isComplete(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: raw) else { return false }
        return status == .complete
    }
}
