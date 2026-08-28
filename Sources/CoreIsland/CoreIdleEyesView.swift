import CoreIslandKit
import SwiftUI

/// Core's persistent visual identity across every compact notch state.
///
/// The eyes are Core's immutable identity, not a status indicator. Their
/// geometry, white color, glow, spacing, and blink remain identical while the
/// approved Metal field carries the surrounding cognitive state.
struct CoreNotchStateVisual: View {
    let state: IslandState
    var speechSignal: CoreSpeechSignal = .resting
    var replayID = 0
    var splitByHardwareNotch = false
    var hardwareNotchWidth = CoreEyesMetrics.hardwareGap

    var body: some View {
        ZStack {
            stateAtmosphere
                .id(state)
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96)),
                        removal: .opacity
                    )
                )
            CoreStateEyesView(
                state: state,
                speechSignal: speechSignal,
                splitByHardwareNotch: splitByHardwareNotch,
                hardwareNotchWidth: hardwareNotchWidth
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(IslandMotion.atmosphereEnter, value: state)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    @ViewBuilder
    private var stateAtmosphere: some View {
        switch state {
        case .idle:
            Color.clear
        case .listening, .speaking:
            SparklingReactiveControl(
                intensity: voiceIntensity,
                replayID: replayID,
                presentation: .centeredCognition
            )
        default:
            MetalNotchSignalView(
                mode: .productionMode(for: state),
                intensity: stateIntensity,
                replayID: replayID,
                visualScale: MetalNotchMode.productionVisualScale(for: state)
            )
        }
    }

    private var voiceIntensity: Double {
        min(1.55, 0.40 + speechSignal.level * 0.66 + speechSignal.presence * 0.48)
    }

    private var stateIntensity: Double {
        switch state {
        case .idle: 0.72
        case .listening: voiceIntensity
        case .thinking: 0.92
        case .proposing: 1.04
        case .awaitingApproval: 0.78
        case .executing: 1.22
        case .complete: 1.08
        case .speaking: voiceIntensity
        case .failure: 0.94
        }
    }

    private var accessibilityLabel: String {
        switch state {
        case .idle: "Core is available"
        case .listening: "Core is listening"
        case .thinking: "Core is thinking"
        case .proposing: "Core is preparing a proposal"
        case .awaitingApproval: "Core is awaiting approval"
        case .executing: "Core is working"
        case .complete: "Core completed the work"
        case .speaking: "Core is speaking"
        case .failure: "Core encountered a problem"
        }
    }
}

/// Compatibility wrapper for the established idle identity used by previews.
struct CoreIdleEyesView: View {
    var splitByHardwareNotch = false
    var hardwareNotchWidth = CoreEyesMetrics.hardwareGap

    var body: some View {
        CoreStateEyesView(
            state: .idle,
            splitByHardwareNotch: splitByHardwareNotch,
            hardwareNotchWidth: hardwareNotchWidth
        )
    }
}

struct CoreStateEyesView: View {
    let state: IslandState
    var speechSignal: CoreSpeechSignal = .resting
    var splitByHardwareNotch = false
    var hardwareNotchWidth = CoreEyesMetrics.hardwareGap

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            let pose = CoreEyePose.resolve(
                state: state,
                signal: speechSignal,
                time: time,
                reduceMotion: reduceMotion
            )

            if splitByHardwareNotch {
                HStack(spacing: 0) {
                    eye(index: 0, pose: pose)
                        .frame(maxWidth: .infinity)
                    Color.clear.frame(width: hardwareNotchWidth)
                    eye(index: 1, pose: pose)
                        .frame(maxWidth: .infinity)
                }
                .offset(x: pose.groupOffset)
            } else {
                HStack(spacing: pose.spacing) {
                    eye(index: 0, pose: pose)
                    eye(index: 1, pose: pose)
                }
                .offset(x: pose.groupOffset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func eye(index: Int, pose: CoreEyePose) -> some View {
        let signed = index == 0 ? -1.0 : 1.0
        return ZStack {
            Capsule(style: .continuous)
                .fill(pose.accent.opacity(pose.glowOpacity))
                .frame(width: pose.width + 7, height: pose.height + 10)
                .blur(radius: pose.glowRadius)

            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.98),
                            .white,
                            pose.accent.opacity(0.90),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: pose.width, height: max(3, pose.height))
                .shadow(color: pose.accent.opacity(0.54), radius: 3.5)
        }
        .rotationEffect(.degrees(pose.rotation * signed))
        .offset(x: pose.independentOffset * signed, y: pose.verticalOffset)
        .frame(width: CoreEyesMetrics.hitWidth, height: CoreEyesMetrics.hitHeight)
    }
}

