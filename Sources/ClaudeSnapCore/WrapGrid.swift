import CoreGraphics

/// Equal-sized items laid out left to right, wrapping onto a new row when
/// the next one would not fit. Used for the thumbnails above the text.
public struct WrapGrid: Equatable, Sendable {
    public let itemSize: CGSize
    /// The gap between items, across and down.
    public let spacing: CGFloat

    public init(itemSize: CGSize, spacing: CGFloat) {
        self.itemSize = itemSize
        self.spacing = spacing
    }

    /// How many items fit side by side in `width`; at least one.
    public func columns(fitting width: CGFloat) -> Int {
        let step = itemSize.width + spacing
        guard width.isFinite, step > 0 else { return Int.max }
        return max(1, Int(((width + spacing) / step).rounded(.down)))
    }

    public func rows(count: Int, columns: Int) -> Int {
        guard count > 0 else { return 0 }
        let perRow = max(1, columns)
        return (count + perRow - 1) / perRow
    }

    /// The top-left corner of item `index`.
    public func origin(of index: Int, columns: Int) -> CGPoint {
        let perRow = max(1, columns)
        let column = index % perRow
        let row = index / perRow
        return CGPoint(
            x: CGFloat(column) * (itemSize.width + spacing),
            y: CGFloat(row) * (itemSize.height + spacing)
        )
    }

    public func size(count: Int, columns: Int) -> CGSize {
        guard count > 0 else { return .zero }
        let across = min(count, max(1, columns))
        return CGSize(
            width: CGFloat(across) * itemSize.width + CGFloat(across - 1) * spacing,
            height: height(rows: rows(count: count, columns: columns))
        )
    }

    public func height(rows: Int) -> CGFloat {
        guard rows > 0 else { return 0 }
        return CGFloat(rows) * itemSize.height + CGFloat(rows - 1) * spacing
    }
}
