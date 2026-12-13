import Foundation

/// Keys that can act on the screenshot thumbnails.
public enum ThumbnailKey: Sendable, Equatable {
    case up, down, left, right, space, backspace, escape

    /// Nil for any other key, and for any key with a modifier held.
    public static func resolve(_ input: KeyInput, modifiers: KeyModifiers) -> ThumbnailKey? {
        guard modifiers.isEmpty else { return nil }
        switch input {
        case .upArrow: return .up
        case .downArrow: return .down
        case .leftArrow: return .left
        case .rightArrow: return .right
        case .character(" "): return .space
        case .backspace: return .backspace
        case .escape: return .escape
        case .returnKey, .character: return nil
        }
    }
}

/// Which thumbnail the keyboard is on, and which screenshot is open large.
public struct ThumbnailFocus: Sendable, Equatable {
    /// Nil while the keyboard is in the text field.
    public let selected: URL?
    public let previewing: URL?

    public init(selected: URL?, previewing: URL?) {
        self.selected = selected
        self.previewing = previewing
    }

    public static let text = ThumbnailFocus(selected: nil, previewing: nil)
}

/// Moving between the text and the thumbnails with the keyboard, like Quick
/// Look: ↑ on the first line selects a thumbnail, ←/→ move, Space opens and
/// closes the preview, Backspace removes, ↓ or Escape go back to the text.
public enum ThumbnailNavigator {
    public struct Step: Sendable, Equatable {
        public let focus: ThumbnailFocus
        /// A screenshot to drop from the composer.
        public let remove: URL?
        /// False lets the key reach the text field.
        public let consumed: Bool
    }

    public static func handle(
        _ key: ThumbnailKey, focus: ThumbnailFocus, attachments: [URL], caretOnFirstLine: Bool
    ) -> Step {
        guard let selected = focus.selected else {
            return inText(key, focus: focus, attachments: attachments, caretOnFirstLine: caretOnFirstLine)
        }
        guard let index = attachments.firstIndex(of: selected) else {
            return Step(focus: .text, remove: nil, consumed: false)
        }
        let previewOpen = focus.previewing != nil
        switch key {
        case .left, .right:
            let next = attachments[wrapped(index + (key == .right ? 1 : -1), count: attachments.count)]
            return consumed(ThumbnailFocus(selected: next, previewing: previewOpen ? next : nil))
        case .space:
            return consumed(ThumbnailFocus(selected: selected, previewing: previewOpen ? nil : selected))
        case .backspace:
            let remaining = attachments.filter { $0 != selected }
            let next = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)]
            let focus = ThumbnailFocus(selected: next, previewing: previewOpen ? next : nil)
            return Step(focus: focus, remove: selected, consumed: true)
        case .escape:
            return consumed(previewOpen ? ThumbnailFocus(selected: selected, previewing: nil) : .text)
        case .down:
            return consumed(.text)
        case .up:
            return consumed(focus)
        }
    }

    private static func inText(
        _ key: ThumbnailKey, focus: ThumbnailFocus, attachments: [URL], caretOnFirstLine: Bool
    ) -> Step {
        guard key == .up, caretOnFirstLine, let last = attachments.last else {
            return Step(focus: focus, remove: nil, consumed: false)
        }
        let start = focus.previewing.flatMap { attachments.contains($0) ? $0 : nil } ?? last
        return consumed(ThumbnailFocus(selected: start, previewing: focus.previewing))
    }

    private static func consumed(_ focus: ThumbnailFocus) -> Step {
        Step(focus: focus, remove: nil, consumed: true)
    }

    private static func wrapped(_ index: Int, count: Int) -> Int {
        (index % count + count) % count
    }
}
