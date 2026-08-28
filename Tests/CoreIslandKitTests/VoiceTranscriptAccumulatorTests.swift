import Testing
@testable import CoreIslandKit

@Suite("Voice transcript accumulator")
struct VoiceTranscriptAccumulatorTests {
    @Test("recognizer rollover remains one visible utterance")
    func combinesSegmentsWithoutCommittingATurn() {
        var accumulator = VoiceTranscriptAccumulator()

        #expect(accumulator.update("Core, help me think") == "Core, help me think")
        #expect(accumulator.update("Core, help me think through this") == "Core, help me think through this")
        #expect(accumulator.rollover() == "Core, help me think through this")
        #expect(accumulator.update("and do not send it yet") == "Core, help me think through this and do not send it yet")
    }

    @Test("repeated rollover cannot duplicate a sealed segment")
    func rolloverIsIdempotentWithoutNewRecognition() {
        var accumulator = VoiceTranscriptAccumulator()

        _ = accumulator.update("one stable segment")
        #expect(accumulator.rollover() == "one stable segment")
        #expect(accumulator.rollover() == "one stable segment")
    }

    @Test("reset removes every segment at the turn boundary")
    func resetStartsTheNextTurnCleanly() {
        var accumulator = VoiceTranscriptAccumulator()
        _ = accumulator.update("first segment")
        _ = accumulator.rollover()
        _ = accumulator.update("second segment")

        accumulator.reset()

        #expect(accumulator.combinedTranscript.isEmpty)
        #expect(accumulator.update("new turn") == "new turn")
    }
}
