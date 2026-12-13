import Foundation
import Testing
@testable import ClaudeSnapCore

@Suite("Attachment removal and stepping")
struct AttachmentNavigationTests {
    private let a = URL(fileURLWithPath: "/tmp/snap-a.png")
    private let b = URL(fileURLWithPath: "/tmp/snap-b.png")
    private let c = URL(fileURLWithPath: "/tmp/snap-c.png")

    private var state: ComposerState {
        ComposerState(environmentCount: 1, attachments: [a, b, c])
    }

    @Test("Removing by URL drops exactly that screenshot")
    func removeByURL() {
        let original = state
        let removed = original.removingAttachment(b)
        #expect(removed.attachments == [a, c])
        #expect(original.attachments == [a, b, c])
    }

    @Test("Removing a URL that is not attached changes nothing")
    func removeMissing() {
        let missing = URL(fileURLWithPath: "/tmp/other.png")
        #expect(state.removingAttachment(missing) == state)
    }

    @Test("Stepping moves to the neighbour and wraps around")
    func stepping() {
        #expect(state.attachment(after: a, step: 1) == b)
        #expect(state.attachment(after: c, step: 1) == a)
        #expect(state.attachment(after: a, step: -1) == c)
        #expect(state.attachment(after: b, step: -1) == a)
    }

    @Test("Stepping from an unknown URL or with no screenshots gives nil")
    func steppingNil() {
        let missing = URL(fileURLWithPath: "/tmp/other.png")
        #expect(state.attachment(after: missing, step: 1) == nil)
        #expect(ComposerState(environmentCount: 1).attachment(after: a, step: 1) == nil)
    }
}

@Suite("Thumbnail keys")
struct ThumbnailKeyTests {
    @Test("Arrows, Space, Backspace and Escape map to thumbnail keys")
    func mapping() {
        #expect(ThumbnailKey.resolve(.upArrow, modifiers: []) == .up)
        #expect(ThumbnailKey.resolve(.downArrow, modifiers: []) == .down)
        #expect(ThumbnailKey.resolve(.leftArrow, modifiers: []) == .left)
        #expect(ThumbnailKey.resolve(.rightArrow, modifiers: []) == .right)
        #expect(ThumbnailKey.resolve(.character(" "), modifiers: []) == .space)
        #expect(ThumbnailKey.resolve(.backspace, modifiers: []) == .backspace)
        #expect(ThumbnailKey.resolve(.escape, modifiers: []) == .escape)
    }

    @Test("Other keys and modified keys are not thumbnail keys")
    func others() {
        #expect(ThumbnailKey.resolve(.character("a"), modifiers: []) == nil)
        #expect(ThumbnailKey.resolve(.character(" "), modifiers: .shift) == nil)
        #expect(ThumbnailKey.resolve(.upArrow, modifiers: .shift) == nil)
        #expect(ThumbnailKey.resolve(.returnKey, modifiers: []) == nil)
    }

    @Test("Arrow keys and Backspace do nothing special in the composer itself")
    func arrowsInComposer() {
        for input in [KeyInput.leftArrow, .rightArrow, .upArrow, .downArrow, .backspace] {
            #expect(KeyAction.resolve(input, modifiers: []) == .passThrough)
        }
    }
}

@Suite("Thumbnail navigation")
struct ThumbnailNavigatorTests {
    private let a = URL(fileURLWithPath: "/tmp/snap-a.png")
    private let b = URL(fileURLWithPath: "/tmp/snap-b.png")
    private let c = URL(fileURLWithPath: "/tmp/snap-c.png")
    private var all: [URL] { [a, b, c] }

    private func step(
        _ key: ThumbnailKey, selected: URL? = nil, previewing: URL? = nil,
        attachments: [URL]? = nil, caretOnFirstLine: Bool = true
    ) -> ThumbnailNavigator.Step {
        ThumbnailNavigator.handle(
            key, focus: ThumbnailFocus(selected: selected, previewing: previewing),
            attachments: attachments ?? all, caretOnFirstLine: caretOnFirstLine
        )
    }

    @Test("Up on the first line selects the last screenshot")
    func upEnters() {
        let result = step(.up)
        #expect(result.consumed)
        #expect(result.focus == ThumbnailFocus(selected: c, previewing: nil))
    }

    @Test("Up below the first line, or with no screenshots, stays in the text")
    func upStaysInText() {
        #expect(step(.up, caretOnFirstLine: false).consumed == false)
        #expect(step(.up, attachments: []).consumed == false)
    }

    @Test("Without a selection, Space, Backspace and arrows are typing")
    func textModeKeys() {
        for key in [ThumbnailKey.space, .backspace, .left, .right, .down, .escape] {
            #expect(step(key).consumed == false)
        }
    }

    @Test("Left and right move the selection, wrapping around")
    func moving() {
        #expect(step(.right, selected: a).focus.selected == b)
        #expect(step(.right, selected: c).focus.selected == a)
        #expect(step(.left, selected: a).focus.selected == c)
    }

    @Test("An open preview follows the selection")
    func previewFollows() {
        let result = step(.right, selected: a, previewing: a)
        #expect(result.focus == ThumbnailFocus(selected: b, previewing: b))
    }

    @Test("Space opens the selected screenshot and Space again closes it")
    func spaceToggles() {
        #expect(step(.space, selected: b).focus == ThumbnailFocus(selected: b, previewing: b))
        #expect(step(.space, selected: b, previewing: b).focus == ThumbnailFocus(selected: b, previewing: nil))
    }

    @Test("Backspace removes the selected screenshot and selects its neighbour")
    func backspaceRemoves() {
        let middle = step(.backspace, selected: b)
        #expect(middle.remove == b)
        #expect(middle.focus.selected == c)
        let last = step(.backspace, selected: c)
        #expect(last.focus.selected == b)
    }

    @Test("Backspace keeps an open preview on the new selection")
    func backspaceWithPreview() {
        let result = step(.backspace, selected: a, previewing: a)
        #expect(result.focus == ThumbnailFocus(selected: b, previewing: b))
    }

    @Test("Removing the only screenshot goes back to the text")
    func backspaceLast() {
        let result = step(.backspace, selected: a, previewing: a, attachments: [a])
        #expect(result.remove == a)
        #expect(result.focus == ThumbnailFocus(selected: nil, previewing: nil))
    }

    @Test("Down goes back to the text and closes the preview")
    func downExits() {
        #expect(step(.down, selected: a, previewing: a).focus == ThumbnailFocus(selected: nil, previewing: nil))
    }

    @Test("Escape closes the preview first, then leaves the thumbnails")
    func escape() {
        #expect(step(.escape, selected: a, previewing: a).focus == ThumbnailFocus(selected: a, previewing: nil))
        #expect(step(.escape, selected: a).focus == ThumbnailFocus(selected: nil, previewing: nil))
    }

    @Test("A selection that is no longer attached is dropped")
    func staleSelection() {
        let gone = URL(fileURLWithPath: "/tmp/gone.png")
        let result = step(.right, selected: gone)
        #expect(result.focus == ThumbnailFocus(selected: nil, previewing: nil))
    }
}
