/// Modifier keys, independent of AppKit so the binding rules are testable.
public struct KeyModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let shift = KeyModifiers(rawValue: 1 << 1)
    public static let option = KeyModifiers(rawValue: 1 << 2)
    public static let control = KeyModifiers(rawValue: 1 << 3)
}

public enum KeyInput: Sendable, Equatable {
    case returnKey
    case escape
    case leftArrow
    case rightArrow
    case upArrow
    case downArrow
    case backspace
    case character(String)
}

/// What a key press in the composer should do. Mirrors the Claude chat box:
/// Return sends, Cmd+Return adds a line, plus ClaudeSnap's own shortcuts.
public enum KeyAction: Sendable, Equatable {
    case send
    case insertNewline
    case toggleWorktree
    case toggleCreatePR
    case nextEnvironment
    case previousEnvironment
    /// Drop the text and screenshots (the text view copies instead when
    /// text is selected).
    case clearContext
    case cancel
    case passThrough

    public static func resolve(_ input: KeyInput, modifiers: KeyModifiers) -> KeyAction {
        switch input {
        case .escape:
            return .cancel
        case .returnKey:
            return modifiers.isEmpty ? .send : .insertNewline
        case .character(let raw):
            return resolveShortcut(raw.lowercased(), modifiers: modifiers)
        case .leftArrow, .rightArrow, .upArrow, .downArrow, .backspace:
            return .passThrough
        }
    }

    private static func resolveShortcut(_ key: String, modifiers: KeyModifiers) -> KeyAction {
        switch (key, modifiers) {
        case ("t", [.command]):
            return .toggleWorktree
        case ("p", [.command]):
            return .toggleCreatePR
        case ("e", [.command]):
            return .nextEnvironment
        case ("e", [.command, .shift]):
            return .previousEnvironment
        case ("c", [.command]):
            return .clearContext
        default:
            return .passThrough
        }
    }
}
