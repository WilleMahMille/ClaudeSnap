import CoreGraphics
import Testing
@testable import ClaudeSnapCore

@Suite("Thumbnail wrap grid")
struct WrapGridTests {
    private let grid = WrapGrid(itemSize: CGSize(width: 76, height: 56), spacing: 10)

    @Test("As many columns fit as the width allows, never fewer than one")
    func columns() {
        #expect(grid.columns(fitting: 590) == 6)
        #expect(grid.columns(fitting: 76) == 1)
        #expect(grid.columns(fitting: 161) == 1)
        #expect(grid.columns(fitting: 162) == 2)
        #expect(grid.columns(fitting: 10) == 1)
    }

    @Test("Rows fill left to right, then wrap onto a new row below")
    func origins() {
        #expect(grid.origin(of: 0, columns: 3) == CGPoint(x: 0, y: 0))
        #expect(grid.origin(of: 2, columns: 3) == CGPoint(x: 172, y: 0))
        #expect(grid.origin(of: 3, columns: 3) == CGPoint(x: 0, y: 66))
        #expect(grid.origin(of: 7, columns: 3) == CGPoint(x: 86, y: 132))
    }

    @Test("Row count rounds up; nothing takes no rows")
    func rows() {
        #expect(grid.rows(count: 0, columns: 3) == 0)
        #expect(grid.rows(count: 3, columns: 3) == 1)
        #expect(grid.rows(count: 4, columns: 3) == 2)
    }

    @Test("The size spans the widest row and every row")
    func size() {
        #expect(grid.size(count: 0, columns: 3) == .zero)
        #expect(grid.size(count: 2, columns: 3) == CGSize(width: 162, height: 56))
        #expect(grid.size(count: 4, columns: 3) == CGSize(width: 248, height: 122))
    }

    @Test("The height of a number of rows includes the gaps between them")
    func height() {
        #expect(grid.height(rows: 0) == 0)
        #expect(grid.height(rows: 1) == 56)
        #expect(grid.height(rows: 2) == 122)
    }
}
