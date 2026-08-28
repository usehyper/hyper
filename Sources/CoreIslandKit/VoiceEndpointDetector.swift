import Foundation

/// Local, provider-independent end-of-turn detection. Audio energy determines
/// when speech stopped; transcript stability prevents committing while Apple's
/// recognizer is still revising the final words.
public struct VoiceEndpointDetector: Sendable {
    public struct Configuration: Sendable {
        public var silenceDuration: TimeInterval
        public var transcriptStabilityDuration: TimeInterval
        public var minimumSpeechDuration: TimeInterval
        public var thresholdMarginDB: Float

        public init(
            silenceDuration: TimeInterval = 1.15,
            transcriptStabilityDuration: TimeInterval = 0.45,
            minimumSpeechDuration: TimeInterval = 0.20,
            thresholdMarginDB: Float = 10
        ) {
            self.silenceDuration = silenceDuration
            self.transcriptStabilityDuration = transcriptStabilityDuration
            self.minimumSpeechDuration = minimumSpeechDuration
            self.thresholdMarginDB = thresholdMarginDB
        }
    }

    private let configuration: Configuration
    private var noiseFloorDB: Float = -60
    private var speechStartedAt: TimeInterval?
    private var lastSpeechAt: TimeInterval?
    private var lastTranscriptChangeAt: TimeInterval?
    private var lastTranscript = ""
    private var transcriptIsAvailable = false
    private var emitted = false
    public private(set) var lastEndpointSilenceDuration: TimeInterval?

    public init(configuration: Configuration = .init()) {
        self.configuration = configuration
    }

    public mutating func reset() {
        noiseFloorDB = -60
        speechStartedAt = nil
        lastSpeechAt = nil
        lastTranscriptChangeAt = nil
        lastTranscript = ""
        transcriptIsAvailable = false
        emitted = false
        lastEndpointSilenceDuration = nil
    }

    public mutating func noteTranscript(_ transcript: String, at timestamp: TimeInterval) {
        let normalized = transcript
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        transcriptIsAvailable = true
        guard normalized != lastTranscript else { return }
        lastTranscript = normalized
        lastTranscriptChangeAt = timestamp

        // A recognizer transcript is itself authoritative evidence that the
        // user spoke. Quiet microphones can produce valid words without ever
        // crossing the raw-energy threshold, which previously left hands-free
        // capture listening forever instead of committing the turn.
        if speechStartedAt == nil {
            speechStartedAt = timestamp - configuration.minimumSpeechDuration
        }
        lastSpeechAt = timestamp
    }

    public mutating func observe(powerDB: Float, at timestamp: TimeInterval) -> Bool {
        guard !emitted else { return false }

        let threshold = min(-30, max(-48, noiseFloorDB + configuration.thresholdMarginDB))
        if powerDB >= threshold {
            if speechStartedAt == nil { speechStartedAt = timestamp }
            lastSpeechAt = timestamp
            return false
        }

        // Learn the room while nobody is speaking. The clamp prevents one loud
        // transient from making the detector deaf to a quiet speaker.
        if speechStartedAt == nil {
            noiseFloorDB = max(-72, min(-38, (noiseFloorDB * 0.94) + (powerDB * 0.06)))
        }

        guard transcriptIsAvailable,
              let speechStartedAt,
              let lastSpeechAt,
              let lastTranscriptChangeAt,
              lastSpeechAt - speechStartedAt >= configuration.minimumSpeechDuration,
              timestamp - lastSpeechAt >= configuration.silenceDuration,
              timestamp - lastTranscriptChangeAt >= configuration.transcriptStabilityDuration
        else { return false }

        emitted = true
        lastEndpointSilenceDuration = timestamp - lastSpeechAt
        return true
    }
}
