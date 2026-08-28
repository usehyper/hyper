public enum CoreVoiceActivationPhase: Equatable, Sendable {
    case off
    case requestingPermission
    case ready
    case listening
    case processing
    case speaking
    case denied
    case failure
}

public enum CoreVoiceActivationTrigger: Equatable, Sendable {
    case optionTap
    case optionHold
    case visibleMicrophone
}

public enum CoreVoiceActivationAction: Equatable, Sendable {
    case none
    case finishListening
    case beginListening(automaticEndpointing: Bool)
}

/// Keeps every native voice entry point on one turn-taking contract.
/// Processing and speaking are interruptible states, including when the
/// hands-free preference is enabled.
public enum CoreVoiceActivationPolicy {
    public static func action(
        phase: CoreVoiceActivationPhase,
        trigger: CoreVoiceActivationTrigger,
        handsFree: Bool
    ) -> CoreVoiceActivationAction {
        switch phase {
        case .requestingPermission:
            return .none
        case .listening:
            return trigger == .visibleMicrophone ? .finishListening : .none
        case .off, .ready, .processing, .speaking, .denied, .failure:
            let automaticEndpointing = trigger != .optionHold || handsFree
            return .beginListening(automaticEndpointing: automaticEndpointing)
        }
    }
}
