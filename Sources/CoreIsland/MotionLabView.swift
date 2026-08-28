import CoreIslandKit
import SwiftUI

/// The canonical design surface for Core's notch presence.
///
/// Motion Lab separates the cohesive state language projected by the live
/// island from an unrestricted native Metal experiment gallery. Experiments
/// cannot enter the shipping surface until they are deliberately projected.
struct MotionLabView: View {
    let onProject: (IslandState) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedState: IslandState = .idle
    @State private var workspace: MotionLabWorkspace = .states
    @State private var displayKind: LabDisplayKind = .extended
    @State private var activity: LabActivity = .none
    @State private var replayID = 0
    @State private var signalLevel = 0.82
    @State private var voicePreset: LabVoicePreset = .speaking
    @State private var isSequencing = false
    @State private var sequenceTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                stage
                controls
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 24)
        }
        .frame(minWidth: 1_080, minHeight: 720)
        .preferredColorScheme(.dark)
        .onDisappear { stopSequence() }
    }

    private var header: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("CORE / MOTION LAB")
                    .labEyebrow()
                Text("One notch. Every cognitive state.")
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.96))
            }

            Spacer()

            Picker("Display", selection: $displayKind) {
                ForEach(LabDisplayKind.allCases) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)

            Picker("Workspace", selection: $workspace) {
                ForEach(MotionLabWorkspace.allCases) { workspace in
                    Text(workspace.label).tag(workspace)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 210)

            if workspace == .states {
                Button(isSequencing ? "Stop sequence" : "Play sequence") {
                    isSequencing ? stopSequence() : playSequence()
                }
                .buttonStyle(LabButtonStyle(filled: false))
            }

            Button("Replay") { replayID += 1 }
                .buttonStyle(LabButtonStyle(filled: false))

            if workspace == .states {
                Button("Project to island") { onProject(selectedState) }
                    .buttonStyle(LabButtonStyle(filled: true))
            }
        }
        .frame(maxWidth: 1_320)
        .padding(.bottom, 20)
    }

    private var stage: some View {
        GeometryReader { proxy in
            Group {
                if workspace == .states {
                    ZStack {
                        LabDesktopBackdrop(kind: displayKind)

                        VStack(spacing: 24) {
                            Spacer(minLength: 18)

                            NotchPreview(
                                state: selectedState,
                                displayKind: displayKind,
                                activity: activity,
                                replayID: replayID,
                                intensity: signalLevel,
                                reduceMotion: reduceMotion
                            )
                            .id("\(selectedState.rawValue)-\(displayKind.rawValue)-\(activity.rawValue)")
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))

                            VStack(spacing: 7) {
                                Text(selectedState.displayName.uppercased())
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .tracking(2.1)
                                    .foregroundStyle(.white.opacity(0.82))
                                Text(selectedState.motionSentence)
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.38))
                            }

                            Spacer(minLength: 18)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(.white.opacity(0.09), lineWidth: 0.75)
                    }
                    .animation(.spring(response: 0.54, dampingFraction: 0.84), value: selectedState)
                    .animation(.spring(response: 0.58, dampingFraction: 0.82), value: activity)
                } else {
                    MotionExperimentLabView(intensity: $signalLevel, replayID: replayID)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(maxWidth: 1_320)
        .frame(minHeight: 410)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            if workspace == .states {
                stateStrip
            }

            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("VOICE / SIGNAL")
                        .labEyebrow()
                    Slider(value: $signalLevel, in: 0.35...1.55)
                        .tint(.white.opacity(0.82))
                        .frame(width: 220)
                }

                Divider().overlay(.white.opacity(0.09)).frame(height: 38)

                if workspace == .states {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("RIGHT-SIDE ACTIVITY")
                            .labEyebrow()
                        Picker("Activity", selection: $activity) {
                            ForEach(LabActivity.allCases) { item in
                                Text(item.label).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 310)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("VOICE BEHAVIOR")
                            .labEyebrow()
                        Picker("Voice behavior", selection: $voicePreset) {
                            ForEach(LabVoicePreset.allCases) { preset in
                                Text(preset.label).tag(preset)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 360)
                        .onChange(of: voicePreset) { _, preset in
                            withAnimation(.easeOut(duration: 0.18)) {
                                signalLevel = preset.intensity
                            }
                        }
                    }
                }

                Spacer()

                Text(workspace == .states ? "1–9 SELECT STATE  ·  SPACE REPLAY" : "\(MotionExperiment.allCases.count) LIVE GPU EXPERIMENTS  ·  CLICK TO ISOLATE")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.25))
            }
            .padding(.top, 18)
        }
        .frame(maxWidth: 1_260)
        .padding(.top, 20)
    }

    private var stateStrip: some View {
        HStack(spacing: 0) {
            ForEach(IslandState.allCases, id: \.self) { state in
                Button {
                    select(state)
                } label: {
                    VStack(spacing: 10) {
                        StateGlyph(state: state, selected: selectedState == state)
                            .frame(width: 26, height: 26)
                        Text(state.displayName)
                            .font(.system(size: 9, weight: selectedState == state ? .semibold : .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(selectedState == state ? 0.92 : 0.28))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(state.hotkey, modifiers: [])
            }
        }
        .padding(.vertical, 17)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
    }

    private func select(_ state: IslandState) {
        stopSequence()
        withAnimation(.spring(response: 0.52, dampingFraction: 0.84)) {
            selectedState = state
            replayID += 1
        }
    }

    private func playSequence() {
        stopSequence()
        isSequencing = true
        sequenceTask = Task { @MainActor in
            while !Task.isCancelled {
                for state in IslandState.allCases {
                    guard !Task.isCancelled else { return }
                    withAnimation(.spring(response: 0.52, dampingFraction: 0.84)) {
                        selectedState = state
                        replayID += 1
                    }
                    try? await Task.sleep(for: .seconds(state == .idle ? 2.4 : 3.1))
                }
            }
        }
    }

    private func stopSequence() {
        sequenceTask?.cancel()
        sequenceTask = nil
        isSequencing = false
    }
}

private enum LabVoicePreset: String, CaseIterable, Identifiable {
    case quiet
    case listening
    case speaking
    case peak

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var intensity: Double {
        switch self {
        case .quiet: 0.35
        case .listening: 0.66
        case .speaking: 1.08
        case .peak: 1.55
        }
    }
}

private enum MotionLabWorkspace: String, CaseIterable, Identifiable {
    case states
    case experiments

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

private enum LabDisplayKind: String, CaseIterable, Identifiable {
    case extended
    case hardware

    var id: String { rawValue }
    var label: String { self == .extended ? "Extended display" : "Hardware notch" }
}

private enum LabActivity: String, CaseIterable, Identifiable {
    case none
    case spotify
    case calendar

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

private struct LabDesktopBackdrop: View {
    let kind: LabDisplayKind

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(white: 0.075), Color(white: 0.025)],
                startPoint: .top,
                endPoint: .bottom
            )
            subtleGrid

            if kind == .hardware {
                RoundedRectangle(cornerRadius: 0)
                    .fill(.black)
                    .frame(width: 220, height: 42)
            }
        }
    }

    private var subtleGrid: some View {
        Canvas { context, size in
            var path = Path()
            stride(from: 0.0, through: size.width, by: 48).forEach { x in
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            stride(from: 0.0, through: size.height, by: 48).forEach { y in
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.022)), lineWidth: 0.5)
        }
    }
}

