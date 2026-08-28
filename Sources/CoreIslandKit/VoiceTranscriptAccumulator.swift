import Foundation

/// Preserves one user utterance while the underlying speech recognizer is
/// periodically replaced. Recognition-task rollover is an implementation
/// detail; callers continue to see one transcript and must commit it once.
public struct VoiceTranscriptAccumulator: Equatable, Sendable {
    private var committedSegments: [String] = []
    private var currentSegment = ""

    public init() {}

    public mutating func update(_ transcript: String) -> String {
        currentSegment = Self.normalized(transcript)
        return combinedTranscript
    }

    /// Seals the latest partial result before a fresh recognizer task starts.
    /// This never means that the user turn is complete.
    public mutating func rollover() -> String {
        if !currentSegment.isEmpty,
           committedSegments.last != currentSegment {
            committedSegments.append(currentSegment)
        }
        currentSegment = ""
        return combinedTranscript
    }

    public mutating func reset() {
        committedSegments.removeAll(keepingCapacity: false)
        currentSegment = ""
    }

    public var combinedTranscript: String {
        (committedSegments + (currentSegment.isEmpty ? [] : [currentSegment]))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalized(_ transcript: String) -> String {
        transcript
            .split(whereSeparator: \Character.isWhitespace)
            .joined(separator: " ")
    }
}
