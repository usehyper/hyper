import AppKit
import CoreIslandKit

@MainActor
final class DisplayCoordinator {
    private static let preferredDisplayIDKey = "core.preferredDisplayID"
    private var panels: [UInt32: IslandPanelController] = [:]
    private(set) var presentation: IslandPresentation = .idle
    private var ambientActivitySurfaces: [IslandActivitySurface] = []
    private var ambientCollapseTask: Task<Void, Never>?
    private let defaults: UserDefaults
    nonisolated(unsafe) private var screenObserver: NSObjectProtocol?

    var onDisplaysChanged: (() -> Void)?
    var onSubmitMessage: ((String) -> Void)? {
        didSet { panels.values.forEach(configure) }
    }
    var onBargeIn: (() -> Void)? {
        didSet { panels.values.forEach(configure) }
    }
    var onMediaPlaybackCommand: ((MediaPlaybackCommand) -> Void)? {
        didSet { panels.values.forEach(configure) }
    }
    var onLatencySnapshot: ((CoreTurnLatencySnapshot) -> Void)? {
        didSet { panels.values.forEach(configure) }
    }
    var onRunPerformance: ((CoreRunPerformance) -> Void)? {
        didSet { panels.values.forEach(configure) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reconcile()
                self?.onDisplaysChanged?()
            }
        }
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    func start() {
        reconcile()
    }

    func apply(_ presentation: IslandPresentation) {
        self.presentation = presentation
        panels.values.forEach { $0.apply(presentation) }
    }

