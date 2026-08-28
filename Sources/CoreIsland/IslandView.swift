import AppKit
import CoreIslandKit
import SwiftUI
import UniformTypeIdentifiers

private struct CommandCenterTrafficLights: View {
    let close: () -> Void
    let minimize: () -> Void
    let fullscreen: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            trafficLight(color: Color(red: 1, green: 0.37, blue: 0.34), symbol: "xmark", action: close)
                .accessibilityLabel("Close Core")
            trafficLight(color: Color(red: 1, green: 0.74, blue: 0.18), symbol: "minus", action: minimize)
                .accessibilityLabel("Minimize Core")
            trafficLight(color: Color(red: 0.16, green: 0.78, blue: 0.25), symbol: "arrow.up.left.and.arrow.down.right", action: fullscreen)
                .accessibilityLabel("Toggle full screen")
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private func trafficLight(color: Color, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle().fill(color)
                if hovering {
                    Image(systemName: symbol)
                        .font(.system(size: 6.5, weight: .black))
                        .foregroundStyle(.black.opacity(0.58))
                }
            }
            .frame(width: 12, height: 12)
        }
        .buttonStyle(.plain)
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandViewModel
    let placement: IslandPlacement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var contentVisible = true
    @State private var signalVisible = true
    @State private var fenceVisible = true
    @State private var surfaceScale = CGSize(width: 1, height: 1)
    @State private var revealTask: Task<Void, Never>?
    @State private var signalTask: Task<Void, Never>?
    @State private var fenceTask: Task<Void, Never>?
    @State private var surfaceTask: Task<Void, Never>?
    @State private var voiceVisibilityTask: Task<Void, Never>?
    @State private var voiceSignalEngaged = false
    @State private var applicationWingProgress: CGFloat = 0
    @FocusState private var composerFocused: Bool

    private var presentation: IslandPresentation { model.presentation }
    /// Voice is a live dimension over Core's operational state. When no
    /// mission owns the surface, listening and speaking become the visible
    /// notch state instead of being rewritten to the idle presence dot.
    private var visualState: IslandState {
        if presentation.state == .idle, let activeVoiceSignal {
            return activeVoiceSignal
        }
        return presentation.state
    }

    private var expanded: Bool {
        model.surfaceMode == .notch
            && (visualState != .idle || hasExpandedActivitySurfaces)
    }

    private var hasExpandedActivitySurfaces: Bool {
        presentation.presentationFamily == .expanded
    }

    private var isCollapsedIdle: Bool {
        false
    }

    private var hasDetachedSpotifyWing: Bool {
        guard IslandMotion.appActivityEnabled else { return false }
        return presentation.activitySurfaces.contains { surface in
            surface.app.localizedCaseInsensitiveContains("spotify")
                || surface.metadata.values.contains {
                    $0.localizedCaseInsensitiveContains("spotify")
                }
        }
    }

    private var activeVoiceSignal: IslandState? {
        switch model.voiceState {
        case .listening:
            .listening
        case .speaking:
            .speaking
        default:
            nil
        }
    }

    /// Hands-free capture remains armed while the idle notch is visually
    /// absent. Only audible microphone energy or active speech playback may
    /// reveal the voice material from that collapsed state.
    private var shouldRenderVoiceSignal: Bool {
        guard IslandMotion.voiceReactiveMotionEnabled else { return false }
        guard model.surfaceMode != .transitOrb,
              let activeVoiceSignal
        else { return false }

        if activeVoiceSignal == .speaking { return true }
        if model.surfaceMode == .commandCenter { return true }
        if !isCollapsedIdle { return true }
        return voiceSignalEngaged
    }

    var body: some View {
        islandSurface
            .scaleEffect(
                x: surfaceScale.width,
                y: surfaceScale.height,
                anchor: .top
            )
            // Keep the transparent corner hit zones interactive in command
            // center mode even though the visible liquid surface is rounded.
            .contentShape(model.surfaceMode == .commandCenter ? AnyShape(Rectangle()) : islandShape, eoFill: true)
            .dropDestination(for: URL.self) { urls, _ in model.acceptDroppedFiles(urls) }
            .onHover {
                hovering = $0
                model.setIdleHovering($0)
            }
            .onChange(of: model.surfaceMode) { _, mode in
                if mode == .commandCenter {
                    DispatchQueue.main.async { composerFocused = true }
                }
                choreographContentChange(includeSurface: false)
            }
            .onChange(of: model.composerRevision) { _, _ in
                guard model.surfaceMode == .commandCenter,
                      model.interactionMode == .text
                else { return }
                // AppKit's shared field editor can retain the submitted value
                // while a focused SwiftUI TextField is being re-keyed. Resign
                // it for one render pass so the cleared model value is what
                // the user sees immediately after every commit.
                composerFocused = false
                DispatchQueue.main.async { composerFocused = true }
            }
            .onAppear {
                updateVoiceSignalEngagement()
                applicationWingProgress = hasDetachedSpotifyWing ? 1 : 0
            }
            .onDisappear {
                voiceVisibilityTask?.cancel()
            }
            .onChange(of: model.voiceState) { _, _ in
                updateVoiceSignalEngagement()
                if model.surfaceMode == .notch {
                    choreographContentChange()
                }
            }
            .onChange(of: model.speechSignal) { _, _ in
                updateVoiceSignalEngagement()
            }
            .onChange(of: presentation.state) { _, _ in
                if model.surfaceMode == .notch {
                    choreographContentChange()
                }
            }
            .onChange(of: hasDetachedSpotifyWing) { _, isPresent in
                withAnimation(reduceMotion ? .linear(duration: 0.01) : IslandMotion.applicationWing) {
                    applicationWingProgress = isPresent ? 1 : 0
                }
            }
            .onChange(of: model.interfaceRevision) { _, _ in
                choreographContentChange(includeSurface: false)
            }
            .onExitCommand {
                switch model.surfaceMode {
                case .edgeDock, .transitOrb, .commandCenter:
                    model.dismissCommandCenter()
                case .notch:
                    break
                }
            }
            .animation(stateAnimation, value: visualState)
            .animation(surfaceModeAnimation, value: model.surfaceMode)
            .animation(IslandMotion.hover, value: hovering)
            .preferredColorScheme(preferredColorScheme)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Core status: \(presentation.title)")
    }

    private var islandSurface: some View {
        ZStack(alignment: .top) {
            signalLayer
            contentLayer
        }
        // The island is one continuous hardware-black surface in every state.
        // State color is reserved for foreground signals inside that surface.
        .background(isCollapsedIdle ? Color.clear : Color(red: 0, green: 0, blue: 0))
        .overlay(alignment: .bottom) {
            // Voice is an orthogonal live signal, not an operational state.
            // Keep the color field alive over idle, thinking, executing,
            // repairing, or completion whenever audio is actually flowing.
            if shouldRenderVoiceSignal {
                voiceReactiveFullSurface
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.opacity)
            }
        }
        .animation(
            shouldRenderVoiceSignal ? IslandMotion.voiceEngage : IslandMotion.voiceRelease,
            value: shouldRenderVoiceSignal
        )
        // Clip after the voice material is composited. Blur and screen-blended
        // light must never escape through the island's rounded shoulders.
        .clipShape(islandShape, style: FillStyle(eoFill: true))
        .overlay {
            if model.surfaceMode != .notch {
                effectFenceLayer
            }
        }
        .overlay {
            if (model.surfaceMode == .notch || model.surfaceMode == .edgeDock),
               !hasExpandedActivitySurfaces {
                WindowPointerTrackingView(
                    cursor: .openHand,
                    onBegan: model.beginSurfaceDrag,
                    onChanged: model.updateSurfaceDrag,
                    onEnded: model.endSurfaceDrag,
                    onClicked: model.presentComposer
                )
                .contentShape(islandShape)
                .clipShape(islandShape, style: FillStyle(eoFill: true))
                .accessibilityLabel("New message to Core")
            }
        }
    }

    private var signalLayer: some View {
        ZStack {
            isCollapsedIdle ? Color.clear : Color.black

            // Every operational state keeps its own motion language while the
            // independent live-audio field composites above it.
            if model.surfaceMode == .notch,
               presentation.state != .idle,
               !usesCanonicalStateMotion {
                StateSignalField(
                    state: presentation.state,
                    reduceMotion: reduceMotion,
                    layout: .surface,
                    speechSignal: model.speechSignal
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
            .opacity(signalVisible ? 1 : 0)
            .scaleEffect(
                x: signalVisible ? 1 : IslandMotion.hiddenSignalScale,
                y: 1,
                anchor: .center
            )
    }

    @ViewBuilder
    private var voiceReactiveFullSurface: some View {
        if model.surfaceMode == .notch {
            CoreNotchStateVisual(
                state: activeVoiceSignal ?? .speaking,
                speechSignal: model.speechSignal,
                replayID: model.interfaceRevision,
                splitByHardwareNotch: {
                    if case .builtInNotch = placement { return true }
                    return false
                }(),
                hardwareNotchWidth: placement.notchWidth
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Expanded chat must remain readable and interactive. Keep the
            // restrained voice edge treatment here; the full Sparkling Bloom
            // belongs exclusively to the compact notch surface.
            StateSignalField(
                state: .speaking,
                reduceMotion: reduceMotion,
                layout: .edgeGlow,
                speechSignal: model.speechSignal
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func updateVoiceSignalEngagement() {
        voiceVisibilityTask?.cancel()

        let isSpeaking = model.voiceState == .speaking
        let hasAudibleInput = model.voiceState == .listening
            && (model.speechSignal.presence >= 0.11 || model.speechSignal.level >= 0.13)

        if isSpeaking || hasAudibleInput {
            withAnimation(IslandMotion.voiceEngage) {
                voiceSignalEngaged = true
            }
            return
        }

        voiceVisibilityTask = Task { @MainActor in
            // Preserve the natural tail of a word while ensuring hands-free
            // silence does not leave a permanent glow outside the notch.
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled else { return }
            withAnimation(IslandMotion.voiceRelease) {
                voiceSignalEngaged = false
            }
        }
    }

    private var effectFenceLayer: some View {
        islandOutline
            .opacity(fenceVisible ? 1 : 0)
    }

    private var contentLayer: some View {
        VStack(spacing: 0) {
            if contentTopInset > 0 {
                Color.clear.frame(height: contentTopInset)
            }

            Group {
                switch model.surfaceMode {
                case .notch:
                    stateContent
                case .edgeDock:
                    edgeDockContent
                case .transitOrb:
                    transitOrbContent
                case .commandCenter:
                    composer
                }
            }
            .id(contentIdentity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(contentVisible ? 1 : 0)
            .scaleEffect(
                x: 1,
                y: contentVisible ? 1 : IslandMotion.hiddenContentScale,
                anchor: .top
            )
            .offset(y: contentVisible ? 0 : IslandMotion.hiddenContentOffset)
            .blur(radius: contentVisible || reduceMotion ? 0 : IslandMotion.hiddenContentBlur)
        }
    }

    private var stateAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : IslandMotion.surface
    }

    private var surfaceModeAnimation: Animation {
        reduceMotion
            ? .linear(duration: 0.06)
            : IslandMotion.surfaceMode
    }

    private var composer: some View {
        VStack(spacing: 0) {
            studioHeader
                .frame(height: 48)

            Rectangle()
                .fill(.white.opacity(0.08))
                .frame(height: 0.5)

            conversationContext
                .layoutPriority(1)
                .transition(.opacity)

            composerBar
                .frame(height: 78)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var preferredColorScheme: ColorScheme? {
        switch model.theme {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private var studioHeader: some View {
        HStack(spacing: 10) {
            CommandCenterTrafficLights(
                close: model.dismissCommandCenter,
                minimize: model.minimizeCommandCenter,
                fullscreen: model.toggleCommandCenterFullscreen
            )
            .padding(.leading, 15)

            NativeWindowDragView()
                .contentShape(Rectangle())

            Button(action: model.toggleCommandCenterPin) {
                Image(systemName: model.isCommandCenterPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(model.isCommandCenterPinned ? Color.white.opacity(0.92) : Color.white.opacity(0.46))
                    .frame(width: 27, height: 27)
            }
            .buttonStyle(.plain)
            .help(model.isCommandCenterPinned ? "Unpin Core" : "Keep Core open when focus changes")
            .accessibilityLabel(model.isCommandCenterPinned ? "Unpin Core" : "Pin Core")
        }
        .padding(.trailing, 12)
    }

    // Typography stays optically stable while content reflows inside the
    // command center. Activity never magnifies or resizes the outer surface.
    private var responsiveTextScale: CGFloat { 1 }

    private var composerBar: some View {
        HStack(spacing: 10) {
            TextField(
                "",
                text: $model.draft,
                prompt: Text(composerPlaceholder)
                    .foregroundStyle(Color.white.opacity(0.46))
            )
                .id(model.composerRevision)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
                .tint(.white)
                .environment(\.colorScheme, .dark)
                .frame(maxWidth: .infinity)
                .focused($composerFocused)
                .onSubmit { submitComposer() }

            Button(action: voiceAction) {
                Image(systemName: voiceActionSymbol)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(voiceActionIsActive ? Color.white : Color.white.opacity(0.08))
                    .foregroundStyle(voiceActionIsActive ? Color.black : Color.white.opacity(0.68))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(model.handsFreeVoiceEnabled ? "Disable hands-free microphone" : "Enable hands-free microphone. Hold Option for push-to-talk.")
            .accessibilityLabel(voiceActionAccessibilityLabel)

            Button(action: primaryComposerAction) {
                Image(systemName: model.isSending ? "stop.fill" : "arrow.up")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 32, height: 32)
                    .background(primaryComposerButtonEnabled ? Color.white : Color.white.opacity(0.08))
                    .foregroundStyle(primaryComposerButtonEnabled ? Color.black : Color.white.opacity(0.35))
                    .clipShape(Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(!primaryComposerButtonEnabled)
            .help(model.isSending ? "Stop Core" : "Send to Core")
            .accessibilityLabel(model.isSending ? "Stop Core" : "Send to Core")
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .frame(height: 52)
        .background(Color.white.opacity(0.055), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(Color.white.opacity(composerFocused ? 0.16 : 0.085), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
        .padding(.horizontal, 18)
        .animation(.easeOut(duration: 0.18), value: composerFocused)
        .animation(.easeOut(duration: 0.18), value: model.isSending)
    }

    private var primaryComposerButtonEnabled: Bool {
        model.isSending || !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func primaryComposerAction() {
        if model.isSending {
            model.stopCurrentTurn()
        } else {
            submitComposer()
        }
    }

    private var conversationContext: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let performance = model.lastRunPerformance {
                runPerformanceRow(performance)
                    .padding(.bottom, 12)
            }

            if conversationFeed.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("READY")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.26))
                    Text("What are we doing?")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.bottom, 8)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(conversationFeed.suffix(30)) { item in
                                conversationFeedRow(item)
                                    .id(item.id)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: conversationFeed.count) { _, _ in
                        guard let last = conversationFeed.last else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                    .onChange(of: model.liveCoreOutput.count) { _, _ in
                        guard let last = conversationFeed.last else { return }
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private func runPerformanceRow(_ performance: CoreRunPerformance) -> some View {
        HStack(spacing: 7) {
            Text(compactModelName(performance.model))
            Circle().frame(width: 2, height: 2)
            Text("\(performance.promptTokens.formatted()) IN")
            Text("/").foregroundStyle(.white.opacity(0.14))
            Text("\(performance.completionTokens.formatted()) OUT")
            Text("/").foregroundStyle(.white.opacity(0.14))
            Text(performance.completionTokensPerSecond.map { String(format: "%.1f TOK/S", $0) } ?? "— TOK/S")
            Spacer(minLength: 0)
            if let firstTokenMS = performance.firstTokenMS {
                Text("TTFT \(Int(firstTokenMS.rounded())) MS")
            }
        }
        .font(.system(size: 8, weight: .semibold, design: .monospaced))
        .tracking(0.65)
        .foregroundStyle(.white.opacity(0.30))
        .lineLimit(1)
        .accessibilityLabel(
            "\(performance.model), \(performance.promptTokens) input tokens, " +
            "\(performance.completionTokens) output tokens"
        )
    }

    private func compactModelName(_ model: String) -> String {
        model
            .replacingOccurrences(of: "-OBLITERATED", with: "", options: .caseInsensitive)
            .replacingOccurrences(
                of: #"-Q\d(?:_[A-Z])?(?:_[A-Z])?$"#,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
    }

    private func conversationMessage(_ message: CoreChatMessage) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Text(message.role == .user ? "YOU" : message.role == .core ? "CORE" : "SYSTEM")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(message.role == .user ? 0.30 : 0.50))
                .frame(width: 44, alignment: .leading)
            formattedMessage(message.text)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.white.opacity(message.role == .user ? 0.58 : 0.88))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func conversationFeedRow(_ item: ConversationFeedItem) -> some View {
        switch item {
        case .message(let message):
            conversationMessage(message)
        case .activity(let activity):
            HStack(spacing: 11) {
                Image(systemName: activitySymbol(activity.status))
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(activity.status == .failed ? 0.82 : 0.42))
                    .frame(width: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(activity.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.76))
                    if let detail = activity.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.36))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
        case .liveOutput(let text):
            HStack(alignment: .firstTextBaseline, spacing: 11) {
                Text("CORE")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.58))
                    .frame(width: 44, alignment: .leading)
                formattedMessage(text)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    private func activitySymbol(_ status: CoreActivityItem.Status) -> String {
        switch status {
        case .running: "arrow.right"
        case .complete: "checkmark"
        case .failed: "exclamationmark"
        }
    }

    private func formattedMessage(_ value: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: value, options: options) {
            return Text(attributed)
        }
        return Text(value)
    }

    private var conversationFeed: [ConversationFeedItem] {
        var feed = model.messages.map(ConversationFeedItem.message)
        feed.sort { $0.createdAt < $1.createdAt }
        if !model.liveCoreOutput.isEmpty {
            feed.append(.liveOutput(model.liveCoreOutput))
        }
        return feed
    }

    private var stateStatusLabel: String {
        return switch presentation.state {
        case .idle: presentation.activitySurfaces.isEmpty ? "AVAILABLE" : "ACTIVE"
        case .listening: "LISTENING"
        case .thinking: "THINKING"
        case .proposing: "PROPOSING"
        case .awaitingApproval: "AWAITING APPROVAL"
        case .executing: "WORKING"
        case .complete: "COMPLETE"
        case .speaking: "RESPONSE"
        case .failure: "ATTENTION"
        }
    }

    private var composerPlaceholder: String {
        switch model.voiceState {
        case .requestingPermission: "Preparing microphone…"
        case .listening: "Listening…"
        default: "Ask Core anything…"
        }
    }

    private func voiceAction() {
        if model.voiceState == .denied {
            model.openVoicePrivacySettings()
        } else {
            let shouldCollapseToNotch = !model.handsFreeVoiceEnabled && model.surfaceMode == .commandCenter
            model.toggleHandsFreeVoice()
            if shouldCollapseToNotch {
                model.minimizeCommandCenter()
            }
        }
    }

    private func submitComposer() {
        composerFocused = false
        model.submitDraft()
    }

    private var voiceActionSymbol: String {
        if model.voiceState == .denied { return "gearshape.fill" }
        return model.handsFreeVoiceEnabled ? "stop.fill" : "mic.fill"
    }

    private var voiceActionAccessibilityLabel: String {
        if model.voiceState == .denied { return "Open microphone privacy settings" }
        return model.handsFreeVoiceEnabled
            ? "Disable hands-free microphone"
            : "Enable hands-free microphone"
    }

    private var voiceActionIsActive: Bool {
        model.handsFreeVoiceEnabled
    }

    private var transitOrbContent: some View {
        Color.clear
    }

    private var edgeDockContent: some View {
        Circle()
            .fill(Color.white.opacity(0.92))
            .frame(width: 7, height: 7)
            .shadow(color: CorePalette.blue.opacity(0.85), radius: 8)
            .accessibilityHidden(true)
    }

    private var contentTopInset: CGFloat {
        guard model.surfaceMode == .notch, visualState != .idle else { return 0 }
        // Canonical cognitive motion lives in the menu-bar-height auxiliary
        // regions beside the physical camera housing. Pushing it below the
        // hardware notch consumed the entire production panel height and made
        // otherwise-correct Motion Lab states effectively invisible.
        if usesCanonicalStateMotion { return 0 }
        guard case .builtInNotch = placement else { return 0 }
        return placement.notchHeight + placement.contentClearance
    }

    private func choreographContentChange(includeSurface: Bool = true) {
        revealTask?.cancel()
        signalTask?.cancel()
        fenceTask?.cancel()
        surfaceTask?.cancel()

        if reduceMotion {
            contentVisible = true
            signalVisible = true
            fenceVisible = true
            surfaceScale = CGSize(width: 1, height: 1)
            return
        }

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            contentVisible = false
            signalVisible = false
            fenceVisible = false
            surfaceScale = includeSurface ? IslandMotion.anticipationScale : CGSize(width: 1, height: 1)
        }

        if includeSurface {
            surfaceTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(IslandMotion.anticipationDelay))
                guard !Task.isCancelled else { return }
                withAnimation(IslandMotion.surface) {
                    surfaceScale = CGSize(width: 1, height: 1)
                }
            }
        }

        signalTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(IslandMotion.signalDelay))
            guard !Task.isCancelled else { return }
            withAnimation(IslandMotion.signalReveal) {
                signalVisible = true
            }
        }

        revealTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(IslandMotion.contentDelay))
            guard !Task.isCancelled else { return }
            withAnimation(IslandMotion.contentReveal) {
                contentVisible = true
            }
        }

        fenceTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(IslandMotion.fenceDelay))
            guard !Task.isCancelled else { return }
            withAnimation(IslandMotion.fenceReveal) {
                fenceVisible = true
            }
        }
    }

    private var contentIdentity: String {
        model.surfaceMode == .commandCenter
            ? "commandCenter"
            : "\(model.surfaceMode)-\(visualState.rawValue)"
    }

    private var canOpenComposer: Bool {
        switch presentation.state {
        case .idle, .complete, .speaking, .failure:
            true
        default:
            false
        }
    }

    /// Every active cognitive state uses the same semantic Metal renderer in
    /// Motion Lab and in the production notch. App activity may share the
    /// surface, but it must never replace Core's current state language with a
    /// second icon, spinner, label, or completion implementation.
    private var usesCanonicalStateMotion: Bool {
        model.surfaceMode == .notch
    }

    @ViewBuilder
    private var stateContent: some View {
        compactTwoLaneContent
    }

    private var compactTwoLaneContent: some View {
        Group {
            if hasDetachedSpotifyWing || applicationWingProgress > 0.001 {
                GeometryReader { proxy in
                    let wingWidth = min(84, proxy.size.width * 0.32) * applicationWingProgress
                    let laneGap = min(12, proxy.size.width * 0.08) * applicationWingProgress
                    let coreWidth = max(0, proxy.size.width - wingWidth - laneGap)

                    ZStack(alignment: .topLeading) {
                        canonicalStateMotion(
                            visualState,
                            replayID: model.interfaceRevision,
                            splitByHardwareNotch: placement.isHardwareNotch,
                            hardwareNotchWidth: placement.notchWidth
                        )
                            .frame(width: coreWidth, height: proxy.size.height)

                        if wingWidth > 1 {
                            compactApplicationLane
                                .frame(width: wingWidth, height: proxy.size.height)
                                .offset(x: coreWidth + laneGap)
                                .opacity(applicationWingProgress)
                        }
                    }
                }
            } else {
                canonicalStateMotion(
                    visualState,
                    replayID: model.interfaceRevision,
                    splitByHardwareNotch: placement.isHardwareNotch,
                    hardwareNotchWidth: placement.notchWidth
                )
            }
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var compactApplicationLane: some View {
        if IslandMotion.appActivityEnabled,
           let surface = presentation.activitySurfaces.first {
            compactNotchActivity(surface)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func compactNotchActivity(_ surface: IslandActivitySurface) -> some View {
        compactMediaArtwork(surface, size: 34)
            .padding(.horizontal, 8)
            .accessibilityLabel("\(surface.app), \(surface.title)")
    }

    @ViewBuilder
    private func canonicalStateMotion(
        _ state: IslandState,
        replayID: Int,
        splitByHardwareNotch: Bool = false,
        hardwareNotchWidth: CGFloat = CoreEyesMetrics.hardwareGap
    ) -> some View {
        if shouldRenderVoiceSignal {
            // Live voice temporarily owns the complete notch. The underlying
            // operational state remains in the model and returns immediately
            // after the audio tail, avoiding overlapping state identities.
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            CoreNotchStateVisual(
                state: state,
                speechSignal: model.speechSignal,
                replayID: replayID,
                splitByHardwareNotch: splitByHardwareNotch,
                hardwareNotchWidth: hardwareNotchWidth
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity.combined(with: .scale(scale: 0.88)))
            .allowsHitTesting(false)
        }
    }

    /// Voice states follow live microphone or speech callbacks. Operational
    /// states retain a stable semantic energy instead of pretending to have
    /// audio input.
    private func productionSignalIntensity(for state: IslandState) -> Double {
        switch state {
        case .listening:
            min(1.55, 0.42 + model.speechSignal.level * 0.62 + model.speechSignal.presence * 0.46)
        case .speaking:
            min(1.55, 0.46 + model.speechSignal.level * 0.58 + model.speechSignal.presence * 0.52)
        case .idle:
            0.72
        case .thinking:
            0.92
        case .proposing:
            1.04
        case .awaitingApproval:
            0.78
        case .executing:
            1.22
        case .complete:
            1.08
        case .failure:
            0.94
        }
    }

    private func appSymbol(for app: String) -> String {
        let value = app.lowercased()
        if value.contains("xcode") || value.contains("terminal") { return "terminal.fill" }
        if value.contains("mail") { return "envelope.fill" }
        if value.contains("message") { return "message.fill" }
        if value.contains("note") { return "note.text" }
        if value.contains("photo") { return "photo.fill" }
        if value.contains("setting") || value.contains("preference") { return "gearshape.fill" }
        if value.contains("reminder") { return "checklist" }
        if value.contains("contact") { return "person.crop.circle.fill" }
        if value.contains("safari") { return "safari.fill" }
        if value.contains("finder") { return "folder.fill" }
        return "app.fill"
    }

    private func activityAppIcon(for surface: IslandActivitySurface) -> NSImage? {
        if
            let bundleID = surface.metadata["bundle_id"],
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.runningApplications.first {
            $0.localizedName?.caseInsensitiveCompare(surface.app) == .orderedSame
        }?.icon
    }

    private func compactMediaArtwork(_ surface: IslandActivitySurface, size: CGFloat) -> some View {
        Group {
            if let artwork = surface.metadata["artwork_url"],
               let url = URL(string: artwork),
               !artwork.isEmpty {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().interpolation(.high).scaledToFill()
                    } else {
                        Image(nsImage: AppBrandSVGIcon.spotify)
                            .resizable().interpolation(.high).scaledToFit()
                    }
                }
            } else if surface.app.lowercased().contains("spotify") {
                Image(nsImage: AppBrandSVGIcon.spotify)
                    .resizable().interpolation(.high).scaledToFit()
            } else if let appIcon = activityAppIcon(for: surface) {
                Image(nsImage: appIcon)
                    .resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: appSymbol(for: surface.app))
                    .resizable().scaledToFit()
                    .foregroundStyle(.white.opacity(0.78))
            }
        }
        .frame(width: size, height: size)
        .compositingGroup()
        .mask {
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
        }
    }

    private var cornerRadius: CGFloat {
        // The centered Studio surface is one stable rectangle. Voice,
        // tool, and cognitive states change its contents—not its silhouette.
        if model.surfaceMode == .commandCenter { return 22 }
        if model.surfaceMode == .edgeDock { return 29 }
        return switch presentation.state {
        case .idle:
            presentation.presentationFamily == .expanded ? 28 : 24
        case .awaitingApproval:
            30
        default:
            28
        }
    }

    private var islandShape: AnyShape {
        if model.surfaceMode == .notch {
            let hardware: (width: CGFloat, height: CGFloat) = switch placement {
            case .builtInNotch(let width, let height): (width, height)
            case .simulatedNotch: (0, 0)
            }
            return AnyShape(DetachedActivityNotchShape(
                phase: model.morphProgress,
                deformation: model.liquidDeformation,
                notchBottomRadius: cornerRadius,
                splitProgress: applicationWingProgress,
                hardwareWidth: hardware.width,
                hardwareHeight: hardware.height
            ))
        }
        return AnyShape(LiquidIslandShape(
            phase: model.surfaceMode == .edgeDock ? 1 : model.morphProgress,
            deformation: model.liquidDeformation,
            notchBottomRadius: cornerRadius
        ))
    }

    @ViewBuilder
    private var islandOutline: some View {
        islandShape
        .stroke(
            Color.white.opacity(
                (model.surfaceMode == .notch ? 0.035 : 0.085)
                    + Double(model.captureEdgeIntensity) * 0.48
            ),
            lineWidth: 0.6 + model.captureEdgeIntensity * 0.8
        )
        .shadow(
            color: .white.opacity(Double(model.captureEdgeIntensity) * 0.16),
            radius: model.captureEdgeIntensity * 5
        )
    }

}

private struct CoreVoiceOrb: View {
    let state: CoreVoiceState
    let speechSignal: CoreSpeechSignal
    let pressed: Bool
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let pulse = sin(time * pulseSpeed)
            let energy = visualEnergy(pulse: pulse)

            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.96))

                Circle()
                    .fill(
                        AngularGradient(
                            colors: [
                                CorePalette.blue,
                                CorePalette.cyan,
                                .white,
                                CorePalette.pink,
                                CorePalette.coral,
                                CorePalette.blue
                            ],
                            center: .center
                        )
                    )
                    .rotationEffect(.degrees(time * rotationSpeed))
                    .scaleEffect(x: 0.84 + energy * 0.16, y: 0.90 + energy * 0.10)
                    .blur(radius: blurRadius)
                    .blendMode(.screen)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [.white.opacity(0.92), CorePalette.cyan.opacity(0.34), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 18
                        )
                    )
                    .scaleEffect(0.52 + energy * 0.24)
                    .blendMode(.screen)

                Circle()
                    .strokeBorder(.white.opacity(pressed ? 0.56 : 0.18), lineWidth: 0.65)
            }
            .scaleEffect(pressed ? 0.91 : 1)
            .shadow(color: glowColor.opacity(0.42 + energy * 0.24), radius: 6 + energy * 5)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: pressed)
            .drawingGroup(opaque: false, colorMode: .extendedLinear)
        }
    }

    private func visualEnergy(pulse: Double) -> Double {
        switch state {
        case .off: 0.06
        case .ready: 0.14 + abs(pulse) * 0.05
        case .requestingPermission, .processing: 0.42 + abs(pulse) * 0.28
        case .listening: 0.50 + max(0, pulse) * 0.28
        case .speaking: min(1, 0.24 + speechSignal.level * 0.76)
        case .denied, .failure: 0.18 + abs(pulse) * 0.08
        }
    }

    private var pulseSpeed: Double {
        switch state {
        case .processing, .requestingPermission: 7.5
        case .listening: 4.8
        case .speaking: 10
        default: 1.7
        }
    }

    private var rotationSpeed: Double {
        switch state {
        case .processing, .requestingPermission: 62
        case .listening: 24
        case .speaking: 78 * max(0.34, speechSignal.presence)
        default: 10
        }
    }

    private var blurRadius: CGFloat {
        switch state {
        case .speaking: 1.4
        case .listening, .processing, .requestingPermission: 2.1
        default: 2.8
        }
    }

    private var glowColor: Color {
        switch state {
        case .processing, .requestingPermission: CorePalette.violet
        case .speaking: CorePalette.pink
        default: CorePalette.cyan
        }
    }
}

private enum ConversationFeedItem: Identifiable {
    case message(CoreChatMessage)
    case activity(CoreActivityItem)
    case liveOutput(String)

    var id: String {
        switch self {
        case .message(let message): "message-\(message.id.uuidString)"
        case .activity(let activity): "activity-\(activity.id.uuidString)"
        case .liveOutput: "live-output"
        }
    }

    var createdAt: Date {
        switch self {
        case .message(let message): message.createdAt
        case .activity(let activity): activity.createdAt
        case .liveOutput: .distantFuture
        }
    }
}
