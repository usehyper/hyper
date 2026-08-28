import AppKit
import CoreIslandKit
import SwiftUI

enum IslandSurfaceMode: Equatable {
    case notch
    case edgeDock
    case transitOrb
    case commandCenter
}

enum CoreInteractionMode: String, CaseIterable {
    case text
    case voice
}

enum CoreTheme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

}

enum MediaPlaybackCommand {
    case previous
    case play
    case pause
    case togglePlayback
    case next
}

enum CoreVoiceState: Equatable {
    case off
    case requestingPermission
    case ready
    case listening
    case processing
    case speaking
    case denied
    case failure(String)

    var activationPhase: CoreVoiceActivationPhase {
        switch self {
        case .off: .off
        case .requestingPermission: .requestingPermission
        case .ready: .ready
        case .listening: .listening
        case .processing: .processing
        case .speaking: .speaking
        case .denied: .denied
        case .failure: .failure
        }
    }
}

struct CoreChatMessage: Identifiable, Equatable {
    enum Role {
        case user
        case core
        case system
    }

    let id: UUID
    let sourceID: String?
    let role: Role
    let text: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        sourceID: String? = nil,
        role: Role,
        text: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sourceID = sourceID
        self.role = role
        self.text = text
        self.createdAt = createdAt
    }
}

struct CoreActivityItem: Identifiable, Equatable {
    enum Status: Equatable {
        case running
        case complete
        case failed
    }

    let id: UUID
    let title: String
    let detail: String?
    let status: Status
    let createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        detail: String? = nil,
        status: Status,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.status = status
        self.createdAt = createdAt
    }
}

struct CoreMissionActivity: Identifiable, Equatable {
    enum Status: Equatable {
        case running
        case complete
        case failed
    }

    let id: String
    let title: String
    let objective: String?
    let progress: Double?
    let status: Status
    let steps: [CoreActivityItem]
    let updatedAt: Date

    init(
        id: String,
        title: String,
        objective: String? = nil,
        progress: Double? = nil,
        status: Status = .running,
        steps: [CoreActivityItem] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.objective = objective
        self.progress = progress
        self.status = status
        self.steps = steps
        self.updatedAt = updatedAt
    }
}

struct CoreRunPerformance: Codable, Equatable, Sendable {
    let model: String
    let promptTokens: Int
    let cachedPromptTokens: Int?
    let completionTokens: Int
    let completionTokensPerSecond: Double?
    let firstTokenMS: Double?
    let modelLatencyMS: Double
}

@MainActor
final class IslandViewModel: ObservableObject {
    private enum InputModality: String {
        case text
        case voice
    }

    private static let hideSystemDockKey = SystemDockController.preferenceKey

    @Published private(set) var presentation: IslandPresentation = .idle
    @Published var draft = ""
    @Published private(set) var isComposerPresented = false
    @Published private(set) var isSending = false
    @Published private(set) var composerRevision = 0
    @Published private(set) var surfaceMode: IslandSurfaceMode = .notch
    @Published private(set) var morphProgress: CGFloat = 0
    @Published private(set) var liquidDeformation: CGFloat = 0
    @Published private(set) var captureEdgeIntensity: CGFloat = 0
    @Published private(set) var messages: [CoreChatMessage] = []
    @Published private(set) var interactionMode: CoreInteractionMode = .text
    @Published private(set) var voiceState: CoreVoiceState = .off
    @Published private(set) var voiceTranscript = ""
    @Published private(set) var activityItems: [CoreActivityItem] = []
    @Published private(set) var missionActivities: [CoreMissionActivity] = []
    @Published private(set) var liveCoreOutput = ""
    @Published private(set) var speechSignal = CoreSpeechSignal.resting
    @Published private(set) var isCommandCenterPinned: Bool
    @Published private(set) var handsFreeVoiceEnabled: Bool
    @Published private(set) var theme: CoreTheme
    @Published private(set) var hidesSystemDockWhenActive: Bool
    @Published private(set) var isIdleHoverExpanded = false
    @Published private(set) var lastRunPerformance: CoreRunPerformance?
    @Published private(set) var interfaceRevision = 0
    private var basePresentation: IslandPresentation = .idle
    private var ambientActivitySurfaces: [IslandActivitySurface] = []
    private let activityArbiter = IslandActivityArbiter()
    private var voiceRequestGeneration = 0
    private var idleSettlementTask: Task<Void, Never>?
    private var missionDismissalTasks: [String: Task<Void, Never>] = [:]
    private var idleHoverCollapseTask: Task<Void, Never>?
    private var turnStartedAt: TimeInterval?
    private var firstStreamTokenAt: TimeInterval?
    private var pressToTalkHeld = false
    private var voiceCapturePending = false
    private var handsFreeMaintenanceTask: Task<Void, Never>?
    private var handsFreeRecoveryAttempts = 0
    private var pendingBargeInStartedAt: TimeInterval?
    private var voiceCaptureStartedAt: TimeInterval?
    private var pendingVoiceInputMetrics = CoreVoiceInputMetrics()
    private var pendingInputModality: InputModality = .text

    var onMissionActivitiesChanged: (() -> Void)?