private struct NotchPreview: View {
    let state: IslandState
    let displayKind: LabDisplayKind
    let activity: LabActivity
    let replayID: Int
    let intensity: Double
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: activity == .none ? 0 : 12) {
            ZStack {
                notchShape(bottomRadius: 32)
                    .fill(.black)

                CoreNotchStateVisual(
                    state: state,
                    speechSignal: state == .listening || state == .speaking ? .preview : .resting,
                    replayID: replayID
                )
                .frame(width: coreWidth, height: 112)
            }
            .frame(width: coreWidth, height: 112)
            .clipShape(notchShape(bottomRadius: 32))

            if activity != .none {
                ActivityPod(activity: activity)
                    .transition(
                        .asymmetric(
                            insertion: .scale(scale: 0.08, anchor: .leading).combined(with: .opacity),
                            removal: .scale(scale: 0.08, anchor: .leading).combined(with: .opacity)
                        )
                    )
            }
        }
        .frame(height: 112)
        .animation(.spring(response: 0.58, dampingFraction: 0.80), value: activity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(state.displayName) Core notch preview")
    }

    private var coreWidth: CGFloat {
        switch (displayKind, activity) {
        case (.extended, .none): 680
        case (.extended, _): 560
        case (.hardware, .none): 480
        case (.hardware, _): 390
        }
    }
}

