/// Exact-turn delivery fence shared by the native transcript and speech path.
/// Events without a turn coordinate are not safe to render while a command is
/// active: they may be replayed history or the tail of an interrupted run.
public enum CoreTurnActivityGate {
    public static func accepts(
        eventTurnID: String?,
        activeTurnID: String?,
        hasActiveCommand: Bool
    ) -> Bool {
        guard hasActiveCommand, let activeTurnID, let eventTurnID else { return false }
        return eventTurnID == activeTurnID
    }
}

/// Delivery fence for durable work that outlives the foreground turn which
/// launched it. A mission must first be observed in a successful start_mission
/// result or recovered from authoritative reconciliation before its progress or
/// deferred completion is eligible for the native UI.
public enum CoreMissionActivityGate {
    public static func acceptsProgress(
        eventTurnID: String?,
        eventMissionID: String?,
        activeTurnID: String?,
        hasActiveCommand: Bool,
        trackedMissionIDs: Set<String>
    ) -> Bool {
        if CoreTurnActivityGate.accepts(
            eventTurnID: eventTurnID,
            activeTurnID: activeTurnID,
            hasActiveCommand: hasActiveCommand
        ) {
            return true
        }
        guard let eventMissionID else { return false }
        return trackedMissionIDs.contains(eventMissionID)
    }

    public static func acceptsDeferredCompletion(
        missionID: String?,
        deferred: Bool,
        trackedMissionIDs: Set<String>
    ) -> Bool {
        guard deferred, let missionID else { return false }
        return trackedMissionIDs.contains(missionID)
    }
}

/// Decides whether a correlated background completion may enter the existing
/// native speech queue. Correlation to a mission is established before this
/// policy is called, so a mission finishing after its foreground turn must not
/// become silent merely because the durable notification uses a text channel.
/// The client only decides whether speech is enabled and whether speaking now
/// would collide with the user's current turn.
public enum CoreDeferredSpeechAction: Equatable, Sendable {
    case silent
    case speakNow
    case deferUntilIdle
}

public enum CoreDeferredSpeechPolicy {
    public static func action(
        channel: String?,
        spokenResponsesEnabled: Bool,
        hasForegroundTurn: Bool,
        isListening: Bool,
        isProcessing: Bool,
        isSpeaking: Bool
    ) -> CoreDeferredSpeechAction {
        _ = channel
        guard spokenResponsesEnabled else { return .silent }
        if hasForegroundTurn || isListening || isProcessing || isSpeaking {
            return .deferUntilIdle
        }
        return .speakNow
    }
}
