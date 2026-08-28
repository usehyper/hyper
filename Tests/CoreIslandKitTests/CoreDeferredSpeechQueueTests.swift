import Testing
@testable import CoreIslandKit

@Suite("Deferred mission speech queue")
struct CoreDeferredSpeechQueueTests {
    @Test("keeps voice completions in arrival order")
    func preservesFIFOOrder() {
        var queue = CoreDeferredSpeechQueue()
        let acceptedFirst = queue.enqueue("First mission finished.")
        let acceptedSecond = queue.enqueue("Second mission finished.")
        #expect(acceptedFirst)
        #expect(acceptedSecond)
        #expect(queue.dequeue() == "First mission finished.")
        #expect(queue.dequeue() == "Second mission finished.")
        #expect(queue.dequeue() == nil)
    }

    @Test("deduplicates normalized notification text")
    func deduplicatesReplay() {
        var queue = CoreDeferredSpeechQueue()
        let accepted = queue.enqueue("The app is ready.")
        let replayed = queue.enqueue("  the   app is ready.  ")
        #expect(accepted)
        #expect(!replayed)
        #expect(queue.count == 1)
    }

    @Test("bounds stale completions and keeps the newest work")
    func boundsQueue() {
        var queue = CoreDeferredSpeechQueue(capacity: 2)
        queue.enqueue("One")
        queue.enqueue("Two")
        queue.enqueue("Three")
        #expect(queue.count == 2)
        #expect(queue.dequeue() == "Two")
        #expect(queue.dequeue() == "Three")
    }

    @Test("can discard pending speech when spoken responses are disabled")
    func clearsPendingSpeech() {
        var queue = CoreDeferredSpeechQueue()
        queue.enqueue("Do not replay this later.")
        queue.removeAll()
        #expect(queue.isEmpty)
        #expect(queue.dequeue() == nil)
    }
}
