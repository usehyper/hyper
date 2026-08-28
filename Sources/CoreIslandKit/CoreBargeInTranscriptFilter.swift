import Foundation

/// Prevents Core's own loudspeaker output from being mistaken for a user
/// interruption while duplex recognition is active. Acoustic echo
/// cancellation remains the primary fence; this semantic check is the final
/// guard before a transcript is allowed to cancel a live turn.
public enum CoreBargeInTranscriptFilter {
    public static func shouldAccept(transcript: String, spokenOutput: String) -> Bool {
        let heard = tokens(in: transcript)
        guard !heard.isEmpty else { return false }
        if isDirectInterruption(heard) { return true }
        guard heard.count >= 3 else { return false }

        let spoken = Set(tokens(in: spokenOutput))
        guard !spoken.isEmpty else { return true }

        let matching = heard.reduce(into: 0) { count, token in
            if spoken.contains(token) { count += 1 }
        }
        return Double(matching) / Double(heard.count) < 0.78
    }

    private static func isDirectInterruption(_ tokens: [String]) -> Bool {
        let phrase = tokens.joined(separator: " ")
        return [
            "stop", "wait", "hold on", "cancel", "pause", "no", "core stop",
        ].contains(phrase)
    }

    private static func tokens(in value: String) -> [String] {
        value
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
    }
}
