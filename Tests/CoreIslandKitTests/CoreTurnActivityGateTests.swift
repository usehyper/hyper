import Testing
@testable import CoreIslandKit

@Suite("Exact turn activity gate")
struct CoreTurnActivityGateTests {
    @Test("accepts only the active turn")
    func acceptsOnlyActiveTurn() {
        #expect(CoreTurnActivityGate.accepts(
            eventTurnID: "turn-2",
            activeTurnID: "turn-2",
            hasActiveCommand: true
        ))
        #expect(!CoreTurnActivityGate.accepts(
            eventTurnID: "turn-1",
            activeTurnID: "turn-2",
            hasActiveCommand: true
        ))
    }

    @Test("rejects uncorrelated and post-cancellation events")
    func rejectsUnsafeEvents() {
        #expect(!CoreTurnActivityGate.accepts(
            eventTurnID: nil,
            activeTurnID: "turn-2",
            hasActiveCommand: true
        ))
        #expect(!CoreTurnActivityGate.accepts(
            eventTurnID: "turn-2",
            activeTurnID: nil,
            hasActiveCommand: false
        ))
    }
}

@Suite("Durable mission activity gate")
struct CoreMissionActivityGateTests {
    private let tracked: Set<String> = ["mission-42"]

    @Test("keeps tracked mission progress visible after the foreground turn yields")
    func acceptsTrackedMissionProgress() {
        #expect(CoreMissionActivityGate.acceptsProgress(
            eventTurnID: nil,
            eventMissionID: "mission-42",
            activeTurnID: nil,
            hasActiveCommand: false,
            trackedMissionIDs: tracked
        ))
        #expect(!CoreMissionActivityGate.acceptsProgress(
            eventTurnID: nil,
            eventMissionID: "mission-unknown",
            activeTurnID: nil,
            hasActiveCommand: false,
            trackedMissionIDs: tracked
        ))
    }

    @Test("accepts the first durable plan by its originating active turn")
    func acceptsPlanBeforeMissionTrackingCompletes() {
        #expect(CoreMissionActivityGate.acceptsProgress(
            eventTurnID: "turn-8",
            eventMissionID: "mission-new",
            activeTurnID: "turn-8",
            hasActiveCommand: true,
            trackedMissionIDs: []
        ))
        #expect(!CoreMissionActivityGate.acceptsProgress(
            eventTurnID: "turn-old",
            eventMissionID: "mission-new",
            activeTurnID: "turn-8",
            hasActiveCommand: true,
            trackedMissionIDs: []
        ))
    }

    @Test("accepts only correlated deferred completion")
    func acceptsCorrelatedDeferredCompletion() {
        #expect(CoreMissionActivityGate.acceptsDeferredCompletion(
            missionID: "mission-42",
            deferred: true,
            trackedMissionIDs: tracked
        ))
        #expect(!CoreMissionActivityGate.acceptsDeferredCompletion(
            missionID: "mission-42",
            deferred: false,
            trackedMissionIDs: tracked
        ))
        #expect(!CoreMissionActivityGate.acceptsDeferredCompletion(
            missionID: "mission-unknown",
            deferred: true,
            trackedMissionIDs: tracked
        ))
    }
}

@Suite("Deferred completion speech policy")
struct CoreDeferredSpeechPolicyTests {
    @Test("speaks an idle voice-origin completion")
    func speaksIdleVoiceCompletion() {
        #expect(CoreDeferredSpeechPolicy.action(
            channel: "voice",
            spokenResponsesEnabled: true,
            hasForegroundTurn: false,
            isListening: false,
            isProcessing: false,
            isSpeaking: false
        ) == .speakNow)
    }

    @Test("defers rather than interrupting either side of a live turn")
    func defersDuringLiveTurn() {
        #expect(CoreDeferredSpeechPolicy.action(
            channel: "voice",
            spokenResponsesEnabled: true,
            hasForegroundTurn: true,
            isListening: false,
            isProcessing: true,
            isSpeaking: false
        ) == .deferUntilIdle)
        #expect(CoreDeferredSpeechPolicy.action(
            channel: "voice",
            spokenResponsesEnabled: true,
            hasForegroundTurn: false,
            isListening: true,
            isProcessing: false,
            isSpeaking: false
        ) == .deferUntilIdle)
    }

    @Test("speaks correlated completion regardless of origin while respecting local preference")
    func respectsCompletionAndPreference() {
        #expect(CoreDeferredSpeechPolicy.action(
            channel: "text",
            spokenResponsesEnabled: true,
            hasForegroundTurn: false,
            isListening: false,
            isProcessing: false,
            isSpeaking: false
        ) == .speakNow)
        #expect(CoreDeferredSpeechPolicy.action(
            channel: "voice",
            spokenResponsesEnabled: false,
            hasForegroundTurn: false,
            isListening: false,
            isProcessing: false,
            isSpeaking: false
        ) == .silent)
    }
}
