/// A global hotkey parsed from a string like "cmd+shift+space", expressed in
/// Carbon virtual key codes and modifier masks (RegisterEventHotKey's inputs).
public struct HotkeySpec: Sendable, Equatable {
    public let keyCode: UInt32
    public let carbonModifiers: UInt32

    // Values of Carbon's cmdKey, shiftKey, optionKey and controlKey.
    public static let carbonCommand: UInt32 = 1 << 8
    public static let carbonShift: UInt32 = 1 << 9
    public static let carbonOption: UInt32 = 1 << 11
    public static let carbonControl: UInt32 = 1 << 12

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case empty
        case unknownToken(String)
        case missingModifier
        case missingKey
        case multipleKeys

        public var description: String {
            switch self {
            case .empty: return "Hotkey is empty."
            case .unknownToken(let token): return "Unknown key or modifier \"\(token)\"."
            case .missingModifier: return "Hotkey needs at least one modifier (cmd, shift, option, ctrl)."
            case .missingKey: return "Hotkey needs a key, e.g. \"space\"."
            case .multipleKeys: return "Hotkey can only have one non-modifier key."
            }
        }
    }

    public static func parse(_ spec: String) throws -> HotkeySpec {
        let tokens = spec.lowercased()
            .split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard !(tokens.count == 1 && tokens[0].isEmpty) else { throw ParseError.empty }

        var modifiers: UInt32 = 0
        var key: UInt32?
        for token in tokens {
            if let modifier = modifierTokens[token] {
                modifiers |= modifier
            } else if let code = keyCodes[token] {
                guard key == nil else { throw ParseError.multipleKeys }
                key = code
            } else if token.isEmpty {
                throw ParseError.missingKey
            } else {
                throw ParseError.unknownToken(token)
            }
        }
        guard let key else { throw ParseError.missingKey }
        guard modifiers != 0 else { throw ParseError.missingModifier }
        return HotkeySpec(keyCode: key, carbonModifiers: modifiers)
    }

    private static let modifierTokens: [String: UInt32] = [
        "cmd": carbonCommand, "command": carbonCommand, "⌘": carbonCommand,
        "shift": carbonShift, "⇧": carbonShift,
        "opt": carbonOption, "option": carbonOption, "alt": carbonOption, "⌥": carbonOption,
        "ctrl": carbonControl, "control": carbonControl, "⌃": carbonControl,
    ]

    // ANSI virtual key codes (kVK_*), which are layout-independent positions.
    private static let keyCodes: [String: UInt32] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29,
        "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
        "return": 36, "enter": 36, "tab": 48, "space": 49, "escape": 53, "esc": 53,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
        "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]
}
