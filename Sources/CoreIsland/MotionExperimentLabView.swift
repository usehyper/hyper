import SwiftUI

enum MotionExperiment: String, CaseIterable, Identifiable {
    case sparklingBloom
    case ripple
    case magnetic
    case ink
    case voronoi
    case liquidBranch
    case reactionDiffusion
    case particleFlow
    case waveInterference
    case eventHorizon
    case filamentBraid
    case causticLens
    case crystalline
    case plasma
    case voiceMembrane
    case auroraBloom
    case spectralRibbon
    case chromaticShockwave
    case particleHalo
    case liquidNeon
    case glassVoiceOrb
    case nebulaCore
    case sonicAperture
    case planConstellation
    case repairSeam
    case decisionBifurcation
    case verificationLattice

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sparklingBloom: "Sparkling bloom"
        case .ripple: "Ripple interference"
        case .magnetic: "Magnetic field"
        case .ink: "Ink flow"
        case .voronoi: "Voronoi cells"
        case .liquidBranch: "Liquid branch"
        case .reactionDiffusion: "Reaction diffusion"
        case .particleFlow: "Compute particles"
        case .waveInterference: "Wave lattice"
        case .eventHorizon: "Event horizon"
        case .filamentBraid: "Filament braid"
        case .causticLens: "Caustic lens"
        case .crystalline: "Crystalline"
        case .plasma: "Plasma turbulence"
        case .voiceMembrane: "Voice membrane"
        case .auroraBloom: "Aurora bloom"
        case .spectralRibbon: "Spectral ribbons"
        case .chromaticShockwave: "Voice shockwave"
        case .particleHalo: "Particle halo"
        case .liquidNeon: "Liquid neon"
        case .glassVoiceOrb: "Glass voice orb"
        case .nebulaCore: "Nebula core"
        case .sonicAperture: "Sonic aperture"
        case .planConstellation: "Plan constellation"
        case .repairSeam: "Repair seam"
        case .decisionBifurcation: "Decision paths"
        case .verificationLattice: "Verification lattice"
        }
    }

    var engine: String {
        switch self {
        case .sparklingBloom: "METAL + MPS"
        case .reactionDiffusion: "STATEFUL COMPUTE"
        case .particleFlow: "12,288 PARTICLES"
        case .voiceMembrane, .spectralRibbon, .chromaticShockwave, .glassVoiceOrb, .sonicAperture: "VOICE-REACTIVE METAL"
        case .auroraBloom, .particleHalo, .liquidNeon, .nebulaCore: "CHROMATIC METAL"
        case .planConstellation, .repairSeam, .decisionBifurcation, .verificationLattice: "COGNITIVE-STATE METAL"
        default: "PROCEDURAL METAL"
        }
    }

    var sentence: String {
        switch self {
        case .sparklingBloom: "A razor-sharp perimeter carries a soft traveling energy field."
        case .ripple: "Independent impulses propagate, collide, erase, and reappear."
        case .magnetic: "A moving dipole bends luminous flux around two semantic poles."
        case .ink: "Domain-warped folds move like black ink under a luminous membrane."
        case .voronoi: "Living nuclei repartition the field into cells that never repeat."
        case .liquidBranch: "A child surface pinches away from Core and can merge back home."
        case .reactionDiffusion: "A chemical field grows, divides, heals, and remembers its prior frame."
        case .particleFlow: "Thousands of GPU particles follow a changing curl and attraction field."
        case .waveInterference: "Four coherent emitters continuously rewrite a luminous standing wave."
        case .eventHorizon: "An accretion disk bends around a breathing singularity."
        case .filamentBraid: "Three responsive strings exchange depth and transfer sparks."
        case .causticLens: "Refracted wavefronts fold into moving glass-like cusps."
        case .crystalline: "A polar crystal fractures, catches light, and heals in place."
        case .plasma: "Turbulent energy condenses into hot filaments and dissolves again."
        case .voiceMembrane: "Core's entire surface resonates with speech energy, harmonics, and breath."
        case .auroraBloom: "Layered light curtains bend, bloom, and breathe through the full notch."
        case .spectralRibbon: "Three luminous voices cross, align, and separate as signal energy rises."
        case .chromaticShockwave: "Every spoken onset launches elastic rings through the surrounding field."
        case .particleHalo: "Voice energy recruits a living orbital cloud and accelerates its luminous packets."
        case .liquidNeon: "Independent glowing bodies merge into one thought and divide back into agents."
        case .glassVoiceOrb: "A refractive vocal presence turns breath, speech, and emphasis into living light."
        case .nebulaCore: "Speech condenses a gaseous field into a luminous nucleus with turbulent orbiting memory."
        case .sonicAperture: "A geometric iris opens with voice energy and emits harmonics through the notch."
        case .planConstellation: "Candidate steps connect into alternatives before one executable route gains energy."
        case .repairSeam: "A diagnostic head finds the broken span, pulls signal into the gap, and leaves continuity behind."
        case .decisionBifurcation: "One intent opens into viable paths while evidence makes the strongest route dominant."
        case .verificationLattice: "Unordered evidence resolves into a stable structure and receives a final proof lock."
        }
    }

    var cognitiveRole: String {
        switch self {
        case .voiceMembrane, .spectralRibbon, .glassVoiceOrb, .nebulaCore, .sonicAperture: "VOICE"
        case .planConstellation, .waveInterference, .particleFlow: "PLANNING"
        case .repairSeam, .reactionDiffusion, .ink: "REPAIRING"
        case .decisionBifurcation, .liquidBranch, .liquidNeon: "DECIDING"
        case .verificationLattice, .crystalline, .causticLens: "VERIFYING"
        case .chromaticShockwave, .particleHalo, .auroraBloom: "RESPONDING"
        case .sparklingBloom, .ripple, .magnetic, .voronoi, .eventHorizon, .filamentBraid, .plasma: "AMBIENT"
        }
    }
}

