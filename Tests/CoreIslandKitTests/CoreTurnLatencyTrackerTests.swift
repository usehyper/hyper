import Testing
@testable import CoreIslandKit

@Suite("Core turn latency tracker")
struct CoreTurnLatencyTrackerTests {
    @Test("measures the native turn stages from one monotonic origin")
    func measuresTurnStages() {
        var tracker = CoreTurnLatencyTracker(
            turnID: "turn-1",
            input: "voice",
            inputCommittedAt: 100
        )
        tracker.markFirstToken(at: 101.25)
        tracker.markResponseCommitted(at: 102)
        tracker.markFirstSpeech(at: 101.6)
        tracker.markSpeechFinished(at: 104.5)

        #expect(tracker.snapshot == CoreTurnLatencySnapshot(
            turnID: "turn-1",
            input: "voice",
            inputToFirstTokenMS: 1_250,
            inputToResponseCommitMS: 2_000,
            inputToFirstSpeechMS: 1_600,
            inputToSpeechFinishedMS: 4_500
        ))
    }

    @Test("keeps the first observation for every latency boundary")
    func keepsFirstBoundary() {
        var tracker = CoreTurnLatencyTracker(
            turnID: "turn-2",
            input: "text",
            inputCommittedAt: 10
        )
        tracker.markFirstToken(at: 11)
        tracker.markFirstToken(at: 12)
        tracker.markResponseCommitted(at: 13)
        tracker.markResponseCommitted(at: 14)

        #expect(tracker.snapshot.inputToFirstTokenMS == 1_000)
        #expect(tracker.snapshot.inputToResponseCommitMS == 3_000)
        #expect(tracker.snapshot.inputToFirstSpeechMS == nil)
    }

    @Test("carries pre-commit voice and barge-in measurements into the correlated turn")
    func carriesVoiceInputMeasurements() {
        let tracker = CoreTurnLatencyTracker(
            turnID: "turn-voice",
            input: "voice",
            inputCommittedAt: 20,
            voiceInputMetrics: CoreVoiceInputMetrics(
                captureDurationMS: 61_240,
                endpointerSilenceMS: 1_151,
                bargeInToListeningMS: 84
            )
        )

        #expect(tracker.snapshot.voiceCaptureDurationMS == 61_240)
        #expect(tracker.snapshot.endpointerSilenceMS == 1_151)
        #expect(tracker.snapshot.bargeInToListeningMS == 84)
    }
}