    func setAmbientActivitySurfaces(_ surfaces: [IslandActivitySurface]) {
        guard surfaces != ambientActivitySurfaces else { return }
        ambientCollapseTask?.cancel()
        ambientActivitySurfaces = surfaces
        panels.values.forEach { $0.model.setAmbientActivitySurfaces(surfaces) }

        guard !surfaces.isEmpty else { return }
        // Ambient app activity expands briefly, then yields to the compact
        // notch even when playback continues. The live surface remains in the
        // model and expands again on the next meaningful track/state change.
        ambientCollapseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            self.ambientActivitySurfaces = self.ambientActivitySurfaces.map { surface in
                var metadata = surface.metadata
                metadata["display_mode"] = "compact"
                return IslandActivitySurface(
                    id: surface.id,
                    app: surface.app,
                    title: surface.title,
                    detail: surface.detail,
                    metadata: metadata
                )
            }
            self.panels.values.forEach {
                $0.model.setAmbientActivitySurfaces(self.ambientActivitySurfaces)
            }
        }
    }

    func refreshInterfacePreferences() {
        panels.values.forEach { $0.model.refreshInterfacePreferences() }
    }

    func setHandsFreeVoiceEnabled(_ enabled: Bool) {
        panels.values.forEach { $0.model.setHandsFreeVoiceEnabled(enabled) }
    }

    func setSpokenResponsesEnabled(_ enabled: Bool) {
        panels.values.forEach { $0.model.setSpokenResponsesEnabled(enabled) }
    }

    func finishMessage(with presentation: IslandPresentation) {
        self.presentation = presentation
        panels.values.forEach { $0.model.finishMessage(with: presentation) }
    }

    func presentComposer() {
        panels.values.first?.model.presentComposer()
    }

    func beginVoiceConversation() {
        panels.values.first?.model.beginVoiceConversation()
    }

    func resumeHandsFreeIfNeeded() {
        panels.values.first?.model.resumeHandsFreeIfNeeded()
    }

    func beginPressToTalk() {
        guard let model = panels.values.first?.model else { return }
        model.beginPressToTalk()
    }

    func endPressToTalk() {
        panels.values.first?.model.endPressToTalk()
    }

    func seedConversationPreview() {
        panels.values.first?.model.seedConversationPreview()
    }

    func seedVoicePreview() {
        panels.values.first?.model.seedVoicePreview()
    }

    func seedSpeechSignalPreview() {
        panels.values.first?.model.seedSpeechSignalPreview()
    }

    func seedCanonicalVoicePreview(_ state: IslandState) {
        panels.values.forEach { $0.model.seedCanonicalVoicePreview(state) }
    }

    func recordActivity(title: String, detail: String? = nil, status: CoreActivityItem.Status) {
        panels.values.forEach { $0.model.recordActivity(title: title, detail: detail, status: status) }
    }

    func beginMissionActivity(id: String, title: String, objective: String?) {
        panels.values.forEach {
            $0.model.beginMissionActivity(id: id, title: title, objective: objective)
        }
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
        panels.values.forEach {
            $0.model.recordMissionActivity(
                id: id,
                title: title,
                objective: objective,
                progress: progress,
                stepTitle: stepTitle,
                stepDetail: stepDetail,
                stepStatus: stepStatus,
                status: status
            )
        }
    }

    func updateLiveCoreOutput(_ text: String, append: Bool) {
        panels.values.forEach { $0.model.updateLiveCoreOutput(text, append: append) }
    }

    func clearLiveCoreOutput() {
        panels.values.forEach { $0.model.clearLiveCoreOutput() }
    }

    func discardStreamingResponse() {
        panels.values.forEach { $0.model.discardStreamingResponse() }
    }

    func recordRunPerformance(_ token: CoreTokenFrame) {
        panels.values.forEach { $0.model.recordRunPerformance(token) }
    }

    func commitStreamingResponse(_ text: String?) {
        panels.values.forEach { $0.model.commitStreamingResponse(text) }
    }

    func beginLatencyTurn(turnID: String) {
        panels.values.forEach { $0.model.beginLatencyTurn(turnID: turnID) }
    }

    func appendCoreMessage(_ text: String) {
        panels.values.forEach { $0.model.appendCoreMessage(text) }
    }

    func appendDeferredCoreMessage(_ text: String, channel: String?) {
        panels.values.forEach { $0.model.appendDeferredCoreMessage(text, channel: channel) }
    }

    func restoreConversation(_ entries: [CoreHistoryEntry]) {
        panels.values.forEach { $0.model.restoreConversation(entries) }
    }

    func toggleCommandCenter() {
        panels.values.first?.toggleCommandCenter()
    }

    func displays() -> [(id: UInt32, name: String, enabled: Bool)] {
        guard let screen = preferredScreen() else { return [] }
        return [(screen.coreDisplayID, screen.localizedName, true)]
    }

    func activeDisplayMode() -> String {
        guard let screen = preferredScreen() else { return "No display" }
        return screen.isBuiltInDisplay ? "Built-in notch" : "External simulated notch"
    }

    func setEnabled(_ enabled: Bool, for displayID: UInt32) {
        defaults.set(enabled, forKey: preferenceKey(displayID))
        reconcile()
    }

    func isEnabled(_ displayID: UInt32) -> Bool {
        let key = preferenceKey(displayID)
        return defaults.object(forKey: key) == nil ? true : defaults.bool(forKey: key)
    }

    private func reconcile() {
        guard let target = preferredScreen() else {
            panels.values.forEach { $0.close() }
            panels.removeAll()
            return
        }
        let targetID = target.coreDisplayID
        let interaction = panels.values.first.map {
            (draft: $0.model.draft, composerPresented: $0.model.isComposerPresented)
        }

        for (displayID, panel) in panels where displayID != targetID {
            panel.close()
            panels.removeValue(forKey: displayID)
        }

        if let panel = panels[targetID] {
            panel.update(screen: target)
        } else {
            let panel = IslandPanelController(
                screen: target,
                presentation: presentation
            )
            configure(panel)
            panel.model.setAmbientActivitySurfaces(ambientActivitySurfaces)
            panels[targetID] = panel
            if let interaction {
                panel.model.draft = interaction.draft
                if interaction.composerPresented {
                    panel.model.presentComposer()
                }
            }
        }
    }

    private func configure(_ panel: IslandPanelController) {
        panel.model.onSubmitMessage = onSubmitMessage
        panel.model.onBargeIn = onBargeIn
        panel.model.onMediaPlaybackCommand = onMediaPlaybackCommand
        panel.model.onLatencySnapshot = onLatencySnapshot
        panel.model.onRunPerformance = onRunPerformance
        panel.onRequestDisplayMove = { [weak self] displayID in
            guard let self,
                  NSScreen.screens.contains(where: { $0.coreDisplayID == displayID })
            else { return }
            self.defaults.set(Int(displayID), forKey: Self.preferredDisplayIDKey)
            self.reconcile()
            self.onDisplaysChanged?()
        }
    }

    private func preferredScreen() -> NSScreen? {
        if
            let rawDisplayID = ProcessInfo.processInfo.environment["CORE_ISLAND_DISPLAY_ID"],
            let displayID = UInt32(rawDisplayID),
            let selected = NSScreen.screens.first(where: { $0.coreDisplayID == displayID })
        {
            return selected
        }
        if ProcessInfo.processInfo.environment["CORE_ISLAND_DISPLAY"] == "external" {
            return NSScreen.screens.first(where: { !$0.isBuiltInDisplay })
                ?? NSScreen.main
                ?? NSScreen.screens.first
        }
        if let savedDisplayID = defaults.object(forKey: Self.preferredDisplayIDKey) as? NSNumber,
           let selected = NSScreen.screens.first(where: { $0.coreDisplayID == savedDisplayID.uint32Value }) {
            return selected
        }
        return NSScreen.screens.first(where: \.isBuiltInDisplay)
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func preferenceKey(_ displayID: UInt32) -> String {
        "display.\(displayID).enabled"
    }
}