struct MotionExperimentLabView: View {
    @Binding var intensity: Double
    let replayID: Int

    @State private var selected: MotionExperiment = .voiceMembrane

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 18) {
                focusedExperiment
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                experimentRail
                    .frame(width: min(420, proxy.size.width * 0.34))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var focusedExperiment: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("\(selected.cognitiveRole)  ·  \(selected.engine)")
                        .experimentEyebrow()
                    Text(selected.title)
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.96))
                    Text(selected.sentence)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.42))
                        .frame(maxWidth: 590, alignment: .leading)
                }
                Spacer()
                Text(String(format: "%02d / %02d", selectedIndex + 1, MotionExperiment.allCases.count))
                    .experimentEyebrow()
            }
            .padding(24)

            Spacer(minLength: 16)

            experimentNotch(selected, scale: .focus)
                .id("focus-\(selected.rawValue)-\(replayID)")
                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                .animation(.easeOut(duration: 0.24), value: selected)

            Spacer(minLength: 18)

            HStack {
                Text("LIVE · 60 FPS")
                    .experimentEyebrow()
                Spacer()
                Text("SELECT AN EXPERIMENT TO ISOLATE IT")
                    .experimentEyebrow()
            }
            .padding(24)
        }
        .background(Color(white: 0.018))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.white.opacity(0.09), lineWidth: 0.75)
        }
    }

    private var experimentRail: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(MotionExperiment.allCases) { experiment in
                    Button {
                        withAnimation(.easeOut(duration: 0.22)) { selected = experiment }
                    } label: {
                        ExperimentCard(
                            experiment: experiment,
                            selected: selected == experiment,
                            intensity: intensity,
                            replayID: replayID
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
        .background(Color(white: 0.018))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.white.opacity(0.09), lineWidth: 0.75)
        }
    }

    private var selectedIndex: Int {
        MotionExperiment.allCases.firstIndex(of: selected) ?? 0
    }

    @ViewBuilder
    private func experimentNotch(_ experiment: MotionExperiment, scale: ExperimentScale) -> some View {
        ZStack {
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: scale.bottomRadius,
                bottomTrailingRadius: scale.bottomRadius,
                topTrailingRadius: 0,
                style: .continuous
            )
            .fill(.black)

            experimentRenderer(experiment, scale: scale)
                // The sparkling perimeter owns the notch boundary itself.
                // Insets would create a second, visibly smaller silhouette.
                .padding(
                    .horizontal,
                    experiment == .sparklingBloom ? 0 : (scale == .focus ? 10 : 3)
                )
                .padding(
                    .vertical,
                    experiment == .sparklingBloom ? 0 : (scale == .focus ? 6 : 2)
                )
        }
        .frame(width: scale.width, height: scale.height)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: scale.bottomRadius,
                bottomTrailingRadius: scale.bottomRadius,
                topTrailingRadius: 0,
                style: .continuous
            )
        )
        .overlay {
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: scale.bottomRadius,
                bottomTrailingRadius: scale.bottomRadius,
                topTrailingRadius: 0,
                style: .continuous
            )
            .strokeBorder(.white.opacity(0.10), lineWidth: 0.75)
        }
    }

    @ViewBuilder
    private func experimentRenderer(_ experiment: MotionExperiment, scale: ExperimentScale) -> some View {
        switch experiment {
        case .sparklingBloom:
            SparklingReactiveControl(
                intensity: intensity,
                replayID: replayID,
                presentation: .reactiveControl
            )
        case .reactionDiffusion:
            MetalSimulationNotchView(kind: .reactionDiffusion, intensity: intensity, replayID: replayID)
        case .particleFlow:
            MetalSimulationNotchView(kind: .particleFlow, intensity: intensity, replayID: replayID)
        default:
            MetalNotchSignalView(
                mode: experiment.notchMode,
                intensity: intensity,
                replayID: replayID,
                visualScale: scale == .focus ? 4.6 : 3.2
            )
        }
    }
}

