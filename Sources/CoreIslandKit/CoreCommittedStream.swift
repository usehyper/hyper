import Foundation

/// Reconciles the incremental assistant stream with Core's committed response.
/// The committed response can arrive just before the terminal token frame, so
/// the native speech queue must append only the unseen suffix rather than cut
/// the response short or restart it from the beginning.
public enum CoreCommittedStream {
    public static func unseenSuffix(streamed: String, committed: String) -> String? {
        guard !streamed.isEmpty else { return committed }
        guard committed.hasPrefix(streamed) else {
            return normalized(streamed) == normalized(committed) ? "" : nil
        }
        return String(committed.dropFirst(streamed.count))
    }

    private static func normalized(_ value: String) -> String {
        value
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
