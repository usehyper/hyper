import Testing
@testable import CoreIslandKit

struct CoreInputCommitTests {
    @Test func projectsRecognitionIntoTheVisibleComposer() {
        var composer = "stale text"

        CoreInputCommit.projectVoiceTranscript(
            "What is on my calendar?",
            into: &composer
        )

        #expect(composer == "What is on my calendar?")
    }

    @Test func consumesOneTrimmedTurnAndClearsTheVisibleBuffer() {
        var buffer = "  Tell me what is playing. \n"

        #expect(CoreInputCommit.consume(&buffer) == "Tell me what is playing.")
        #expect(buffer.isEmpty)
        #expect(CoreInputCommit.consume(&buffer) == nil)
    }

    @Test func doesNotTurnWhitespaceIntoACommittedMessage() {
        var buffer = "   \n"

        #expect(CoreInputCommit.consume(&buffer) == nil)
        #expect(buffer == "   \n")
    }

    @Test func voiceCommitClearsRecognitionAndVisibleComposerTogether() {
        var transcript = "  Show me today's plan. "
        var composer = "Show me today's plan."

        #expect(CoreInputCommit.consumeVoice(
            transcript: &transcript,
            composer: &composer
        ) == "Show me today's plan.")
        #expect(transcript.isEmpty)
        #expect(composer.isEmpty)
    }

    @Test func recognizerFinalityCannotCommitAnOpenCapture() {
        #expect(!CoreInputCommit.shouldCommitRecognitionFinal(
            isFinal: true,
            captureActive: true
        ))
        #expect(CoreInputCommit.shouldCommitRecognitionFinal(
            isFinal: true,
            captureActive: false
        ))
        #expect(!CoreInputCommit.shouldCommitRecognitionFinal(
            isFinal: false,
            captureActive: false
        ))
    }
}
