import CoreGraphics

/// Maps a drag in an overlay view (points, origin bottom-left) onto the
/// frozen screenshot (pixels, origin top-left).
public enum SelectionGeometry {
    /// Smaller drags than this, in points, count as a click, not a selection.
    public static let minimumSide: CGFloat = 4

    public static func rect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    public static func isUsable(_ selection: CGRect) -> Bool {
        selection.width >= minimumSide && selection.height >= minimumSide
    }

    public static func pixelCrop(for selection: CGRect, viewSize: CGSize, imagePixelSize: CGSize) -> CGRect {
        guard viewSize.width > 0, viewSize.height > 0 else { return .null }
        let scaleX = imagePixelSize.width / viewSize.width
        let scaleY = imagePixelSize.height / viewSize.height
        let flippedY = viewSize.height - selection.maxY
        let scaled = CGRect(
            x: selection.minX * scaleX,
            y: flippedY * scaleY,
            width: selection.width * scaleX,
            height: selection.height * scaleY
        ).integral
        let bounds = CGRect(origin: .zero, size: imagePixelSize)
        let clipped = scaled.intersection(bounds)
        return clipped.isNull ? .zero : clipped
    }
}
