import ClaudeSnapCore
import SwiftUI

/// Places equal-sized subviews left to right, wrapping onto new rows; the
/// arithmetic lives in `WrapGrid`.
struct WrapLayout: Layout {
    let grid: WrapGrid

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let columns = grid.columns(fitting: proposal.width ?? .infinity)
        return grid.size(count: subviews.count, columns: columns)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = grid.columns(fitting: bounds.width)
        let itemProposal = ProposedViewSize(grid.itemSize)
        for (index, subview) in subviews.enumerated() {
            let origin = grid.origin(of: index, columns: columns)
            subview.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: itemProposal
            )
        }
    }
}
