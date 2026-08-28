import Testing
@testable import CoreIslandKit

struct CoreSpeechQueueTests {
    @Test func speaksQueuedPhrasesInOrderAndCompletesExactlyOnce() {
        var queue = CoreSpeechQueue()
        queue.begin()

        #expect(queue.enqueue("First sentence.") == .speak("First sentence."))
        #expect(queue.enqueue("Second sentence.") == .none)
        #expect(queue.finishInput() == .none)
        #expect(queue.speechDidFinish() == .speak("Second sentence."))
        #expect(queue.speechDidFinish() == .finished)
        #expect(queue.speechDidFinish() == .none)
        #expect(queue.finishInput() == .none)
    }

    @Test func waitsForTerminalInputBeforeReportingCompletion() {
        var queue = CoreSpeechQueue()
        queue.begin()

        #expect(queue.enqueue("Only sentence.") == .speak("Only sentence."))
        #expect(queue.speechDidFinish() == .none)
        #expect(queue.finishInput() == .finished)
    }

    @Test func interruptionDropsQueuedSpeechAndCannotFinishOrRestartIt() {
        var queue = CoreSpeechQueue()
        queue.begin()
        _ = queue.enqueue("Speaking now.")
        _ = queue.enqueue("Must never play.")

        queue.interrupt()

        #expect(queue.speechDidFinish() == .none)
        #expect(queue.finishInput() == .none)
        #expect(queue.enqueue("Late stale speech.") == .none)
    }

    @Test func aNewStreamStartsCleanlyAfterInterruption() {
        var queue = CoreSpeechQueue()
        queue.begin()
        _ = queue.enqueue("Old response.")
        queue.interrupt()

        queue.begin()
        #expect(queue.enqueue("New response.") == .speak("New response."))
        #expect(queue.finishInput() == .none)
        #expect(queue.speechDidFinish() == .finished)
    }
}
