import ClaudeSnapCore
import SwiftUI

/// Draws the folder drop-down over the whole composer window while it is
/// open, plus a clear layer under it that closes it on a click elsewhere in
/// the bar. (Clicks outside the window are handled by SnapSession.)
struct FolderDropdownLayer: View {
    @ObservedObject var model: ComposerModel

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if model.folderMenu != nil {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { model.closeFolderMenu() }
            }
            if let menu = model.folderMenu {
                FolderDropdown(
                    environments: model.environments,
                    menu: menu,
                    onHighlight: { model.highlightFolder($0) },
                    onPick: { model.pickFolder($0) }
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ComposerView.rootSpace)) } action: {
                    model.reportFolderMenuFrame($0)
                }
                // The bottom row lands exactly on the selector's text.
                .offset(
                    x: model.selectorFrame.minX - FolderDropdown.inset.width,
                    y: -(ComposerPanel.height - model.selectorFrame.maxY - FolderDropdown.inset.height)
                )
                .transition(.scale(scale: 0.88, anchor: .bottomLeading).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .animation(.spring(duration: 0.24, bounce: 0.2), value: model.folderMenu != nil)
    }
}

/// The "gliding pill" folder menu: Liquid Glass that grows upward out of the
/// folder selector. The current folder is the bottom row, right where the
/// selector was, and the others stack above it, so you pick upward. On open
/// the rows rise in one after another; the highlight is one pill that glides
/// between rows on a spring.
struct FolderDropdown: View {
    private static let padding: CGFloat = 4
    private static let rowHeight: CGFloat = 26
    /// From the pill's edge to a row's text.
    private static let rowTextPadding: CGFloat = 11
    private static let cornerRadius: CGFloat = 16
    private static let minWidth: CGFloat = 170
    /// The selector's own leading padding before its text.
    private static let selectorTextInset: CGFloat = 4
    /// How far the menu reaches past the selector's leading and bottom
    /// edges, so the bottom row's text lands exactly on the selector's.
    static let inset = CGSize(
        width: padding + rowTextPadding - selectorTextInset,
        height: padding + rowHeight / 2 - OptionChips.height / 2
    )

    let environments: [SnapEnvironment]
    let menu: FolderMenuState
    let onHighlight: (Int) -> Void
    let onPick: (Int) -> Void

    @State private var appeared = false

    /// Top to bottom on screen.
    private var displayed: [Int] { menu.rows.reversed() }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(displayed, id: \.self) { index in
                row(index)
            }
        }
        .background(alignment: .top) { pill }
        .padding(Self.padding)
        .frame(minWidth: Self.minWidth, alignment: .leading)
        .fixedSize()
        .modifier(GlassBarBackground(tint: Theme.menuGlassTint, cornerRadius: Self.cornerRadius))
        .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
        .environment(\.colorScheme, .dark)
        .onAppear { appeared = true }
    }

    /// The one highlight, moved to whichever row is highlighted.
    private var pill: some View {
        let position = displayed.firstIndex(of: menu.highlighted) ?? 0
        return Capsule()
            .fill(Theme.menuPill)
            .overlay(alignment: .top) {
                // A faint light edge along the top, like the glass.
                Capsule().strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.2), .clear], startPoint: .top, endPoint: .center),
                    lineWidth: 0.5
                )
            }
            .frame(height: Self.rowHeight)
            .offset(y: CGFloat(position) * Self.rowHeight)
            .animation(appeared ? .spring(duration: 0.36, bounce: 0.3) : nil, value: position)
    }

    private func row(_ index: Int) -> some View {
        let isHighlighted = index == menu.highlighted
        // Rows rise in from the current folder upward.
        let order = menu.rows.firstIndex(of: index) ?? 0
        return Text(environments.indices.contains(index) ? environments[index].name : "")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isHighlighted ? Theme.text : Theme.folderText)
            .lineLimit(1)
            .padding(.horizontal, Self.rowTextPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: Self.rowHeight)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: isHighlighted)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 7)
            .animation(.smooth(duration: 0.3).delay(Double(order) * 0.026), value: appeared)
            .onHover { if $0 { onHighlight(index) } }
            .onTapGesture { onPick(index) }
            .help(environments.indices.contains(index) ? environments[index].location : "")
    }
}
