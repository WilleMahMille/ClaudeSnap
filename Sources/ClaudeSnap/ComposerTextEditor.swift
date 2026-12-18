import AppKit
import Carbon.HIToolbox
import ClaudeSnapCore
import SwiftUI

/// NSTextView that routes Return, Cmd+Return, Cmd+T, Cmd+E and Escape through
/// KeyAction instead of the default text handling. Arrows, Space and
/// Backspace go to the thumbnails first (see ThumbnailNavigator).
final class ComposerTextView: NSTextView {
    var onKeyAction: (KeyAction) -> Bool = { _ in false }
    /// Keys for the folder drop-down while it is open; see ComposerModel.
    var onMenuKey: (KeyInput, KeyModifiers) -> Bool = { _, _ in false }
    /// A thumbnail key (nil for any other key or a click in the text), and
    /// whether the caret is on the first line. Returns whether it was used.
    var onThumbnailKey: (ThumbnailKey?, Bool) -> Bool = { _, _ in false }
    /// Called when the width changes, since that re-wraps the text.
    var onWidthChange: () -> Void = {}

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { onWidthChange() }
    }

    override func mouseDown(with event: NSEvent) {
        _ = onThumbnailKey(nil, false)
        super.mouseDown(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        if !handle(event) { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        return handle(event) || handleEditingShortcut(event) || super.performKeyEquivalent(with: event)
    }

    /// ClaudeSnap never becomes the active app, so the main menu's Edit
    /// shortcuts may not fire; handle the common ones here.
    private func handleEditingShortcut(_ event: NSEvent) -> Bool {
        let modifiers = Self.modifiers(of: event)
        guard modifiers == [.command] || modifiers == [.command, .shift],
              let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch (key, modifiers.contains(.shift)) {
        case ("c", false): copy(nil)
        case ("x", false): cut(nil)
        case ("v", false): pasteAsPlainText(nil)
        case ("a", false): selectAll(nil)
        case ("z", false): undoManager?.undo()
        case ("z", true): undoManager?.redo()
        default: return false
        }
        return true
    }

    private func handle(_ event: NSEvent) -> Bool {
        // Let input methods (e.g. Japanese) confirm their text with Return.
        guard !hasMarkedText(), let input = Self.keyInput(for: event) else { return false }
        let modifiers = Self.modifiers(of: event)
        if onMenuKey(input, modifiers) { return true }
        if onThumbnailKey(ThumbnailKey.resolve(input, modifiers: modifiers), isCaretOnFirstLine) {
            return true
        }
        let action = KeyAction.resolve(input, modifiers: modifiers)
        // With text selected, ⌘C keeps meaning copy.
        if action == .clearContext, selectedRange().length > 0 { return false }
        if action == .insertNewline {
            insertNewlineIgnoringFieldEditor(nil)
            return true
        }
        return onKeyAction(action)
    }

    /// True when the caret sits on the first visual line (wrapping counts).
    private var isCaretOnFirstLine: Bool {
        let location = selectedRange().location
        guard location > 0, let layout = layoutManager else { return true }
        let text = string as NSString
        // At the very end after a newline, the caret is on a new, later line.
        if location >= text.length, text.character(at: text.length - 1) == 10 { return false }
        let glyph = layout.glyphIndexForCharacter(at: min(location, text.length - 1))
        let firstLine = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let caretLine = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return caretLine.minY <= firstLine.minY
    }

    static func keyInput(for event: NSEvent) -> KeyInput? {
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            return .returnKey
        case kVK_Escape:
            return .escape
        case kVK_LeftArrow:
            return .leftArrow
        case kVK_RightArrow:
            return .rightArrow
        case kVK_UpArrow:
            return .upArrow
        case kVK_DownArrow:
            return .downArrow
        case kVK_Delete:
            return .backspace
        default:
            guard let characters = event.charactersIgnoringModifiers, !characters.isEmpty else { return nil }
            return .character(characters)
        }
    }

    static func modifiers(of event: NSEvent) -> KeyModifiers {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var result: KeyModifiers = []
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.control) { result.insert(.control) }
        return result
    }
}

/// SwiftUI wrapper that grows with its content up to a maximum height.
struct ComposerTextEditor: NSViewRepresentable {
    let text: String
    @Binding var contentHeight: CGFloat
    let onTextChange: (String) -> Void
    let onKeyAction: (KeyAction) -> Bool
    var onThumbnailKey: (ThumbnailKey?, Bool) -> Bool = { _, _ in false }
    var onMenuKey: (KeyInput, KeyModifiers) -> Bool = { _, _ in false }

    static let font = NSFont.systemFont(ofSize: 15)
    static let inset = NSSize(width: 0, height: 2)

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    /// The height `text` needs at `width`, measured the same way the field
    /// measures itself. Lets the bar open at the draft's full height.
    static func fittingHeight(of text: String, width: CGFloat) -> CGFloat {
        let storage = NSTextStorage(string: text, attributes: [.font: font])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width - inset.width * 2, height: .greatestFiniteMagnitude))
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return height(of: layout.usedRect(for: container))
    }

    static func height(of usedRect: NSRect) -> CGFloat {
        ceil(usedRect.height + inset.height * 2)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        // A zero-sized text view would wrap after every character: size it to
        // the scroll view and let it grow vertically.
        let contentSize = scrollView.contentSize
        let textView = ComposerTextView(frame: NSRect(origin: .zero, size: contentSize))
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.containerSize = NSSize(width: contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = Self.font
        textView.textColor = Theme.textNS
        textView.insertionPointColor = Theme.accentNS
        textView.selectedTextAttributes = [.backgroundColor: Theme.accentNS.withAlphaComponent(0.3)]
        textView.textContainerInset = Self.inset
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.delegate = context.coordinator
        textView.onKeyAction = onKeyAction
        textView.onThumbnailKey = onThumbnailKey
        textView.onMenuKey = onMenuKey
        // Re-measure once the field has its real width: before that it is
        // 0 wide and outside the window, and its measurement is meaningless.
        textView.onWidthChange = { [weak coordinator = context.coordinator, weak textView] in
            guard let coordinator, let textView else { return }
            coordinator.measure(textView)
        }
        textView.string = text
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? ComposerTextView else { return }
        textView.onKeyAction = onKeyAction
        textView.onThumbnailKey = onThumbnailKey
        textView.onMenuKey = onMenuKey
        if textView.string != text { textView.string = text }
        context.coordinator.measure(textView)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextEditor

        init(parent: ComposerTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.onTextChange(textView.string)
            measure(textView)
        }

        func measure(_ textView: NSTextView) {
            guard textView.frame.width > 0, let container = textView.textContainer,
                  let layout = textView.layoutManager else { return }
            layout.ensureLayout(for: container)
            let height = ComposerTextEditor.height(of: layout.usedRect(for: container))
            Log.timing.debug("editor measure: width \(textView.frame.width, privacy: .public) height \(height, privacy: .public) was \(self.parent.contentHeight, privacy: .public)")
            if abs(height - parent.contentHeight) > 0.5 {
                // Defer: SwiftUI state must not change during a view update.
                Task { @MainActor in self.parent.contentHeight = height }
            }
        }
    }
}
