import CoreIslandKit
@testable import CoreIsland
import Testing

@Suite("Core eye state language")
struct CoreEyePoseTests {
    @Test("every cognitive state preserves Core's immutable eye geometry")
    func everyStatePreservesIdleIdentity() {
        let poses = IslandState.allCases.map {
            CoreEyePose.resolve(
                state: $0,
                signal: .preview,
                time: 0,
                reduceMotion: false
            )
        }

        let reference = poses[0]
        for pose in poses.dropFirst() {
            #expect(pose.width == reference.width)
            #expect(pose.height == reference.height)
            #expect(pose.spacing == reference.spacing)
            #expect(pose.rotation == reference.rotation)
            #expect(pose.independentOffset == reference.independentOffset)
            #expect(pose.glowRadius == reference.glowRadius)
            #expect(pose.glowOpacity == reference.glowOpacity)
            #expect(pose.accent == reference.accent)
        }
    }

    @Test("idle remains calm and fully open with reduced motion")
    func reducedMotionIdleIsStable() {
        let pose = CoreEyePose.resolve(
            state: .idle,
            signal: .resting,
            time: 5.9,
            reduceMotion: true
        )

        #expect(pose.width == 12)
        #expect(pose.height == 27)
        #expect(pose.spacing == 43)
    }

    @Test("voice energy moves attention without distorting Core's eyes")
    func voiceEnergyDoesNotDistortEyes() {
        let quiet = CoreEyePose.resolve(
            state: .listening,
            signal: .resting,
            time: 1.25,
            reduceMotion: false
        )
        let active = CoreEyePose.resolve(
            state: .listening,
            signal: .preview,
            time: 1.25,
            reduceMotion: false
        )

        #expect(active.width == quiet.width)
        #expect(active.height == quiet.height)
        #expect(active.spacing == quiet.spacing)
        #expect(active.rotation == 0)
        #expect(active.independentOffset == 0)
        #expect(active.groupOffset != quiet.groupOffset)
    }

    @Test("silent execution scans while reduced motion remains centered")
    func executionGazeRespectsReducedMotion() {
        let active = CoreEyePose.resolve(
            state: .executing,
            signal: .resting,
            time: 1.25,
            reduceMotion: false
        )
        let reduced = CoreEyePose.resolve(
            state: .executing,
            signal: .resting,
            time: 1.25,
            reduceMotion: true
        )

        #expect(active.groupOffset != 0)
        #expect(abs(active.groupOffset) < 3)
        #expect(reduced.groupOffset == 0)
        #expect(reduced.verticalOffset == 0)
    }
}
