import AppKit

/// Screenshots kept in memory, so a thumbnail shows instantly even while its
/// PNG is still being written in the background.
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSURL, NSImage>()

    func store(_ image: CGImage, for url: URL) {
        let size = NSSize(width: image.width, height: image.height)
        cache.setObject(NSImage(cgImage: image, size: size), forKey: url as NSURL)
    }

    /// From memory, else from disk.
    func image(for url: URL) -> NSImage? {
        if let image = cache.object(forKey: url as NSURL) { return image }
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}
