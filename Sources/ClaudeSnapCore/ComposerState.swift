import Foundation

/// Everything the composer shows. Every update returns a new value.
public struct ComposerState: Sendable, Equatable {
    public let text: String
    public let attachments: [URL]
    public let useWorktree: Bool
    /// Ask Claude to open a pull request when done. Independent of worktree.
    public let createPR: Bool
    public let environmentIndex: Int
    public let environmentCount: Int

    public init(
        environmentCount: Int,
        environmentIndex: Int = 0,
        useWorktree: Bool = false,
        createPR: Bool = false,
        text: String = "",
        attachments: [URL] = []
    ) {
        let count = max(0, environmentCount)
        self.environmentCount = count
        self.environmentIndex = (0..<count).contains(environmentIndex) ? environmentIndex : 0
        self.useWorktree = useWorktree
        self.createPR = createPR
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

    public func removingAttachment(_ url: URL) -> ComposerState {
        guard attachments.contains(url) else { return self }
        return copy(attachments: attachments.filter { $0 != url })
    }

    /// The screenshot `step` places away from `url`, wrapping around the
    /// ends. Nil when `url` is not attached.
    public func attachment(after url: URL, step: Int) -> URL? {
        guard let index = attachments.firstIndex(of: url) else { return nil }
        let count = attachments.count
        return attachments[((index + step) % count + count) % count]
    }

    /// Empty text and no screenshots; environment and worktree stay.
    public func clearingContext() -> ComposerState {
        copy(text: "", attachments: [])
    }

    public func togglingWorktree() -> ComposerState {
        copy(useWorktree: !useWorktree)
    }

    public func togglingCreatePR() -> ComposerState {
        copy(createPR: !createPR)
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
        createPR: Bool? = nil,
        text: String? = nil,
        attachments: [URL]? = nil
    ) -> ComposerState {
        ComposerState(
            environmentCount: environmentCount,
            environmentIndex: environmentIndex ?? self.environmentIndex,
            useWorktree: useWorktree ?? self.useWorktree,
            createPR: createPR ?? self.createPR,
            text: text ?? self.text,
            attachments: attachments ?? self.attachments
        )
    }
}