struct CoreEyePose: Equatable {
    let width: CGFloat
    let height: CGFloat
    let spacing: CGFloat
    let rotation: Double
    let groupOffset: CGFloat
    let independentOffset: CGFloat
    let verticalOffset: CGFloat
    let glowRadius: CGFloat
    let glowOpacity: Double
    let accent: Color

    static func resolve(
        state: IslandState,
        signal: CoreSpeechSignal,
        time: TimeInterval,
        reduceMotion: Bool
    ) -> CoreEyePose {
        let blink = idleOpenness(at: time, reduceMotion: reduceMotion)
        let movement = gazeMovement(
            for: state,
            signal: signal,
            time: time,
            reduceMotion: reduceMotion
        )
        return pose(
            height: 27 * blink,
            spacing: 43,
            groupOffset: movement.x,
            verticalOffset: movement.y,
            glow: 0.23,
            accent: .white
        )
    }

    /// Motion changes attention, never identity. Both eyes retain the exact
    /// same geometry, white material, spacing, glow, and synchronized blink.
    /// A low-frequency gaze gives speech a conversational ease and lets silent
    /// execution read as attentive scanning rather than a frozen status icon.
    private static func gazeMovement(
        for state: IslandState,
        signal: CoreSpeechSignal,
        time: TimeInterval,
        reduceMotion: Bool
    ) -> CGPoint {
        guard !reduceMotion else { return .zero }

        let presence = min(1, max(0, signal.presence * 0.64 + signal.level * 0.36))
        switch state {
        case .listening:
            let amplitude = 0.55 + CGFloat(presence) * 0.65
            return CGPoint(
                x: sin(time * 1.08) * amplitude,
                y: sin(time * 0.72 + 0.6) * 0.34
            )
        case .speaking:
            let amplitude = 0.85 + CGFloat(presence) * 0.90
            return CGPoint(
                x: sin(time * 0.92) * amplitude,
                y: sin(time * 1.34 + 0.45) * (0.28 + CGFloat(presence) * 0.24)
            )
        case .thinking:
            return CGPoint(x: sin(time * 0.62) * 1.45, y: sin(time * 0.39) * 0.22)
        case .proposing:
            return CGPoint(x: sin(time * 0.48) * 1.10, y: sin(time * 0.71) * 0.18)
        case .executing:
            // Silent file and tool work gets the most legible side-to-side
            // scan, but remains below three pixels so Core never looks manic.
            return CGPoint(x: sin(time * 0.84) * 2.65, y: sin(time * 0.46) * 0.20)
        case .awaitingApproval:
            return CGPoint(x: sin(time * 0.34) * 0.48, y: 0)
        case .complete, .failure, .idle:
            return .zero
        }
    }

    private static func pose(
        width: CGFloat = 12,
        height: CGFloat,
        spacing: CGFloat,
        rotation: Double = 0,
        groupOffset: CGFloat = 0,
        independentOffset: CGFloat = 0,
        verticalOffset: CGFloat = 0,
        glow: Double,
        radius: CGFloat = 6,
        accent: Color
    ) -> CoreEyePose {
        CoreEyePose(
            width: width,
            height: max(3, height),
            spacing: spacing,
            rotation: rotation,
            groupOffset: groupOffset,
            independentOffset: independentOffset,
            verticalOffset: verticalOffset,
            glowRadius: radius,
            glowOpacity: glow,
            accent: accent
        )
    }

    /// One quiet synchronized blink approximately every six seconds.
    private static func idleOpenness(at time: TimeInterval, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 1 }
        let phase = time.truncatingRemainder(dividingBy: 6.2)
        guard phase > 5.72 else { return 1 }

        let blink = (phase - 5.72) / 0.30
        let normalized = blink <= 0.5 ? blink * 2 : (1 - blink) * 2
        let eased = smootherstep(max(0, min(1, normalized)))
        return 1 - CGFloat(eased) * 0.88
    }

    private static func smootherstep(_ value: Double) -> Double {
        value * value * value * (value * (value * 6 - 15) + 10)
    }
}

enum CoreEyesMetrics {
    static let hitWidth: CGFloat = 25
    static let hitHeight: CGFloat = 43

    /// The physical camera housing occupies this center region on a MacBook.
    /// One eye is rendered in each auxiliary wing instead of pretending pixels
    /// can be drawn over the hardware notch.
    static let hardwareGap: CGFloat = 210
}
