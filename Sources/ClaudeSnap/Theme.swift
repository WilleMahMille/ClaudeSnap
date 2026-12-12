import AppKit
import SwiftUI

/// Mostly neutral greys; orange only marks what is active or the main action.
enum Theme {
    static let accentNS = NSColor(srgbRed: 1.0, green: 0.553, blue: 0.102, alpha: 1) // #FF8D1A
    static let accent = Color(nsColor: accentNS)

    static let panel = Color(white: 0.125).opacity(0.97)
    static let panelBorder = Color.white.opacity(0.08)
    static let pill = Color.white.opacity(0.07)
    static let pillActive = accent.opacity(0.16)
    static let text = Color(white: 0.88)
    static let textNS = NSColor(white: 0.88, alpha: 1)
    static let secondary = Color(white: 0.55)
    static let tertiary = Color(white: 0.38)
    static let sendDisabled = Color.white.opacity(0.12)
    static let error = Color(red: 1.0, green: 0.45, blue: 0.4)
}
