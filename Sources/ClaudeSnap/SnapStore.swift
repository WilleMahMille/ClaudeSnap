import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One folder per snap under Application Support/ClaudeSnap/Snaps, holding
/// the screenshots, the prompt and the launch script.
struct SnapFolder {
    let url: URL

    static func create(in base: URL, now: Date = Date()) throws -> SnapFolder {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suffix = UUID().uuidString.prefix(6).lowercased()
        let url = base.appendingPathComponent("\(formatter.string(from: now))-\(suffix)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return SnapFolder(url: url)
    }

    var promptFile: URL { url.appendingPathComponent("prompt.txt") }

    func nextScreenshotURL() -> URL {
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        let count = existing.filter { $0.hasPrefix("screenshot-") }.count
        return url.appendingPathComponent("screenshot-\(count + 1).png")
    }

    /// Claims the next screenshot file name right away (an empty file), so
    /// the PNG can be written in the background without name clashes.
    func reserveScreenshotURL() throws -> URL {
        let target = nextScreenshotURL()
        guard FileManager.default.createFile(atPath: target.path, contents: nil) else {
            throw SnapStoreError.cannotCreateImage(target.path)
        }
        return target
    }

    /// Encodes and writes a PNG; safe to call off the main thread.
    nonisolated static func writePNG(_ image: CGImage, to target: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            target as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else {
            throw SnapStoreError.cannotCreateImage(target.path)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw SnapStoreError.cannotCreateImage(target.path)
        }
    }

    func writePNG(_ image: CGImage) throws -> URL {
        let target = nextScreenshotURL()
        guard let destination = CGImageDestinationCreateWithURL(
            target as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else {
            throw SnapStoreError.cannotCreateImage(target.path)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw SnapStoreError.cannotCreateImage(target.path)
        }
        return target
    }

    func removeIfUnused() {
        try? FileManager.default.removeItem(at: url)
    }
}

enum SnapStoreError: Error, CustomStringConvertible {
    case cannotCreateImage(String)

    var description: String {
        switch self {
        case .cannotCreateImage(let path): return "Could not save the screenshot to \(path)."
        }
    }
}
