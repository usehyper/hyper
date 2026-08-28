import Testing
import Foundation
@testable import CoreIslandKit

struct IslandPresentationReducerTests {
    private let reducer = IslandPresentationReducer()

    @Test func mapsToolExecutionToWorking() {
        let event = CoreEvent(
            coordinate: "agent.loop.tool.started",
            correlationID: "mission.123",
            message: "Running the build",
            progress: 0.42,
            metadata: ["label": "Building application"]
        )
        let result = reducer.reduce(current: .idle, event: event)

        #expect(result.state == .executing)
        #expect(result.title == "Building application")
        #expect(result.progress == 0.42)
        #expect(result.correlationID == "mission.123")
    }

    @Test func mapsApprovalWithoutLosingDetail() {
        let event = CoreEvent(
            coordinate: "effect.approval.requested",
            message: "Publish the release to GitHub?"
        )
        let result = reducer.reduce(current: .idle, event: event)

        #expect(result.state == .awaitingApproval)
        #expect(result.detail == "Publish the release to GitHub?")
    }

    @Test func mapsProposalAndCompletionStates() {
        let proposal = reducer.reduce(
            current: .idle,
            event: CoreEvent(coordinate: "mission.proposed", message: "Three reversible steps")
        )
        #expect(proposal.state == .proposing)

        let completion = reducer.reduce(
            current: proposal,
            event: CoreEvent(coordinate: "mission.completed", message: "Verified")
        )
        #expect(completion.state == .complete)
    }

    @Test func ignoresUnknownCoordinates() {
        let current = IslandPresentation(state: .thinking, title: "Thinking")
        let result = reducer.reduce(
            current: current,
            event: CoreEvent(coordinate: "system.unrelated.observation")
        )

        #expect(result == current)
    }

    @Test func decodesMinimalTransportEnvelope() throws {
        let event = try JSONDecoder().decode(
            CoreEvent.self,
            from: Data(#"{"coordinate":"runtime.ready"}"#.utf8)
        )

        #expect(event.coordinate == "runtime.ready")
        #expect(event.metadata.isEmpty)
        #expect(!event.id.isEmpty)
    }
}