private struct ActivityPod: View {
    let activity: LabActivity

    var body: some View {
        HStack(spacing: 13) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(activity == .spotify ? Color.green.opacity(0.84) : Color.white.opacity(0.12))
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: activity == .spotify ? "waveform" : "calendar")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.black.opacity(activity == .spotify ? 0.86 : 0), .white)
                }

            VStack(alignment: .leading, spacing: 3) {
                Text(activity == .spotify ? "TEARDROP" : "TODAY")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.46))
                Text(activity == .spotify ? "Massive Attack" : "7:00 PM")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
            }

            if activity == .spotify {
                HStack(spacing: 13) {
                    Image(systemName: "backward.fill")
                    Image(systemName: "pause.fill")
                    Image(systemName: "forward.fill")
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.78))
            }
        }
        .padding(.horizontal, 17)
        .frame(width: activity == .spotify ? 280 : 190, height: 92)
        .background(.black, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

private struct StateGlyph: View {
    let state: IslandState
    let selected: Bool

    var body: some View {
        CoreStateEyesView(
            state: state,
            speechSignal: state == .listening || state == .speaking ? .preview : .resting
        )
        .scaleEffect(0.47)
        .opacity(selected ? 1 : 0.34)
    }
}

private func notchShape(bottomRadius: CGFloat) -> UnevenRoundedRectangle {
    UnevenRoundedRectangle(
        topLeadingRadius: 0,
        bottomLeadingRadius: bottomRadius,
        bottomTrailingRadius: bottomRadius,
        topTrailingRadius: 0,
        style: .continuous
    )
}

private struct LabButtonStyle: ButtonStyle {
    let filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(filled ? .black : .white.opacity(0.72))
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
            .background(
                filled
                    ? .white.opacity(configuration.isPressed ? 0.72 : 0.96)
                    : .white.opacity(configuration.isPressed ? 0.035 : 0.06),
                in: .capsule
            )
            .overlay { if !filled { Capsule().strokeBorder(.white.opacity(0.10)) } }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

private extension Text {
    func labEyebrow() -> some View {
        font(.system(size: 9, weight: .bold, design: .monospaced))
            .tracking(2.1)
            .foregroundStyle(.white.opacity(0.34))
    }
}

private extension IslandState {
    var displayName: String {
        switch self {
        case .idle: "Idle"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .proposing: "Proposing"
        case .awaitingApproval: "Awaiting"
        case .executing: "Executing"
        case .complete: "Complete"
        case .speaking: "Speaking"
        case .failure: "Repairing"
        }
    }

    var hotkey: KeyEquivalent {
        KeyEquivalent(Character(String(IslandState.allCases.firstIndex(of: self)! + 1)))
    }

    var motionSentence: String {
        switch self {
        case .idle: "Present without demanding attention."
        case .listening: "The field responds directly to your voice."
        case .thinking: "Possible paths orbit, align, and resolve."
        case .proposing: "Independent signals merge into one reversible proposal."
        case .awaitingApproval: "Motion holds at the exact boundary of authority."
        case .executing: "Work advances as one directional, observable flow."
        case .complete: "The result resolves, confirms, and returns to quiet presence."
        case .speaking: "Voice and visual energy emerge from the same turn."
        case .failure: "Broken structure reorganizes into a repairable state."
        }
    }
}
