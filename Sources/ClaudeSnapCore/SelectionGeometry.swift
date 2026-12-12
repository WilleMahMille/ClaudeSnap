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

    /// Pixel rect of `selection` inside a capture of a whole display. Both
    /// rects are global Quartz points (origin top-left), so no flip is needed.
    public static func pixelCrop(ofGlobal selection: CGRect, inDisplay display: CGRect, imagePixelSize: CGSize) -> CGRect {
        guard display.width > 0, display.height > 0 else { return .zero }
        let scaleX = imagePixelSize.width / display.width
        let scaleY = imagePixelSize.height / display.height
        let scaled = CGRect(
            x: (selection.minX - display.minX) * scaleX,
            y: (selection.minY - display.minY) * scaleY,
            width: selection.width * scaleX,
            height: selection.height * scaleY
        ).integral
        let clipped = scaled.intersection(CGRect(origin: .zero, size: imagePixelSize))
        return clipped.isNull ? .zero : clipped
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
