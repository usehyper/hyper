import Foundation

public struct CoreTurnLatencySnapshot: Codable, Equatable, Sendable {
    public let turnID: String
    public let input: String
    public let voiceCaptureDurationMS: Int?
    public let endpointerSilenceMS: Int?
    public let bargeInToListeningMS: Int?
    public let inputToFirstTokenMS: Int?
    public let inputToResponseCommitMS: Int?
    public let inputToFirstSpeechMS: Int?
    public let inputToSpeechFinishedMS: Int?

    public init(
        turnID: String,
        input: String,
        voiceCaptureDurationMS: Int? = nil,
        endpointerSilenceMS: Int? = nil,
        bargeInToListeningMS: Int? = nil,
        inputToFirstTokenMS: Int?,
        inputToResponseCommitMS: Int?,
        inputToFirstSpeechMS: Int?,
        inputToSpeechFinishedMS: Int?
    ) {
        self.turnID = turnID
        self.input = input
        self.voiceCaptureDurationMS = voiceCaptureDurationMS
        self.endpointerSilenceMS = endpointerSilenceMS
        self.bargeInToListeningMS = bargeInToListeningMS
        self.inputToFirstTokenMS = inputToFirstTokenMS
        self.inputToResponseCommitMS = inputToResponseCommitMS
        self.inputToFirstSpeechMS = inputToFirstSpeechMS
        self.inputToSpeechFinishedMS = inputToSpeechFinishedMS
    }

    private enum CodingKeys: String, CodingKey {
        case turnID = "turn_id"
        case input
        case voiceCaptureDurationMS = "voice_capture_duration_ms"
        case endpointerSilenceMS = "endpointer_silence_ms"
        case bargeInToListeningMS = "barge_in_to_listening_ms"
        case inputToFirstTokenMS = "input_to_first_token_ms"
        case inputToResponseCommitMS = "input_to_response_commit_ms"
        case inputToFirstSpeechMS = "input_to_first_speech_ms"
        case inputToSpeechFinishedMS = "input_to_speech_finished_ms"
    }
}

public struct CoreVoiceInputMetrics: Equatable, Sendable {
    public var captureDurationMS: Int?
    public var endpointerSilenceMS: Int?
    public var bargeInToListeningMS: Int?

    public init(
        captureDurationMS: Int? = nil,
        endpointerSilenceMS: Int? = nil,
        bargeInToListeningMS: Int? = nil
    ) {
        self.captureDurationMS = captureDurationMS
        self.endpointerSilenceMS = endpointerSilenceMS
        self.bargeInToListeningMS = bargeInToListeningMS
    }
}

/// One monotonic latency timeline for the native projection of a Core turn.
/// This measures the real UI and speech path; model-server timings remain a
/// separate benchmark so fast decode cannot conceal slow cognitive assembly.
public struct CoreTurnLatencyTracker: Equatable, Sendable {
    public let turnID: String
    public let input: String
    private let inputCommittedAt: TimeInterval
    private let voiceInputMetrics: CoreVoiceInputMetrics?
    private var firstTokenAt: TimeInterval?
    private var responseCommittedAt: TimeInterval?
    private var firstSpeechAt: TimeInterval?
    private var speechFinishedAt: TimeInterval?

    public init(
        turnID: String,
        input: String,
        inputCommittedAt: TimeInterval,
        voiceInputMetrics: CoreVoiceInputMetrics? = nil
    ) {
        self.turnID = turnID
        self.input = input
        self.inputCommittedAt = inputCommittedAt
        self.voiceInputMetrics = voiceInputMetrics
    }

    @discardableResult
    public mutating func markFirstToken(at time: TimeInterval) -> Bool {
        guard firstTokenAt == nil else { return false }
        firstTokenAt = time
        return true
    }

    @discardableResult
    public mutating func markResponseCommitted(at time: TimeInterval) -> Bool {
        guard responseCommittedAt == nil else { return false }
        responseCommittedAt = time
        return true
    }

    @discardableResult
    public mutating func markFirstSpeech(at time: TimeInterval) -> Bool {
        guard firstSpeechAt == nil else { return false }
        firstSpeechAt = time
        return true
    }

    @discardableResult
    public mutating func markSpeechFinished(at time: TimeInterval) -> Bool {
        guard speechFinishedAt == nil else { return false }
        speechFinishedAt = time
        return true
    }

    public var snapshot: CoreTurnLatencySnapshot {
        CoreTurnLatencySnapshot(
            turnID: turnID,
            input: input,
            voiceCaptureDurationMS: voiceInputMetrics?.captureDurationMS,
            endpointerSilenceMS: voiceInputMetrics?.endpointerSilenceMS,
            bargeInToListeningMS: voiceInputMetrics?.bargeInToListeningMS,
            inputToFirstTokenMS: elapsedMilliseconds(firstTokenAt),
            inputToResponseCommitMS: elapsedMilliseconds(responseCommittedAt),
            inputToFirstSpeechMS: elapsedMilliseconds(firstSpeechAt),
            inputToSpeechFinishedMS: elapsedMilliseconds(speechFinishedAt)
        )
    }

    private func elapsedMilliseconds(_ time: TimeInterval?) -> Int? {
        guard let time else { return nil }
        return max(0, Int(((time - inputCommittedAt) * 1_000).rounded()))
    }
}
