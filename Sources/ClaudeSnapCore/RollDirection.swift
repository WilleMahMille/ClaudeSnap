/// Which way the folder name rolls when the environment changes: the list
/// reads top to bottom, so moving down it rolls the text up (the new name
/// comes in from below), and moving up rolls it down. Wrapping around is
/// shown as one step back the other way, like jumping back to the start.
public enum RollDirection: Sendable, Equatable {
    /// The new text enters from below.
    case up
    /// The new text enters from above.
    case down

    public enum Intent: Sendable {
        case next, previous, pick
    }

    public static func forChange(from old: Int, to new: Int, intent: Intent) -> RollDirection {
        switch intent {
        case .next: return new >= old ? .up : .down
        case .previous: return new <= old ? .down : .up
        case .pick: return new >= old ? .up : .down
        }
    }
}
