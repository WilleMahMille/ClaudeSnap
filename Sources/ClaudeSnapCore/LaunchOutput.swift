import Foundation

/// Turns what the launch shell printed into a short, readable error.
///
/// An interactive login shell can print noise while it starts (prompt
/// themes, plugin warnings). The launch script echoes `marker` once start-up
/// is done, so only what follows it is ours.
public enum LaunchOutput {
    public static let marker = "__CLAUDESNAP_OUTPUT__"

    public static func relevant(_ output: String, maxLines: Int) -> String {
        let afterMarker = output.range(of: marker, options: .backwards).map { String(output[$0.upperBound...]) } ?? output
        return stripANSI(afterMarker)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .suffix(maxLines)
            .joined(separator: "\n")
    }

    /// Removes terminal colour and cursor escape sequences.
    static func stripANSI(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{1b}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
    }
}