private struct ExperimentCard: View {
    let experiment: MotionExperiment
    let selected: Bool
    let intensity: Double
    let replayID: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack {
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 13,
                    bottomTrailingRadius: 13,
                    topTrailingRadius: 0,
                    style: .continuous
                )
                .fill(.black)

                renderer
                    .padding(.horizontal, 2)
                    .padding(.vertical, 1)
            }
            .frame(height: 56)
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 13,
                    bottomTrailingRadius: 13,
                    topTrailingRadius: 0,
                    style: .continuous
                )
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(experiment.title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(selected ? 0.96 : 0.74))
                    .lineLimit(1)
                Text(experiment.engine)
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.28))
                    .lineLimit(1)
                Text(experiment.cognitiveRole)
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(selected ? 0.54 : 0.22))
            }
        }
        .padding(10)
        .background(selected ? .white.opacity(0.075) : .white.opacity(0.025))
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(selected ? .white.opacity(0.34) : .white.opacity(0.06))
        }
    }

    @ViewBuilder
    private var renderer: some View {
        switch experiment {
        case .sparklingBloom:
            SparklingReactiveControl(intensity: intensity, replayID: replayID)
        case .reactionDiffusion:
            MetalSimulationNotchView(kind: .reactionDiffusion, intensity: intensity, replayID: replayID)
        case .particleFlow:
            MetalSimulationNotchView(kind: .particleFlow, intensity: intensity, replayID: replayID)
        default:
            MetalNotchSignalView(mode: experiment.notchMode, intensity: intensity, replayID: replayID, visualScale: 3.2)
        }
    }
}

private enum ExperimentScale {
    case focus

    var width: CGFloat { 760 }
    var height: CGFloat { 150 }
    var bottomRadius: CGFloat { 42 }
}

private extension MotionExperiment {
    var notchMode: MetalNotchMode {
        switch self {
        case .ripple: .ripple
        case .magnetic: .magnetic
        case .ink: .ink
        case .voronoi: .voronoi
        case .liquidBranch: .liquidBranch
        case .waveInterference: .waveInterference
        case .eventHorizon: .eventHorizon
        case .filamentBraid: .filamentBraid
        case .causticLens: .causticLens
        case .crystalline: .crystalline
        case .plasma: .plasma
        case .voiceMembrane: .voiceMembrane
        case .auroraBloom: .auroraBloom
        case .spectralRibbon: .spectralRibbon
        case .chromaticShockwave: .chromaticShockwave
        case .particleHalo: .particleHalo
        case .liquidNeon: .liquidNeon
        case .glassVoiceOrb: .glassVoiceOrb
        case .nebulaCore: .nebulaCore
        case .sonicAperture: .sonicAperture
        case .planConstellation: .planConstellation
        case .repairSeam: .repairSeam
        case .decisionBifurcation: .decisionBifurcation
        case .verificationLattice: .verificationLattice
        case .sparklingBloom, .reactionDiffusion, .particleFlow: .ripple
        }
    }
}

private extension Text {
    func experimentEyebrow() -> some View {
        font(.system(size: 8, weight: .bold, design: .monospaced))
            .tracking(1.6)
            .foregroundStyle(.white.opacity(0.32))
    }
}
