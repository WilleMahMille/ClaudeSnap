import AppKit
import SwiftUI

/// Mostly neutral greys; orange only marks what is active or the main action.
enum Theme {
    static let accentNS = NSColor(srgbRed: 0.949, green: 0.420, blue: 0.114, alpha: 1) // #F26B1D
    static let accent = Color(nsColor: accentNS)

    static let barCornerRadius: CGFloat = 16
    /// Fixed mid-grey tint, so the glass keeps the colour it opened with
    /// instead of drifting with whatever is behind it.
    static let glassTint = Color(white: 75.0 / 255).opacity(0.4) // rgba(75,75,75,0.4)
    /// The folder drop-down: the same glass, a little lighter than the bar.
    static let menuGlassTint = Color(white: 95.0 / 255).opacity(0.55)
    /// The drop-down's gliding highlight.
    static let menuPill = Color.white.opacity(0.13)
    /// Only used where Liquid Glass is unavailable (before macOS 26).
    static let fallbackBorder = Color.white.opacity(0.1)
    /// The faint line between the bar's text controls.
    static let divider = Color.white.opacity(0.14)
    static let text = Color(white: 0.92)
    static let textNS = NSColor(white: 0.92, alpha: 1)
    static let secondary = Color(white: 0.6)
    /// The folder name in the folder selector: a choice, so quieter than text.
    static let folderText = Color(white: 0.7)
    /// The folder name under the mouse: lit up a little.
    static let folderTextHover = Color(white: 0.85)
    static let tertiary = Color(white: 0.45)
    /// Text under the mouse on a plain text button, such as Clear.
    static let textButtonHover = Color(white: 0xD0 / 255.0)
    /// Muted orange for the send button's glass, not the full accent.
    static let sendTint = accent.opacity(0.45)
    static let sendHoverTint = accent.opacity(0.6)
    /// The send button with nothing to send: a quiet grey.
    static let sendIdleTint = Color.white.opacity(0.1)
    static let sendIdleText = Color(white: 0xA3 / 255.0)
    /// A chip that is off, and the same chip under the mouse.
    static let chipFill = Color.white.opacity(0.07)
    static let chipHoverFill = Color.white.opacity(0.11)
    /// A chip that is on: closer to Send's orange, but still lighter.
    static let chipOnFill = accent.opacity(0.34)
    static let chipOnBorder = accent.opacity(0.62)
    /// The dark gap between a selected thumbnail and its orange ring.
    static let ringGap = Color(white: 40.0 / 255).opacity(0.85)
    static let error = Color(red: 1.0, green: 0.45, blue: 0.4)
}

/// The bar's surface: Liquid Glass on macOS 26, a material before that.
///
/// The glass is its own empty layer behind the content. Content placed
/// inside a glass effect gets adaptive vibrancy, so text would change colour
/// with whatever is behind the bar; on top of the glass it stays fixed.
struct GlassBarBackground: ViewModifier {
    var tint: Color = Theme.glassTint
    var cornerRadius: CGFloat = Theme.barCornerRadius

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            content.background {
                shape.fill(.clear).glassEffect(.regular.tint(tint), in: shape)
            }
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Theme.fallbackBorder))
        }
    }
}
