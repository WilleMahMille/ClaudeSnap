import Testing
@testable import ClaudeSnapCore

@Suite("Folder menu")
struct FolderMenuTests {
    @Test("Rows run upward from the current folder: current, the next, then the rest, wrapping")
    func order() {
        let menu = FolderMenuState(count: 5, current: 3)
        #expect(menu.rows == [3, 4, 0, 1, 2])
        #expect(menu.highlighted == 3)
    }

    @Test("Up moves the highlight up the menu and stops at the top")
    func up() {
        var menu = FolderMenuState(count: 3, current: 0)
        menu = menu.moving(.up)
        #expect(menu.highlighted == 1)
        menu = menu.moving(.up).moving(.up)
        #expect(menu.highlighted == 2)
    }

    @Test("Down moves back toward the current folder and stops there")
    func down() {
        let menu = FolderMenuState(count: 3, current: 1).moving(.up).moving(.down).moving(.down)
        #expect(menu.highlighted == 1)
    }

    @Test("Moves return new values")
    func immutable() {
        let menu = FolderMenuState(count: 3, current: 0)
        _ = menu.moving(.up)
        #expect(menu.highlighted == 0)
    }

    @Test("Highlighting by hover picks that folder's row")
    func hover() {
        #expect(FolderMenuState(count: 4, current: 2).highlighting(0).highlighted == 0)
        #expect(FolderMenuState(count: 4, current: 2).highlighting(9).highlighted == 2)
    }

    @Test("No folders gives an empty menu")
    func empty() {
        #expect(FolderMenuState(count: 0, current: 0).rows.isEmpty)
    }
}
