import Foundation

/// Everything the composer shows. Every update returns a new value.
public struct ComposerState: Sendable, Equatable {
    public let text: String
    public let attachments: [URL]
    public let useWorktree: Bool
    public let environmentIndex: Int
    public let environmentCount: Int

    public init(
        environmentCount: Int,
        environmentIndex: Int = 0,
        useWorktree: Bool = false,
        text: String = "",
        attachments: [URL] = []
    ) {
        let count = max(0, environmentCount)
        self.environmentCount = count
        self.environmentIndex = (0..<count).contains(environmentIndex) ? environmentIndex : 0
        self.useWorktree = useWorktree
        self.text = text
        self.attachments = attachments
    }

    public var canSend: Bool {
        guard environmentCount > 0 else { return false }
        let hasText = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasText || !attachments.isEmpty
    }

    public func withText(_ newText: String) -> ComposerState {
        copy(text: newText)
    }

    public func addingAttachment(_ url: URL) -> ComposerState {
        copy(attachments: attachments + [url])
    }

    public func removingAttachment(at index: Int) -> ComposerState {
        guard attachments.indices.contains(index) else { return self }
        return copy(attachments: attachments.enumerated().filter { $0.offset != index }.map(\.element))
    }

    /// Empty text and no screenshots; environment and worktree stay.
    public func clearingContext() -> ComposerState {
        copy(text: "", attachments: [])
    }

    public func togglingWorktree() -> ComposerState {
        copy(useWorktree: !useWorktree)
    }

    public func selectingEnvironment(at index: Int) -> ComposerState {
        guard (0..<environmentCount).contains(index) else { return self }
        return copy(environmentIndex: index)
    }

    public func selectingNextEnvironment() -> ComposerState {
        shiftingEnvironment(by: 1)
    }

    public func selectingPreviousEnvironment() -> ComposerState {
        shiftingEnvironment(by: -1)
    }

    private func shiftingEnvironment(by step: Int) -> ComposerState {
        guard environmentCount > 0 else { return self }
        let next = ((environmentIndex + step) % environmentCount + environmentCount) % environmentCount
        return copy(environmentIndex: next)
    }

    private func copy(
        environmentIndex: Int? = nil,
        useWorktree: Bool? = nil,
        text: String? = nil,
        attachments: [URL]? = nil
    ) -> ComposerState {
        ComposerState(
            environmentCount: environmentCount,
            environmentIndex: environmentIndex ?? self.environmentIndex,
            useWorktree: useWorktree ?? self.useWorktree,
            text: text ?? self.text,
            attachments: attachments ?? self.attachments
        )
    }
}
