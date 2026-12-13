import Testing
@testable import ClaudeSnapCore

@Suite("Folder name roll direction")
struct RollDirectionTests {
    @Test("Next rolls up; wrapping from the last back to the first rolls down")
    func next() {
        #expect(RollDirection.forChange(from: 0, to: 1, intent: .next) == .up)
        #expect(RollDirection.forChange(from: 4, to: 0, intent: .next) == .down)
    }

    @Test("Previous rolls down; wrapping from the first to the last rolls up")
    func previous() {
        #expect(RollDirection.forChange(from: 2, to: 1, intent: .previous) == .down)
        #expect(RollDirection.forChange(from: 0, to: 4, intent: .previous) == .up)
    }

    @Test("Picking from the menu rolls by list position")
    func pick() {
        #expect(RollDirection.forChange(from: 1, to: 3, intent: .pick) == .up)
        #expect(RollDirection.forChange(from: 3, to: 1, intent: .pick) == .down)
    }
}
