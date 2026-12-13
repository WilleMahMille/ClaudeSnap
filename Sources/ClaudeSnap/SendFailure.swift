import Foundation

/// Turns a send error into text for the composer's error line.
enum SendFailure {
    /// ClaudeSnap's own errors already describe themselves in plain words;
    /// system errors (files, processes) read better localized.
    static func message(for error: Error) -> String {
        let nsError = error as NSError
        let systemDomains = [NSCocoaErrorDomain, NSPOSIXErrorDomain, NSOSStatusErrorDomain, NSURLErrorDomain]
        if systemDomains.contains(nsError.domain) { return nsError.localizedDescription }
        return String(describing: error)
    }
}
