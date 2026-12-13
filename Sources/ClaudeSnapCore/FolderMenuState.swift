/// The folder drop-down. It opens upward out of the folder selector: the
/// current folder is the bottom row, sitting exactly where the selector is,
/// and the others stack above it, the next folder first, wrapping around.
public struct FolderMenuState: Sendable, Equatable {
    public enum Move: Sendable { case up, down }

    /// Environment indices from the bottom row upward.
    public let rows: [Int]
    /// The environment index under the highlight.
    public let highlighted: Int

    public init(count: Int, current: Int) {
        let start = (0..<max(count, 0)).contains(current) ? current : 0
        self.init(rows: (0..<max(count, 0)).map { (start + $0) % count }, highlighted: start)
    }

    private init(rows: [Int], highlighted: Int) {
        self.rows = rows
        self.highlighted = highlighted
    }

    /// Up goes up the menu (away from the current folder), down comes back;
    /// neither wraps.
    public func moving(_ move: Move) -> FolderMenuState {
        guard let position = rows.firstIndex(of: highlighted) else { return self }
        let next = move == .up ? min(position + 1, rows.count - 1) : max(position - 1, 0)
        return FolderMenuState(rows: rows, highlighted: rows[next])
    }

    /// Highlights `index`, e.g. under the mouse; ignored if it is not a row.
    public func highlighting(_ index: Int) -> FolderMenuState {
        rows.contains(index) ? FolderMenuState(rows: rows, highlighted: index) : self
    }
}
