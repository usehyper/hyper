import Foundation

public enum CoreInputCommit {
    /// Mirrors Apple's current recognition hypothesis into the one visible
    /// composer. Recognition remains authoritative until the turn commits;
    /// typed and voice input do not get separate UI buffers.
    public static func projectVoiceTranscript(
        _ transcript: String,
        into composer: inout String
    ) {
        composer = transcript
    }

    /// Apple's recognizer may close an internal recognition task while the
    /// user is still speaking. A provider-level `isFinal` is therefore not a
    /// user-turn boundary until native capture has been explicitly finished
    /// by the local endpoint detector or the user.
    public static func shouldCommitRecognitionFinal(
        isFinal: Bool,
        captureActive: Bool
    ) -> Bool {
        isFinal && !captureActive
    }

    /// Returns one normalized committed turn and clears the source buffer.
    /// Empty input remains available for editing rather than becoming a turn.
    public static func consume(_ buffer: inout String) -> String? {
        let committed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !committed.isEmpty else { return nil }
        buffer = ""
        return committed
    }

    /// Commits one recognized utterance and clears both recognition state and
    /// the visible composer in the same synchronous boundary. This avoids a
    /// transient re-copy of dictated text into a field that has already sent.
    public static func consumeVoice(
        transcript: inout String,
        composer: inout String
    ) -> String? {
        guard let committed = consume(&transcript) else { return nil }
        composer = ""
        return committed
    }
}
