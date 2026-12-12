import AppKit
import SwiftUI

/// Mostly neutral greys; orange only marks what is active or the main action.
enum Theme {
    static let accentNS = NSColor(srgbRed: 1.0, green: 0.553, blue: 0.102, alpha: 1) // #FF8D1A
    static let accent = Color(nsColor: accentNS)

    static let barCornerRadius: CGFloat = 22
    /// Fixed dark tint, so the glass keeps the colour it opened with instead
    /// of drifting with whatever is behind it.
    static let glassTint = Color(white: 0.1).opacity(0.6)
    /// Only used where Liquid Glass is unavailable (before macOS 26).
    static let fallbackBorder = Color.white.opacity(0.1)
    /// The faint line between the bar's text controls.
    static let divider = Color.white.opacity(0.14)
    static let text = Color(white: 0.92)
    static let textNS = NSColor(white: 0.92, alpha: 1)
    static let secondary = Color(white: 0.6)
    static let tertiary = Color(white: 0.45)
    /// Under the glass when no snapshot could be taken.
    static let backdropFallback = Color(white: 0.14)
    /// Muted orange for the send button's glass, not the full accent.
    static let sendTint = accent.opacity(0.45)
    static let error = Color(red: 1.0, green: 0.45, blue: 0.4)
}

/// The bar's surface: Liquid Glass on macOS 26, a material before that.
struct GlassBarBackground: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.barCornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(Theme.glassTint), in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Theme.fallbackBorder))
        }
    }
}