    init() {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: CorePreferences.spokenResponsesEnabled) == nil
            ? true
            : defaults.bool(forKey: CorePreferences.spokenResponsesEnabled)
        interactionMode = enabled ? .voice : .text
        voiceState = enabled ? .ready : .off
        isCommandCenterPinned = defaults.bool(forKey: CorePreferences.commandCenterPinned)
        handsFreeVoiceEnabled = defaults.bool(forKey: CorePreferences.handsFreeVoiceEnabled)
        theme = defaults.string(forKey: CorePreferences.theme).flatMap(CoreTheme.init(rawValue:)) ?? .system
        hidesSystemDockWhenActive = defaults.object(forKey: Self.hideSystemDockKey) == nil
            ? true
            : defaults.bool(forKey: Self.hideSystemDockKey)
    }

    private lazy var voiceSession: CoreVoiceSession = {
        let session = CoreVoiceSession()
        session.onTranscript = { [weak self] transcript, isFinal in
            guard let self else { return }
            self.handsFreeRecoveryAttempts = 0
            if self.voiceState == .speaking, self.handsFreeVoiceEnabled {
                let spokenOutput = [
                    self.liveCoreOutput,
                    self.messages.last(where: { $0.role == .core })?.text ?? "",
                ].joined(separator: " ")
                guard CoreBargeInTranscriptFilter.shouldAccept(
                    transcript: transcript,
                    spokenOutput: spokenOutput
                ) else { return }

                NSLog("Core duplex barge-in accepted; cancelling active output")
                self.pendingBargeInStartedAt = self.interruptActiveOutputForVoiceCapture()
                self.voiceSession.promoteBargeInToUserCapture()
                self.voiceState = .listening
            }
            guard self.voiceState == .listening || self.voiceState == .requestingPermission else { return }
            self.voiceTranscript = transcript
            CoreInputCommit.projectVoiceTranscript(transcript, into: &self.draft)
            self.onInteractionChanged?()
            if isFinal {
                self.submitVoiceTranscript()
            }
        }
        session.onFailure = { [weak self] message in
            guard let self else { return }
            if self.voiceState == .speaking, self.handsFreeVoiceEnabled {
                NSLog("Core duplex barge-in monitor degraded: %@", message)
                return
            }
            guard self.voiceState == .listening
                    || self.voiceState == .requestingPermission
            else { return }
            self.voiceState = .failure(message)
            NSLog("Core microphone capture failed: %@", message)
            self.onInteractionChanged?()
        }
        session.onEndOfUtterance = { [weak self] in
            self?.submitVoiceTranscript()
        }
        session.onEndpointDetected = { [weak self] silenceDuration in
            self?.pendingVoiceInputMetrics.endpointerSilenceMS = Self.milliseconds(silenceDuration)
        }
        session.onSpeechStarted = { [weak self] in
            guard let self, var latencyTracker = self.latencyTracker else { return }
            let changed = latencyTracker.markFirstSpeech(at: ProcessInfo.processInfo.systemUptime)
            self.latencyTracker = latencyTracker
            if changed { self.onLatencySnapshot?(latencyTracker.snapshot) }
        }
        session.onSpeechFinished = { [weak self] in
            guard let self, self.interactionMode == .voice else { return }
            if var latencyTracker = self.latencyTracker {
                let changed = latencyTracker.markSpeechFinished(at: ProcessInfo.processInfo.systemUptime)
                self.latencyTracker = latencyTracker
                if changed { self.onLatencySnapshot?(latencyTracker.snapshot) }
            }
            self.voiceState = .ready
            if self.speakNextDeferredCompletionIfPossible() {
                self.onInteractionChanged?()
                return
            }
            if !self.isSending {
                self.apply(.idle)
            }
            self.onInteractionChanged?()
            if self.handsFreeVoiceEnabled {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { [weak self] in
                    guard let self, self.handsFreeVoiceEnabled, !self.isSending else { return }
                    self.beginVoiceCapture()
                }
            }
        }
        session.onSpeechSignal = { [weak self] signal in
            self?.speechSignal = signal
        }
        return session
    }()
    private var speechStreamBuffer = CoreSpeechStreamBuffer()
    private var isSpeechStreamActive = false
    private var deferredSpeechQueue = CoreDeferredSpeechQueue()
    private var latencyTracker: CoreTurnLatencyTracker?

    var hasActiveWork: Bool {
        isSending || activityItems.contains { $0.status == .running }
    }

    var onPresentationChanged: ((IslandPresentation) -> Void)?
    var onInteractionChanged: (() -> Void)?
    var onSubmitMessage: ((String) -> Void)?
    var onBargeIn: (() -> Void)?
    var onApproval: ((Bool) -> Void)?
    var onModifyApproval: (() -> Void)?
    var onDismissCommandCenter: (() -> Void)?
    var onMinimizeCommandCenter: (() -> Void)?
    var onToggleCommandCenterFullscreen: (() -> Void)?
    var onRequestCommandCenter: (() -> Void)?
    var onPointerDragBegan: ((NSPoint) -> Void)?
    var onPointerDragChanged: ((NSPoint) -> Void)?
    var onPointerDragEnded: ((NSPoint) -> Void)?
    var onMediaPlaybackCommand: ((MediaPlaybackCommand) -> Void)?
    var onLatencySnapshot: ((CoreTurnLatencySnapshot) -> Void)?
    var onRunPerformance: ((CoreRunPerformance) -> Void)?

    func beginLatencyTurn(turnID: String) {
        turnStartedAt = ProcessInfo.processInfo.systemUptime
        firstStreamTokenAt = nil
        let inputModality = pendingInputModality
        let tracker = CoreTurnLatencyTracker(
            turnID: turnID,
            input: inputModality.rawValue,
            inputCommittedAt: ProcessInfo.processInfo.systemUptime,
            voiceInputMetrics: inputModality == .voice ? pendingVoiceInputMetrics : nil
        )
        pendingInputModality = .text
        pendingVoiceInputMetrics = CoreVoiceInputMetrics()
        voiceCaptureStartedAt = nil
        latencyTracker = tracker
        onLatencySnapshot?(tracker.snapshot)
    }

    func controlMedia(_ command: MediaPlaybackCommand) {
        onMediaPlaybackCommand?(command)
    }

    func apply(_ presentation: IslandPresentation) {
        let presentation = operationalPresentation(for: presentation)
        if
            presentation.state == .idle,
            isSending
        {
            return
        }
        if presentation.state != .idle {
            idleSettlementTask?.cancel()
        }
        basePresentation = presentation
        let projected = mergingAmbientActivity(into: presentation)
        self.presentation = projected
        onPresentationChanged?(projected)
    }

    /// Legacy servers and previews may still publish listening/speaking as a
    /// presentation state. Preserve real active work; otherwise voice belongs
    /// over the compact idle surface rather than becoming a competing state.
    private func operationalPresentation(for incoming: IslandPresentation) -> IslandPresentation {
        guard incoming.state == .listening || incoming.state == .speaking else {
            return incoming
        }
        if hasActiveWork,
           basePresentation.state != .idle,
           basePresentation.state != .listening,
           basePresentation.state != .speaking
        {
            return basePresentation
        }
        return .idle
    }

    func setAmbientActivitySurfaces(_ surfaces: [IslandActivitySurface]) {
        guard surfaces != ambientActivitySurfaces else { return }
        ambientActivitySurfaces = surfaces
        let projected = mergingAmbientActivity(into: basePresentation)
        presentation = projected
        onPresentationChanged?(projected)
    }

    func refreshInterfacePreferences() {
        interfaceRevision &+= 1
    }

    private func mergingAmbientActivity(into base: IslandPresentation) -> IslandPresentation {
        activityArbiter.project(base: base, ambient: ambientActivitySurfaces)
    }

    func setState(_ state: IslandState) {
        apply(Self.demoPresentation(for: state))
    }

    func presentComposer() {
        if let onRequestCommandCenter {
            onRequestCommandCenter()
        } else {
            setSurfaceMode(.commandCenter)
        }
    }

    func beginSurfaceDrag(at point: NSPoint) {
        onPointerDragBegan?(point)
    }

    func updateSurfaceDrag(at point: NSPoint) {
        onPointerDragChanged?(point)
    }

    func endSurfaceDrag(at point: NSPoint) {
        onPointerDragEnded?(point)
    }

    func beginVoiceConversation() {
        if interactionMode == .text {
            interactionMode = .voice
            voiceState = .ready
            UserDefaults.standard.set(true, forKey: CorePreferences.spokenResponsesEnabled)
        }
        if surfaceMode == .commandCenter {
            performVoiceActivation(.optionTap)
            return
        }
        pendingBargeInStartedAt = interruptActiveOutputForVoiceCapture()
        voiceCapturePending = true
        presentComposer()
    }

    func setSurfaceMode(_ mode: IslandSurfaceMode) {
        surfaceMode = mode
        isComposerPresented = mode == .commandCenter
        onInteractionChanged?()

        guard mode == .commandCenter, !isSending else { return }
        if pressToTalkHeld, !handsFreeVoiceEnabled {
            beginVoiceCapture(automaticEndpointing: false)
        } else if voiceCapturePending || handsFreeVoiceEnabled,
                  voiceState != .listening,
                  voiceState != .requestingPermission,
                  voiceState != .processing,
                  voiceState != .speaking {
            voiceCapturePending = false
            beginVoiceCapture()
        }
    }

    func setLiquidGeometry(
        progress: CGFloat,
        deformation: CGFloat = 0,
        captureEdgeIntensity: CGFloat = 0
    ) {
        morphProgress = progress
        liquidDeformation = deformation
        self.captureEdgeIntensity = captureEdgeIntensity
    }

    func toggleCommandCenterPin() {
        isCommandCenterPinned.toggle()
        UserDefaults.standard.set(isCommandCenterPinned, forKey: CorePreferences.commandCenterPinned)
        onInteractionChanged?()
    }

    func setTheme(_ theme: CoreTheme) {
        self.theme = theme
        UserDefaults.standard.set(theme.rawValue, forKey: CorePreferences.theme)
    }

    func setIdleHovering(_ hovering: Bool) {
        guard surfaceMode == .notch,
              presentation.state == .idle,
              presentation.activitySurfaces.isEmpty
        else {
            idleHoverCollapseTask?.cancel()
            return
        }

        idleHoverCollapseTask?.cancel()
        if hovering {
            guard !isIdleHoverExpanded else { return }
            isIdleHoverExpanded = true
            onInteractionChanged?()
            return
        }

        idleHoverCollapseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled, let self,
                  self.surfaceMode == .notch,
                  self.presentation.state == .idle,
                  self.presentation.activitySurfaces.isEmpty
            else { return }
            self.isIdleHoverExpanded = false
            self.onInteractionChanged?()
        }
    }

    func toggleSystemDockVisibility() {
        hidesSystemDockWhenActive.toggle()
        UserDefaults.standard.set(hidesSystemDockWhenActive, forKey: Self.hideSystemDockKey)
        SystemDockController.shared.setEnabled(hidesSystemDockWhenActive)
    }

    func toggleHandsFreeVoice() {
        handsFreeVoiceEnabled.toggle()
        UserDefaults.standard.set(handsFreeVoiceEnabled, forKey: CorePreferences.handsFreeVoiceEnabled)
        if handsFreeVoiceEnabled {
            if interactionMode == .text {
                interactionMode = .voice
                UserDefaults.standard.set(true, forKey: CorePreferences.spokenResponsesEnabled)
            }
            handsFreeRecoveryAttempts = 0
            maintainHandsFreeCapture()
            voiceState = .ready
            beginVoiceCapture()
        } else {
            handsFreeMaintenanceTask?.cancel()
            handsFreeMaintenanceTask = nil
            handsFreeRecoveryAttempts = 0
            if voiceState == .listening || voiceState == .requestingPermission {
                suspendVoiceCapture()
            }
        }
        onInteractionChanged?()
    }

    func setHandsFreeVoiceEnabled(_ enabled: Bool) {
        guard handsFreeVoiceEnabled != enabled else { return }
        toggleHandsFreeVoice()
    }

    func setSpokenResponsesEnabled(_ enabled: Bool) {
        let currentlyEnabled = interactionMode == .voice
        guard currentlyEnabled != enabled else { return }
        if !enabled, handsFreeVoiceEnabled {
            setHandsFreeVoiceEnabled(false)
        }
        toggleInteractionMode()
    }

    func resumeHandsFreeIfNeeded() {
        guard handsFreeVoiceEnabled,
              interactionMode == .voice,
              !isSending,
              voiceState != .requestingPermission,
              voiceState != .processing,
              voiceState != .speaking,
              voiceState != .denied
        else { return }
        maintainHandsFreeCapture()
        if voiceSession.isCapturingAudio {
            handsFreeRecoveryAttempts = 0
            if voiceState != .listening {
                voiceState = .listening
                onInteractionChanged?()
            }
            return
        }
        handsFreeRecoveryAttempts += 1
        NSLog(
            "Core hands-free capture recovery attempt %d",
            handsFreeRecoveryAttempts
        )
        voiceState = .ready
        beginVoiceCapture()
    }

    private func maintainHandsFreeCapture() {
        guard handsFreeMaintenanceTask == nil else { return }
        handsFreeMaintenanceTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled, let self else { return }
                guard self.handsFreeVoiceEnabled else {
                    self.handsFreeMaintenanceTask = nil
                    return
                }
                self.resumeHandsFreeIfNeeded()
            }
        }
    }

    func prepareForCommandCenterDismissal() {
        if handsFreeVoiceEnabled {
            // The window is only a view onto Core. Closing it must not end the
            // ambient conversation or clear the utterance already in flight.
            draft = ""
            composerRevision &+= 1
            return
        }
        suspendVoiceCapture()
    }

    func beginPressToTalk() {
        pressToTalkHeld = true
        if handsFreeVoiceEnabled {
            handsFreeVoiceEnabled = false
            UserDefaults.standard.set(false, forKey: CorePreferences.handsFreeVoiceEnabled)
            handsFreeMaintenanceTask?.cancel()
            handsFreeMaintenanceTask = nil
            handsFreeRecoveryAttempts = 0
            voiceRequestGeneration += 1
            voiceSession.stopListening()
            voiceState = .ready
        }
        if interactionMode == .text {
            interactionMode = .voice
            voiceState = .ready
            UserDefaults.standard.set(true, forKey: CorePreferences.spokenResponsesEnabled)
        }
        guard surfaceMode == .commandCenter else {
            pendingBargeInStartedAt = interruptActiveOutputForVoiceCapture()
            voiceCapturePending = true
            presentComposer()
            return
        }
        performVoiceActivation(.optionHold)
    }

    func endPressToTalk() {
        pressToTalkHeld = false
        guard !handsFreeVoiceEnabled else { return }
        switch voiceState {
        case .requestingPermission:
            // Releasing Option before TCC/recognizer startup completes must
            // invalidate that pending request. Otherwise capture can begin
            // after the key is already up and remain open indefinitely.
            voiceRequestGeneration += 1
            voiceSession.stopListening()
            voiceState = .ready
            onInteractionChanged?()
        case .listening:
            toggleVoiceCapture()
        default:
            break
        }
    }

    func dismissComposer() {
        dismissCommandCenter()
    }

    func toggleInteractionMode() {
        if interactionMode == .text {
            interactionMode = .voice
            voiceState = .ready
        } else {
            voiceRequestGeneration += 1
            voiceSession.stop()
            deferredSpeechQueue.removeAll()
            voiceState = .off
            voiceTranscript = ""
            interactionMode = .text
        }
        UserDefaults.standard.set(
            interactionMode == .voice,
            forKey: CorePreferences.spokenResponsesEnabled
        )
        onInteractionChanged?()
    }

    func toggleVoiceCapture() {
        performVoiceActivation(.visibleMicrophone)
        onInteractionChanged?()
    }

    /// Enters the ambient voice contract from the expanded command center.
    /// Voice remains active after the window morphs home and resumes listening
    /// after each completed response, so the notch—not the chat window—owns
    /// the ongoing conversation.
    func beginAmbientVoiceConversation() {
        if !handsFreeVoiceEnabled {
            handsFreeVoiceEnabled = true
            UserDefaults.standard.set(true, forKey: CorePreferences.handsFreeVoiceEnabled)
        }
        if interactionMode == .text {
            interactionMode = .voice
            voiceState = .ready
            UserDefaults.standard.set(true, forKey: CorePreferences.spokenResponsesEnabled)
        }
        performVoiceActivation(.visibleMicrophone)
        onInteractionChanged?()
    }

    private func performVoiceActivation(_ trigger: CoreVoiceActivationTrigger) {
        switch CoreVoiceActivationPolicy.action(
            phase: voiceState.activationPhase,
            trigger: trigger,
            handsFree: handsFreeVoiceEnabled
        ) {
        case .none:
            return
        case .finishListening:
            voiceSession.finish()
            if !voiceTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                submitVoiceTranscript()
            } else {
                // `finish()` ends audio but intentionally leaves the task alive
                // for a final recognition callback. With no transcript there is
                // nothing to finalize, so release all capture resources now.
                voiceSession.stopListening()
                voiceState = .ready
            }
        case .beginListening(let automaticEndpointing):
            beginVoiceCapture(automaticEndpointing: automaticEndpointing)
        }
    }

    func openVoicePrivacySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func beginVoiceCapture(automaticEndpointing: Bool = true) {
        let bargeInStartedAt = interruptActiveOutputForVoiceCapture() ?? pendingBargeInStartedAt
        pendingBargeInStartedAt = nil
        pendingVoiceInputMetrics = CoreVoiceInputMetrics()
        voiceCaptureStartedAt = nil
        voiceRequestGeneration += 1
        let requestGeneration = voiceRequestGeneration
        voiceState = .requestingPermission
        voiceTranscript = ""
        onInteractionChanged?()

        Task { @MainActor [weak self] in
            guard let self else { return }
            let authorized = await self.voiceSession.requestAuthorization()
            guard
                self.voiceRequestGeneration == requestGeneration,
                self.interactionMode == .voice,
                self.surfaceMode == .commandCenter || self.handsFreeVoiceEnabled
            else { return }
            guard authorized else {
                self.voiceState = .denied
                self.onInteractionChanged?()
                return
            }
            do {
                try self.voiceSession.start(automaticEndpointing: automaticEndpointing)
                let listeningAt = ProcessInfo.processInfo.systemUptime
                self.voiceCaptureStartedAt = listeningAt
                if let bargeInStartedAt {
                    self.pendingVoiceInputMetrics.bargeInToListeningMS = Self.milliseconds(
                        listeningAt - bargeInStartedAt
                    )
                }
                self.voiceState = .listening
            } catch {
                self.voiceState = .failure(error.localizedDescription)
            }
            self.onInteractionChanged?()
        }
    }

    /// Closes the local speech and stream fences synchronously. PID1
    /// cancellation is then sent by `onBargeIn`, while microphone startup is
    /// allowed to proceed without waiting on the network.
    private func interruptActiveOutputForVoiceCapture() -> TimeInterval? {
        let interruptsActiveTurn = isSending || voiceState == .processing
            || voiceState == .speaking || isSpeechStreamActive
        guard interruptsActiveTurn else { return nil }

        let startedAt = ProcessInfo.processInfo.systemUptime
        voiceSession.interruptSpeech()
        speechStreamBuffer = CoreSpeechStreamBuffer()
        isSpeechStreamActive = false
        isSending = false
        liveCoreOutput = ""
        activityItems.removeAll { $0.status == .running }
        if interactionMode == .voice {
            voiceState = .ready
        }
        onBargeIn?()
        return startedAt
    }

    func suspendVoiceCapture() {
        voiceRequestGeneration += 1
        voiceSession.stopListening()
        // Dismissing an unfinished capture abandons that input. Do not let its
        // transcript or latency measurements leak into a later typed turn.
        voiceTranscript = ""
        voiceCaptureStartedAt = nil
        pendingVoiceInputMetrics = CoreVoiceInputMetrics()
        pendingBargeInStartedAt = nil
        if interactionMode == .voice,
           voiceState == .listening || voiceState == .requestingPermission {
            voiceState = .ready
        }
        if speakNextDeferredCompletionIfPossible() {
            onInteractionChanged?()
            return
        }
        onInteractionChanged?()
    }

    func stopVoiceSession() {
        voiceRequestGeneration += 1
        voiceSession.stop()
    }

    private func submitVoiceTranscript() {
        guard !isSending, let transcript = CoreInputCommit.consumeVoice(
            transcript: &voiceTranscript,
            composer: &draft
        ) else { return }
        voiceSession.finish()
        commitInput(transcript, inputModality: .voice)
    }

    var showsConversationContext: Bool {
        !messages.isEmpty || !activityItems.isEmpty || !liveCoreOutput.isEmpty
            || presentation.state != .idle || isSending
    }

    func submitDraft() {
        guard !isSending, let message = CoreInputCommit.consume(&draft) else { return }
        commitInput(message, inputModality: .text)
    }

    /// Stops the one active foreground turn through the same local and PID1
    /// cancellation fence used by voice barge-in. This is deliberately not a
    /// second cancellation path: the UI closes immediately, then `onBargeIn`
    /// cancels the exact backend turn at its next safe boundary.
    func stopCurrentTurn() {
        guard isSending || voiceState == .processing || voiceState == .speaking
            || isSpeechStreamActive else { return }
        _ = interruptActiveOutputForVoiceCapture()
        onInteractionChanged?()
    }

    private func commitInput(_ message: String, inputModality: InputModality) {
        // This is the single user-turn commit boundary. Clear the visible
        // buffer here as well as in the input adapter so typed, dictated, and
        // future native input paths cannot leave submitted text behind.
        draft = ""
        // SwiftUI's focused TextField can retain its shared AppKit field
        // editor for one render pass after an onSubmit mutation. Re-key the
        // editor at the same atomic commit boundary so sent text disappears
        // immediately in both typed and dictated turns.
        composerRevision &+= 1
        // Commit is atomic from the user's perspective. Stop recognition and
        // move out of `.listening` before yielding the MainActor so a late
        // partial result cannot repopulate the cleared composer.
        voiceTranscript = ""
        pendingInputModality = inputModality
        if interactionMode == .voice {
            if let voiceCaptureStartedAt {
                pendingVoiceInputMetrics.captureDurationMS = Self.milliseconds(
                    ProcessInfo.processInfo.systemUptime - voiceCaptureStartedAt
                )
            }
            voiceRequestGeneration += 1
            voiceState = .processing
            voiceSession.stopListening()
        }
        if surfaceMode == .commandCenter {
            messages.append(CoreChatMessage(role: .user, text: message))
        } else {
            isComposerPresented = false
        }
        isSending = true
        if interactionMode == .voice {
            speechStreamBuffer = CoreSpeechStreamBuffer()
            isSpeechStreamActive = false
        }
        onInteractionChanged?()
        onSubmitMessage?(message)
    }

    func recordActivity(title: String, detail: String? = nil, status: CoreActivityItem.Status) {
        if let runningIndex = activityItems.lastIndex(where: {
            $0.title == title && $0.status == .running
        }) {
            let running = activityItems[runningIndex]
            activityItems[runningIndex] = CoreActivityItem(
                id: running.id,
                title: title,
                detail: detail ?? running.detail,
                status: status,
                createdAt: running.createdAt
            )
        } else {
            activityItems.append(CoreActivityItem(title: title, detail: detail, status: status))
            if activityItems.count > 24 {
                activityItems.removeFirst(activityItems.count - 24)
            }
        }
        onInteractionChanged?()
    }

    func beginMissionActivity(id: String, title: String, objective: String?) {
        upsertMissionActivity(
            id: id,
            title: title,
            objective: objective,
            progress: nil,
            status: .running,
            step: nil
        )
    }

    func recordMissionActivity(
        id: String,
        title: String,
        objective: String? = nil,
        progress: Double? = nil,
        stepTitle: String? = nil,
        stepDetail: String? = nil,
        stepStatus: CoreActivityItem.Status = .running,
        status: CoreMissionActivity.Status = .running
    ) {
        let step = stepTitle.map {
            CoreActivityItem(title: $0, detail: stepDetail, status: stepStatus)
        }
        upsertMissionActivity(
            id: id,
            title: title,
            objective: objective,
            progress: progress,
            status: status,
            step: step
        )
    }

    func dismissMissionActivity(id: String) {
        missionDismissalTasks[id]?.cancel()
        missionDismissalTasks[id] = nil
        missionActivities.removeAll { $0.id == id }
        onMissionActivitiesChanged?()
        onInteractionChanged?()
    }

    private func upsertMissionActivity(
        id: String,
        title: String,
        objective: String?,
        progress: Double?,
        status: CoreMissionActivity.Status,
        step: CoreActivityItem?
    ) {
        var steps = missionActivities.first(where: { $0.id == id })?.steps ?? []
        if let step {
            if let index = steps.lastIndex(where: { $0.title == step.title && $0.status == .running }) {
                let running = steps[index]
                steps[index] = CoreActivityItem(
                    id: running.id,
                    title: step.title,
                    detail: step.detail ?? running.detail,
                    status: step.status,
                    createdAt: running.createdAt
                )
            } else {
                steps.append(step)
            }
            if steps.count > 8 {
                steps.removeFirst(steps.count - 8)
            }
        }

        let existing = missionActivities.first(where: { $0.id == id })
        let resolvedTitle = status == .running ? (existing?.title ?? title) : title
        let activity = CoreMissionActivity(
            id: id,
            title: resolvedTitle,
            objective: objective ?? existing?.objective,
            progress: progress ?? existing?.progress,
            status: status,
            steps: steps,
            updatedAt: Date()
        )
        if let index = missionActivities.firstIndex(where: { $0.id == id }) {
            missionActivities[index] = activity
        } else {
            missionActivities.append(activity)
        }
        missionActivities.sort { lhs, rhs in
            if lhs.status == .running, rhs.status != .running { return true }
            if lhs.status != .running, rhs.status == .running { return false }
            return lhs.updatedAt > rhs.updatedAt
        }
        if missionActivities.count > 4 {
            missionActivities.removeLast(missionActivities.count - 4)
        }
        missionDismissalTasks[id]?.cancel()
        missionDismissalTasks[id] = nil
        // Activity cards are a transient surface, not the mission itself.
        // Fresh progress continually renews a running card; once the stream is
        // quiet it gets out of the user's way without cancelling any work.
        let dismissalDelay: Duration = status == .running ? .seconds(15) : .seconds(8)
        missionDismissalTasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: dismissalDelay)
            guard !Task.isCancelled else { return }
            self?.dismissMissionActivity(id: id)
        }
        onMissionActivitiesChanged?()
        onInteractionChanged?()
    }

    func updateLiveCoreOutput(_ text: String, append: Bool) {
        // Once the durable Core message closes the turn, trailing transport
        // frames are stale. They must not repopulate the transcript or speech
        // queue after the response has already been committed.
        guard isSending else { return }
        liveCoreOutput = append ? liveCoreOutput + text : text
        if append, !text.isEmpty, firstStreamTokenAt == nil {
            firstStreamTokenAt = ProcessInfo.processInfo.systemUptime
        }
        if append, !text.isEmpty, var latencyTracker {
            let changed = latencyTracker.markFirstToken(at: ProcessInfo.processInfo.systemUptime)
            self.latencyTracker = latencyTracker
            if changed { onLatencySnapshot?(latencyTracker.snapshot) }
        }
        if interactionMode == .voice, isSending, append {
            let sentences = speechStreamBuffer.append(text)
            if !sentences.isEmpty {
                beginStreamingSpeechIfNeeded()
                sentences.forEach(voiceSession.enqueueSpeech)
            }
        }
        onInteractionChanged?()
    }

    func recordRunPerformance(_ token: CoreTokenFrame) {
        guard
            let usage = token.usage,
            let generation = token.generation,
            let promptTokens = usage.promptTokens,
            let completionTokens = usage.completionTokens
        else { return }
        let completedAt = ProcessInfo.processInfo.systemUptime
        let decodeSeconds = firstStreamTokenAt.map { max(0, completedAt - $0) }
        let performance = CoreRunPerformance(
            model: generation.model,
            promptTokens: promptTokens,
            cachedPromptTokens: usage.promptTokensDetails?.cachedTokens,
            completionTokens: completionTokens,
            completionTokensPerSecond: decodeSeconds.flatMap { duration in
                duration > 0 ? Double(completionTokens) / duration : nil
            },
            firstTokenMS: firstStreamTokenAt.flatMap { first in
                turnStartedAt.map { max(0, first - $0) * 1_000 }
            },
            modelLatencyMS: generation.latencyMS
        )
        lastRunPerformance = performance
        onRunPerformance?(performance)
        onInteractionChanged?()
    }

    func clearLiveCoreOutput() {
        liveCoreOutput = ""
    }

    /// Retract a provisional assistant stream that Core rejected during
    /// verification or conversational review. Clearing only the text left
    /// NSSpeechSynthesizer speaking rejected prose while the repair round was
    /// already streaming, which made validation transitions sound like part of
    /// Core's answer.
    func discardStreamingResponse() {
        voiceSession.interruptSpeech()
        speechStreamBuffer = CoreSpeechStreamBuffer()
        isSpeechStreamActive = false
        liveCoreOutput = ""
        if interactionMode == .voice, isSending {
            voiceState = .processing
        }
        onInteractionChanged?()
    }

    func appendCoreMessage(_ text: String) {
        let output = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !output.isEmpty else { return }
        if !isSending, let last = messages.last, last.role == .core {
            let previous = Self.normalizedResponse(last.text)
            let incoming = Self.normalizedResponse(output)
            if previous == incoming || previous.contains(incoming) {
                return
            }
            if incoming.contains(previous) {
                messages[messages.count - 1] = CoreChatMessage(role: .core, text: output)
                return
            }
        }
        // Activity streams may replay earlier messages after reconnecting.
        // They remain useful conversation context, but only an output arriving
        // during the user's active request is eligible to speak.
        let shouldSpeak = interactionMode == .voice && isSending
        if shouldSpeak {
            reconcileCommittedSpeech(output)
        }
        if var latencyTracker {
            let changed = latencyTracker.markResponseCommitted(at: ProcessInfo.processInfo.systemUptime)
            self.latencyTracker = latencyTracker
            if changed { onLatencySnapshot?(latencyTracker.snapshot) }
        }
        messages.append(CoreChatMessage(role: .core, text: text))
        isSending = false
        liveCoreOutput = ""
        if !activityItems.contains(where: { $0.status == .running }) {
            apply(.idle)
        }
        if shouldSpeak {
            finishStreamingSpeech(fallback: output)
        } else {
            settleToIdle()
        }
        onInteractionChanged?()
    }

    /// Project a correlated terminal mission notification into the transcript
    /// and feed it through the same phrase-aware NSSpeech queue whenever spoken
    /// responses are enabled. Busy user/assistant turns defer speech instead of
    /// interrupting either side of the conversation.
    func appendDeferredCoreMessage(_ text: String, channel: String?) {
        let output = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !output.isEmpty else { return }
        if let last = messages.last, last.role == .core,
           Self.normalizedResponse(last.text) == Self.normalizedResponse(output) {
            return
        }
        // A background completion is not the terminal frame for any foreground
        // command currently in flight. Keep that command and its stream intact.
        messages.append(CoreChatMessage(role: .core, text: output))
        onInteractionChanged?()

        switch CoreDeferredSpeechPolicy.action(
            channel: channel,
            spokenResponsesEnabled: interactionMode == .voice,
            hasForegroundTurn: isSending,
            isListening: voiceState == .listening || voiceState == .requestingPermission,
            isProcessing: voiceState == .processing,
            isSpeaking: voiceState == .speaking || isSpeechStreamActive
        ) {
        case .silent:
            return
        case .speakNow:
            deferredSpeechQueue.enqueue(output)
            speakNextDeferredCompletionIfPossible()
        case .deferUntilIdle:
            deferredSpeechQueue.enqueue(output)
        }
    }

    @discardableResult
    private func speakNextDeferredCompletionIfPossible() -> Bool {
        guard interactionMode == .voice,
              !isSending,
              voiceState == .ready,
              !isSpeechStreamActive,
              !deferredSpeechQueue.isEmpty
        else { return false }
        guard let next = deferredSpeechQueue.dequeue() else { return false }
        speakDeferredCompletion(next)
        return true
    }

    private func speakDeferredCompletion(_ text: String) {
        speechStreamBuffer = CoreSpeechStreamBuffer()
        beginStreamingSpeechIfNeeded()
        voiceSession.enqueueSpeech(text)
        voiceSession.finishSpeechStream()
        isSpeechStreamActive = false
        onInteractionChanged?()
    }

    /// Replace an idle projection with the authoritative durable transcript.
    /// Reconciliation never speaks historical entries and never interrupts an
    /// active local turn; the live stream remains responsible for that turn.
    func restoreConversation(_ entries: [CoreHistoryEntry]) {
        guard !isSending else { return }
        let restored = entries.compactMap { entry -> CoreChatMessage? in
            let output = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !output.isEmpty else { return nil }
            let role: CoreChatMessage.Role
            switch entry.kind {
            case "you": role = .user
            case "core": role = .core
            default: role = .system
            }
            let createdAt = ISO8601DateFormatter().date(from: entry.at) ?? .distantPast
            return CoreChatMessage(sourceID: entry.id, role: role, text: output, createdAt: createdAt)
        }
        guard restored != messages else { return }
        messages = restored
        liveCoreOutput = ""
        onInteractionChanged?()
    }

    /// A committed message and the terminal token event are delivered over
    /// separate event envelopes. Either may arrive first. Append only the
    /// portion the incremental stream has not delivered, then let the existing
    /// speech queue finish once without restarting NSSpeechSynthesizer.
    func commitStreamingResponse(_ committedText: String?) {
        guard isSending, interactionMode == .voice else { return }
        let committed = committedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !committed.isEmpty else {
            finishStreamingSpeech(fallback: liveCoreOutput)
            return
        }
        reconcileCommittedSpeech(committed)
        finishStreamingSpeech(fallback: committed)
    }

    private func reconcileCommittedSpeech(_ committed: String) {
        guard let suffix = CoreCommittedStream.unseenSuffix(
            streamed: liveCoreOutput,
            committed: committed
        ), !suffix.isEmpty else { return }

        let sentences = speechStreamBuffer.append(suffix)
        if !sentences.isEmpty {
            beginStreamingSpeechIfNeeded()
            sentences.forEach(voiceSession.enqueueSpeech)
        }
        liveCoreOutput += suffix
    }

    func finishMessage(with presentation: IslandPresentation) {
        isSending = false
        liveCoreOutput = ""
        if surfaceMode == .commandCenter, let detail = presentation.detail {
            let role: CoreChatMessage.Role = presentation.state == .failure ? .system : .core
            if messages.last?.role != role || messages.last?.text != detail {
                messages.append(CoreChatMessage(role: role, text: detail))
            }
        }
        apply(presentation)
        if var latencyTracker {
            let changed = latencyTracker.markResponseCommitted(at: ProcessInfo.processInfo.systemUptime)
            self.latencyTracker = latencyTracker
            if changed { onLatencySnapshot?(latencyTracker.snapshot) }
        }
        if interactionMode == .voice, let output = presentation.detail, !output.isEmpty {
            finishStreamingSpeech(fallback: output)
        } else {
            settleToIdle()
        }
        onInteractionChanged?()
    }

    private func settleToIdle(after delay: Duration = .seconds(1.6)) {
        idleSettlementTask?.cancel()
        idleSettlementTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard
                !Task.isCancelled,
                let self,
                !isSending,
                voiceState != .listening,
                voiceState != .processing,
                voiceState != .speaking
            else { return }
            apply(.idle)
        }
    }

    private func beginStreamingSpeechIfNeeded() {
        guard !isSpeechStreamActive else { return }
        isSpeechStreamActive = true
        voiceRequestGeneration += 1
        voiceTranscript = ""
        voiceState = .speaking
        voiceSession.beginSpeechStream()
        if handsFreeVoiceEnabled {
            do {
                try voiceSession.startBargeInMonitoring()
            } catch {
                // Duplex monitoring is additive. A route that cannot enable
                // voice processing must not suppress Core's spoken response;
                // explicit Option/microphone interruption remains available.
                NSLog("Core duplex barge-in monitor unavailable: %@", error.localizedDescription)
            }
        }
        // Speaking is a live audio dimension, not a replacement for Core's
        // operational state. The current idle/thinking/executing/repairing
        // presentation remains visible while the independent voice field
        // reacts to the speech stream.
    }

    private func finishStreamingSpeech(fallback: String) {
        // A command has two completion signals: its SSE core_message and the
        // HTTP response. Once queued speech is playing, the latter must never
        // restart NSSpeechSynthesizer and truncate the current sentence.
        guard isSpeechStreamActive || voiceState != .speaking else { return }
        let wasAlreadyStreaming = isSpeechStreamActive
        let remainder = speechStreamBuffer.finish()
        if let remainder {
            beginStreamingSpeechIfNeeded()
            voiceSession.enqueueSpeech(remainder)
        } else if !wasAlreadyStreaming {
            beginStreamingSpeechIfNeeded()
            voiceSession.enqueueSpeech(fallback)
        }
        voiceSession.finishSpeechStream()
        isSpeechStreamActive = false
        onInteractionChanged?()
    }

    private static func normalizedResponse(_ value: String) -> String {
        value
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static func milliseconds(_ duration: TimeInterval) -> Int {
        max(0, Int((duration * 1_000).rounded()))
    }

    func dismissCommandCenter() {
        onDismissCommandCenter?()
    }

    func minimizeCommandCenter() {
        onMinimizeCommandCenter?()
    }

    func toggleCommandCenterFullscreen() {
        onToggleCommandCenterFullscreen?()
    }

    func respondToApproval(_ approved: Bool) {
        onApproval?(approved)
        apply(IslandPresentation(
            state: approved ? .executing : .idle,
            title: approved ? "Approved" : "Dismissed",
            detail: approved ? "Core is continuing" : "No action was taken"
        ))
    }

    func modifyApproval() {
        onModifyApproval?()
        apply(IslandPresentation(
            state: .proposing,
            title: "Modify the plan",
            detail: "Core is waiting for your changes"
        ))
    }

    func acceptDroppedFiles(_ urls: [URL]) -> Bool {
        guard let first = urls.first else { return false }
        apply(IslandPresentation(
            state: .executing,
            title: "Added to Core",
            detail: urls.count == 1 ? first.lastPathComponent : "\(urls.count) files"
        ))
        return true
    }

    func seedConversationPreview() {
        messages = [
            CoreChatMessage(role: .user, text: "Polish the Core animation and show me what is happening."),
            CoreChatMessage(role: .core, text: "I’m refining the liquid morph, validating the native build, and keeping the interaction reversible."),
        ]
        activityItems = [
            CoreActivityItem(title: "Inspecting SwiftUI geometry", detail: "Core", status: .complete),
            CoreActivityItem(title: "Building release candidate", detail: "Swift", status: .running),
        ]
        liveCoreOutput = "The live activity stream is connected."
        isSending = true
        apply(Self.demoPresentation(for: .executing))
        onInteractionChanged?()
    }

    func seedVoicePreview() {
        interactionMode = .voice
        voiceState = .ready
        voiceTranscript = ""
        onInteractionChanged?()
    }

    /// Deterministic visual acceptance uses the same voice-state projection as
    /// the live microphone and speech pipeline. It does not forge a competing
    /// operational presentation.
    func seedCanonicalVoicePreview(_ state: IslandState) {
        guard state == .listening || state == .speaking else { return }
        interactionMode = .voice
        voiceState = state == .listening ? .listening : .speaking
        speechSignal = .preview
        voiceTranscript = state == .listening ? "Listening" : "Speaking"
        onInteractionChanged?()
    }

    func seedSpeechSignalPreview() {
        speechSignal = .preview
    }

    static func demoPresentation(for state: IslandState) -> IslandPresentation {
        switch state {
        case .idle: .idle
        case .listening: IslandPresentation(state: .listening, title: "Listening", detail: "Ask Core anything")
        case .thinking: IslandPresentation(state: .thinking, title: "Thinking", detail: "Understanding the objective")
        case .proposing: IslandPresentation(state: .proposing, title: "Proposing", detail: "Forming the next action")
        case .awaitingApproval: IslandPresentation(state: .awaitingApproval, title: "Awaiting approval", detail: "Review the proposed action")
        case .executing: IslandPresentation(
            state: .executing,
            title: "Executing",
            detail: "Carrying out the action",
            progress: 0.64
        )
        case .complete: IslandPresentation(state: .complete, title: "Complete", detail: "The action finished")
        case .speaking: IslandPresentation(state: .speaking, title: "Core", detail: "Speaking")
        case .failure: IslandPresentation(state: .failure, title: "Repairing", detail: "Core is diagnosing the failure")
        }
    }
}
