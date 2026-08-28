import Testing
@testable import CoreIslandKit

struct CoreBargeInTranscriptFilterTests {
    @Test("rejects a transcript dominated by Core's spoken response")
    func rejectsSpeakerEcho() {
        #expect(!CoreBargeInTranscriptFilter.shouldAccept(
            transcript: "I opened Spotify and moved to the next song",
            spokenOutput: "I opened Spotify and moved to the next song for you."
        ))
    }

    @Test("accepts a distinct user interruption")
    func acceptsDistinctInterruption() {
        #expect(CoreBargeInTranscriptFilter.shouldAccept(
            transcript: "Wait, stop and open Calendar instead",
            spokenOutput: "I opened Spotify and moved to the next song for you."
        ))
    }

    @Test("never suppresses a short interruption command")
    func acceptsShortCommand() {
        #expect(CoreBargeInTranscriptFilter.shouldAccept(
            transcript: "Stop",
            spokenOutput: "You can stop playback whenever you want."
        ))
    }

    @Test("rejects an arbitrary short fragment from Core's speech")
    func rejectsShortEchoFragment() {
        #expect(!CoreBargeInTranscriptFilter.shouldAccept(
            transcript: "I opened",
            spokenOutput: "I opened Spotify and moved to the next song for you."
        ))
    }
}
