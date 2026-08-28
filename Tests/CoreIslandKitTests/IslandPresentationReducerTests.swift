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
            metadata: [
                "label": "Building application",
                "tool": "Xcode",
                "action": "Compiling Core Island",
            ]
        )
        let result = reducer.reduce(current: .idle, event: event)

        #expect(result.state == .executing)
        #expect(result.title == "Building application")
        #expect(result.progress == 0.42)
        #expect(result.correlationID == "mission.123")
        #expect(result.contextTitle == "Xcode")
        #expect(result.contextDetail == "Compiling Core Island")
    }

    @Test func mapsApprovalToItsOwnNonInteractiveStateWithoutLosingDetail() {
        let event = CoreEvent(
            coordinate: "effect.approval.requested",
            message: "Publish the release to GitHub?",
            metadata: ["app": "GitHub"]
        )
        let result = reducer.reduce(current: .idle, event: event)

        #expect(result.state == .awaitingApproval)
        #expect(result.title == "Approval required")
        #expect(result.detail == "Publish the release to GitHub?")
        #expect(result.activitySurfaces.isEmpty)
    }

    @Test func projectsArbitraryApplicationSurfaces() {
        let surfaces = #"[{"id":"mail","app":"Mail","title":"Draft ready","detail":"Reply to Ana","metadata":{"account":"Work"}},{"id":"xcode","app":"Xcode","title":"Core Island","detail":"Building","metadata":{}}]"#
        let event = CoreEvent(
            coordinate: "agent.loop.tool.started",
            metadata: ["activity_surfaces": surfaces]
        )

        let result = reducer.reduce(current: .idle, event: event)

        #expect(result.activitySurfaces.count == 2)
        #expect(result.activitySurfaces[0].app == "Mail")
        #expect(result.activitySurfaces[1].app == "Xcode")
        #expect(result.activitySurfaces[0].metadata["account"] == "Work")
    }

    @Test func mapsProposalToItsOwnStateThenMapsCompletion() {
        let proposal = reducer.reduce(
            current: .idle,
            event: CoreEvent(coordinate: "mission.proposed", message: "Three reversible steps")
        )
        #expect(proposal.state == .proposing)
        #expect(proposal.title == "Proposal ready")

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

    @Test func voiceEventsNeverReplaceTheOperationalState() {
        let executing = IslandPresentation(
            state: .executing,
            title: "Building application",
            progress: 0.42
        )
        let speaking = reducer.reduce(
            current: executing,
            event: CoreEvent(coordinate: "voice.output.speaking", message: "Still working")
        )
        #expect(speaking == executing)

        let listening = reducer.reduce(
            current: .idle,
            event: CoreEvent(coordinate: "voice.input.listening")
        )
        #expect(listening == .idle)
    }

    @Test func activityArbiterUsesActivityKitPresentationFamilies() {
        let arbiter = IslandActivityArbiter()
        let music = IslandActivitySurface(
            id: "music",
            app: "Spotify",
            title: "Playing",
            metadata: ["relevance_score": "40"]
        )
        let route = IslandActivitySurface(
            id: "route",
            app: "Maps",
            title: "Turn in 200 feet",
            metadata: ["relevance_score": "90"]
        )

        let projected = arbiter.project(base: .idle, ambient: [music, route])

        #expect(projected.presentationFamily == .minimal)
        #expect(projected.activitySurfaces.map(\.id) == ["route", "music"])
        #expect(projected.activitySurfaces[0].metadata["presentation_role"] == "primary")
        #expect(projected.activitySurfaces[1].metadata["presentation_family"] == "minimal")
    }

    @Test func operationalActivityWinsAndConsequentialStateExpands() {
        let arbiter = IslandActivityArbiter()
        let ambient = IslandActivitySurface(
            id: "music",
            app: "Spotify",
            title: "Playing",
            metadata: ["relevance_score": "999"]
        )
        let approval = IslandActivitySurface(
            id: "deploy",
            app: "Core",
            title: "Publish release"
        )
        let base = IslandPresentation(
            state: .awaitingApproval,
            title: "Approval required",
            activitySurfaces: [approval]
        )

        let projected = arbiter.project(base: base, ambient: [ambient])

        #expect(projected.presentationFamily == .expanded)
        #expect(projected.activitySurfaces.first?.id == "deploy")
        #expect(projected.activitySurfaces.last?.metadata["presentation_family"] == "minimal")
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

    @Test func decodesLiveToolStep() {
        let event = CoreCommandTransport.decodeActivityEvent(
            name: "step",
            data: #"{"step_type":"tool_start","tool":"run_command","tool_call_id":"call-2","args":{"command":"bun test","project_path":"/tmp/app"},"iteration":2,"progress":0.35}"#
        )

        guard case .step(let step) = event else {
            Issue.record("Expected a decoded step event")
            return
        }
        #expect(step.stepType == "tool_start")
        #expect(step.tool == "run_command")
        #expect(step.toolCallID == "call-2")
        #expect(step.arguments?.command == "bun test")
        #expect(step.arguments?.projectPath == "/tmp/app")
        #expect(step.arguments?.visibleDetail == "bun test")
        #expect(step.iteration == 2)
        #expect(step.progress == 0.35)
    }

    @Test func decodesBoundedCommandEvidenceAndStringResults() {
        let command = CoreCommandTransport.decodeActivityEvent(
            name: "step",
            data: #"{"step_type":"tool_result","tool":"run_command","tool_call_id":"call-command","ok":false,"duration_ms":381,"result":{"exit_code":1,"timed_out":false,"output":"build started","error":"TS1005 at src/index.ts:4"}}"#
        )
        guard case .step(let commandStep) = command else {
            Issue.record("Expected command result step")
            return
        }
        #expect(commandStep.durationMilliseconds == 381)
        #expect(commandStep.result?.exitCode == 1)
        #expect(commandStep.result?.output == "build started")
        #expect(commandStep.result?.visibleDetail == "TS1005 at src/index.ts:4")

        let stringResult = CoreCommandTransport.decodeActivityEvent(
            name: "step",
            data: #"{"step_type":"tool_result","tool":"read_file","tool_call_id":"call-read","ok":true,"result":"Read 544 bytes"}"#
        )
        guard case .step(let readStep) = stringResult else {
            Issue.record("Expected string result step")
            return
        }
        #expect(readStep.result?.text == "Read 544 bytes")
        #expect(readStep.result?.visibleDetail == "Read 544 bytes")
    }

    @Test func decodesLiveTokenAndCoreMessage() {
        let token = CoreCommandTransport.decodeActivityEvent(
            name: "token",
            data: #"{"channel":"assistant","type":"delta","text":"Building","turn_id":"turn-7"}"#
        )
        #expect(token == .token(CoreTokenFrame(
            channel: "assistant",
            type: "delta",
            text: "Building",
            replayed: nil,
            turnID: "turn-7",
            usage: nil,
            generation: nil
        )))

        let commit = CoreCommandTransport.decodeActivityEvent(
            name: "token",
            data: #"{"channel":"assistant.speech","type":"commit","text":"Done","turn_id":"turn-7","usage":{"prompt_tokens":120,"completion_tokens":8,"total_tokens":128,"prompt_tokens_details":{"cached_tokens":96}},"generation":{"model":"Qwen3.8-27B-Q4_K_M","latency_ms":420,"usage_event_id":"usage-7"}}"#
        )
        guard case .token(let committed) = commit else {
            Issue.record("Expected a decoded terminal token event")
            return
        }
        #expect(committed.usage?.promptTokens == 120)
        #expect(committed.usage?.promptTokensDetails?.cachedTokens == 96)
        #expect(committed.usage?.completionTokens == 8)
        #expect(committed.generation?.model == "Qwen3.8-27B-Q4_K_M")
        #expect(committed.generation?.latencyMS == 420)

        let message = CoreCommandTransport.decodeActivityEvent(
            name: "core_message",
            data: #"{"message":"The build passed.","turn_id":"turn-7"}"#
        )
        #expect(message == .coreMessage(CoreMessageFrame(
            text: "The build passed.",
            replayed: false,
            turnID: "turn-7",
            missionID: nil,
            deferred: false,
            status: nil,
            channel: nil,
            eventType: nil
        )))

        let replayed = CoreCommandTransport.decodeActivityEvent(
            name: "core_message",
            data: #"{"message":"Old result","replayed":true}"#
        )
        #expect(replayed == .coreMessage(CoreMessageFrame(
            text: "Old result",
            replayed: true,
            turnID: nil,
            missionID: nil,
            deferred: false,
            status: nil,
            channel: nil,
            eventType: nil
        )))
    }

    @Test func decodesDeviceTargetedApplicationAction() {
        let event = CoreCommandTransport.decodeActivityEvent(
            name: "device_action",
            data: #"{"schema_version":1,"invocation_id":"capability.invocation.haaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","entity_id":"user.id.hbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","device_id":"device.id.hcccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","conversation_id":"conversation-1","turn_id":"turn-1","capability":"apple.application.open","action":"open_application","application":"spotify","bundle_id":"com.spotify.client","occurred_at":"2026-08-25T22:00:00.000Z"}"#
        )

        guard case .deviceAction(let action) = event else {
            Issue.record("Expected a decoded native device action")
            return
        }
        #expect(action.deviceID.hasPrefix("device.id.h"))
        #expect(action.application == "spotify")
        #expect(action.bundleID == "com.spotify.client")
    }

    @Test func decodesDurableMissionHandoffAndDeferredCompletion() throws {
        let step = CoreCommandTransport.decodeActivityEvent(
            name: "step",
            data: #"{"step_type":"tool_result","tool":"start_mission","ok":true,"turn_id":"turn-8","mission_id":"conversation.run.turn-8","result":{"success":true,"status":"started","mission_id":"mission-42","objective":"Build the app"}}"#
        )
        guard case .step(let launched) = step else {
            Issue.record("Expected start_mission tool result")
            return
        }
        #expect(launched.result?.missionID == "mission-42")
        #expect(launched.result?.status == "started")
        #expect(launched.result?.objective == "Build the app")

        let completion = CoreCommandTransport.decodeActivityEvent(
            name: "core_message",
            data: #"{"message":"The app is ready.","mission_id":"mission-42","deferred":true,"status":"completed","channel":"voice","event_type":"voice.message.core"}"#
        )
        #expect(completion == .coreMessage(CoreMessageFrame(
            text: "The app is ready.",
            replayed: false,
            turnID: nil,
            missionID: "mission-42",
            deferred: true,
            status: "completed",
            channel: "voice",
            eventType: "voice.message.core"
        )))
    }

    @Test func decodesAuthoritativePlanProgress() {
        let event = CoreCommandTransport.decodeActivityEvent(
            name: "plan",
            data: #"{"mission_id":"mission-42","conversation_id":"conversation-1","turn_id":"turn-7","step":2,"status":"active","timestamp":1234,"steps":[{"n":1,"title":"Inspect","status":"done"},{"n":2,"title":"Build","status":"active","note":"Writing the native projection"},{"n":3,"title":"Verify","status":"pending"}]}"#
        )

        guard case .plan(let plan) = event else {
            Issue.record("Expected a decoded plan event")
            return
        }
        #expect(plan.missionID == "mission-42")
        #expect(plan.conversationID == "conversation-1")
        #expect(plan.turnID == "turn-7")
        #expect(plan.completedCount == 1)
        #expect(plan.currentStep?.number == 2)
        #expect(plan.currentStep?.title == "Build")
        #expect(plan.currentStep?.note == "Writing the native projection")
    }
}
