import CoreIslandKit
import Testing

@Suite("Committed assistant stream")
struct CoreCommittedStreamTests {
    @Test("returns only words not received as deltas")
    func returnsUnseenSuffix() {
        #expect(CoreCommittedStream.unseenSuffix(
            streamed: "I found the issue and I am fixing",
            committed: "I found the issue and I am fixing it now."
        ) == " it now.")
    }

    @Test("returns the whole response when no deltas arrived")
    func returnsWholeCommittedResponse() {
        #expect(CoreCommittedStream.unseenSuffix(
            streamed: "",
            committed: "The build passed."
        ) == "The build passed.")
    }

    @Test("does not duplicate equivalent whitespace-normalized output")
    func recognizesEquivalentOutput() {
        #expect(CoreCommittedStream.unseenSuffix(
            streamed: "The build   passed.",
            committed: "The build passed."
        ) == "")
    }

    @Test("refuses to guess when committed content diverges")
    func rejectsDivergentOutput() {
        #expect(CoreCommittedStream.unseenSuffix(
            streamed: "The first draft failed.",
            committed: "The repaired build passed."
        ) == nil)
    }
}
