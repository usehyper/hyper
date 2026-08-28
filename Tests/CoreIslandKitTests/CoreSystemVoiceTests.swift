import Testing
@testable import CoreIslandKit

@Suite("Core system voice")
struct CoreSystemVoiceTests {
    @Test("matches the approved Terminal speaking rate")
    func approvedSpeakingRate() {
        #expect(CoreSystemVoice.wordsPerMinute == 165)
    }
}
