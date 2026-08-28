import CoreIslandKit
@testable import CoreIsland
import Testing

@Suite("Production motion vocabulary")
struct ProductionMotionVocabularyTests {
    @Test("maps every state to one approved production mode")
    func mapsEveryState() {
        let expected: [IslandState: MetalNotchMode] = [
            .idle: .state(.idle),
            .listening: .voiceMembrane,
            .thinking: .auroraBloom,
            .proposing: .liquidNeon,
            .awaitingApproval: .spectralRibbon,
            .executing: .spectralRibbon,
            .complete: .verificationLattice,
            .speaking: .state(.speaking),
            .failure: .liquidNeon,
        ]

        #expect(Set(expected.keys) == Set(IslandState.allCases))
        for state in IslandState.allCases {
            #expect(MetalNotchMode.productionMode(for: state) == expected[state])
        }
    }

    @Test("keeps rejected experiments out of production")
    func rejectsUnapprovedExperiments() {
        let liveModes = Set(IslandState.allCases.map(MetalNotchMode.productionMode(for:)))

        #expect(!liveModes.contains(.sonicAperture))
        #expect(!liveModes.contains(.glassVoiceOrb))
        #expect(!liveModes.contains(.chromaticShockwave))
        #expect(!liveModes.contains(.repairSeam))
    }

    @Test("uses the compact Motion Lab footprint in the production notch")
    func usesFullNotchFootprint() {
        #expect(MetalNotchMode.productionVisualScale(for: .idle) == 1.0)
        for state in IslandState.allCases where state != .idle {
            #expect(MetalNotchMode.productionVisualScale(for: state) == 3.2)
        }
    }
}
