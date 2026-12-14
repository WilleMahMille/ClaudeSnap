import AppKit
import ClaudeSnapCore
import SwiftUI

enum BarMotion {
    /// Widths, merges and text rolls in the bar's controls.
    static let spring = Animation.smooth(duration: 0.35)
}

/// Where the session starts: just the folder name and a pop-up chevron,
/// straight on the glass. It is a choice, not a setting, so it never lights
/// up. Clicking opens the folder drop-down out of it (FolderDropdown);
/// ⌘E / ⇧⌘E roll to the next or previous one while the width eases to fit.
struct FolderSelector: View {
    let environments: [SnapEnvironment]
    let index: Int
    let roll: RollDirection
    let menuOpen: Bool
    let onToggleMenu: () -> Void
    let onPlaced: (CGRect) -> Void

    @State private var hovering = false

    private var current: SnapEnvironment? {
        environments.indices.contains(index) ? environments[index] : nil
    }

    var body: some View {
        Button(action: onToggleMenu) {
            HStack(spacing: 4) {
                RollingText(text: current?.name ?? "No folder", key: current?.folder ?? "", roll: roll)
                    .foregroundStyle(hovering ? Theme.folderTextHover : Theme.folderText)
                // As tall as the text beside it.
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(hovering ? Theme.secondary : Theme.tertiary)
            }
            // Same type as the chips, and the same height, so all three
            // share one centre line.
            .font(.system(size: 12, weight: .medium))
            .padding(.leading, 4)
            .padding(.trailing, 2)
            .frame(height: OptionChips.height)
            // The drop-down's bottom row takes its place while open.
            .opacity(menuOpen ? 0 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Hover only brightens the text a little; nothing moves.
        .onHover { over in withAnimation(.easeOut(duration: 0.15)) { hovering = over } }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ComposerView.rootSpace)) } action: { onPlaced($0) }
        .help(current.map { "\($0.location)  (⌘E next, ⇧⌘E previous)" } ?? "")
        .animation(BarMotion.spring, value: index)
    }
}

/// Worktree and Create PR: two independent on/off chips with their
/// shortcut written out. Switching one only fades its colours; with both
/// on they slide together into one capsule.
struct OptionChips: View {
    static let height: CGFloat = 24
    private static let gap: CGFloat = 6
    private static let radius: CGFloat = height / 2

    let worktreeOn: Bool
    let worktreeSupported: Bool
    let createPROn: Bool
    let onToggleWorktree: () -> Void
    let onToggleCreatePR: () -> Void

    private var merged: Bool { worktreeOn && createPROn }

    var body: some View {
        // The layout never changes: merging slides Create PR over the gap
        // with an offset, which moves its text and capsule as one piece.
        // Changing the spacing instead let the text snap ahead of the
        // capsule when the chips were toggled quickly.
        HStack(spacing: Self.gap) {
            OptionChip(
                label: "Worktree", keys: "⌘T", isOn: worktreeOn,
                corners: (leading: Self.radius, trailing: merged ? 0 : Self.radius),
                help: worktreeSupported ? "Start in a new git worktree" : "Worktrees need a Claude Code environment",
                action: onToggleWorktree
            )
            .disabled(!worktreeSupported)
            .opacity(worktreeSupported ? 1 : 0.4)
            OptionChip(
                label: "Create PR", keys: "⌘P", isOn: createPROn,
                corners: (leading: merged ? 0 : Self.radius, trailing: Self.radius),
                showsSeam: merged,
                help: "Ask Claude to open a pull request when it's done",
                action: onToggleCreatePR
            )
            .offset(x: merged ? -Self.gap : 0)
        }
        .fixedSize()
        // One animation keyed on both switches; two stacked modifiers let
        // a split snap instead of animating.
        .animation(BarMotion.spring, value: [worktreeOn, createPROn])
    }
}

private struct OptionChip: View {
    let label: String
    let keys: String
    let isOn: Bool
    let corners: (leading: CGFloat, trailing: CGFloat)
    var showsSeam = false
    let help: String
    let action: () -> Void
    @State private var hovering = false

    private var fill: Color {
        if isOn { return Theme.chipOnFill }
        return hovering ? Theme.chipHoverFill : Theme.chipFill
    }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: corners.leading, bottomLeadingRadius: corners.leading,
            bottomTrailingRadius: corners.trailing, topTrailingRadius: corners.trailing,
            style: .continuous
        )
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                // Always shown; switching only fades the colours, nothing moves.
                Text(label)
                    .foregroundStyle(isOn ? Theme.text : Theme.secondary)
                Text(keys)
                    .foregroundStyle(isOn ? Theme.text.opacity(0.55) : Theme.tertiary)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: OptionChips.height)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(isOn ? Theme.chipOnBorder : Color.white.opacity(0.12), lineWidth: 0.5))
            // Where two merged chips meet: a faint light seam.
            .overlay(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(showsSeam ? 0.3 : 0)).frame(width: 0.5)
            }
            // One layer for text and capsule, so they always move together:
            // otherwise splitting the chips moved the text in one jump while
            // the capsule slid after it.
            .drawingGroup()
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { over in withAnimation(.easeOut(duration: 0.15)) { hovering = over } }
        .help("\(help) (\(keys))")
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// Text that rolls to a new value instead of swapping: the old value leaves
/// one way while the new one comes in from the other, and the width eases
/// between them. `key` decides when it rolls (a new folder, a switch).
struct RollingText<Key: Hashable>: View {
    let text: String
    let key: Key
    let roll: RollDirection

    var body: some View {
        ZStack {
            Text(text)
                .lineLimit(1)
                .fixedSize()
                .id(key)
                .transition(transition)
        }
        .clipped()
    }

    private var transition: AnyTransition {
        let enter: Edge = roll == .up ? .bottom : .top
        let leave: Edge = roll == .up ? .top : .bottom
        return .asymmetric(
            insertion: .move(edge: enter).combined(with: .opacity),
            removal: .move(edge: leave).combined(with: .opacity)
        )
    }
}
