import Foundation
import Testing
@testable import CoreIslandKit

@Suite("Core command identity")
struct CoreCommandTransportIdentityTests {
    private let userID = "user.id.h11111111111111111111111111111111"
    private let deviceID = "device.id.h22222222222222222222222222222222"

    @Test func commandCarriesDurableUserAndDeviceCoordinates() async throws {
        let transport = makeTransport()
        let request = try await transport.commandRequest("Hello", turnID: "turn-1")
        let body = try jsonBody(request)
        let context = try #require(body["context"] as? [String: Any])

        #expect(context["entity_id"] as? String == userID)
        #expect(context["device_id"] as? String == deviceID)
        #expect(context["identity_authority"] as? String == "local-keychain")
        #expect(context["conversation_id"] as? String == "conversation-1")
        #expect(context["turn_id"] as? String == "turn-1")
    }

    @Test func cancellationCannotLoseTheOriginatingIdentity() async throws {
        let transport = makeTransport()
        let request = try await transport.cancellationRequest(
            turnID: "turn-2",
            requestID: "cancel-2",
            reason: "user_interrupted"
        )
        let body = try jsonBody(request)

        #expect(body["entity_id"] as? String == userID)
        #expect(body["device_id"] as? String == deviceID)
        #expect(body["identity_authority"] as? String == "local-keychain")
        #expect(body["run_id"] as? String == "conversation-1.run.turn-2")
    }

    @Test func ambientSignalCarriesIdentityAuthorityAndFreshness() async throws {
        let transport = makeTransport()
        let validUntil = Date(timeIntervalSince1970: 1_800_000_000)
        let request = try await transport.signalRequest(
            type: "weather.context.changed",
            data: ["condition": "clear"],
            contextScope: "ambient",
            validUntil: validUntil,
            eventID: "signal-1"
        )
        let body = try jsonBody(request)

        #expect(body["entity_id"] as? String == userID)
        #expect(body["device_id"] as? String == deviceID)
        #expect(body["identity_authority"] as? String == "local-keychain")
        #expect(body["context_scope"] as? String == "ambient")
        #expect(body["valid_until"] as? String == validUntil.ISO8601Format())
    }

    @Test func reconciliationCarriesDurableConversationAndEntityCoordinates() async throws {
        let request = try await makeTransport().reconciliationRequest()
        let url = try #require(request.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/api/v1/kernel/reconcile/conversation-1")
        #expect(components.queryItems == [URLQueryItem(name: "entity_id", value: userID)])
        #expect(request.value(forHTTPHeaderField: "x-hyper-core-operator") == "operator-token")
    }

    @Test func nativeActionReceiptCarriesTheExactDeviceAndInvocation() async throws {
        let actionData = try #require(#"{"schema_version":1,"invocation_id":"capability.invocation.haaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","entity_id":"user.id.hbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","device_id":"device.id.hcccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","conversation_id":"conversation-1","capability":"apple.application.open","action":"open_application","application":"spotify","bundle_id":"com.spotify.client","occurred_at":"2026-08-25T22:00:00.000Z"}"#.data(using: .utf8))
        let action = try JSONDecoder().decode(CoreDeviceActionRequested.self, from: actionData)
        let request = try await makeTransport().deviceActionReceiptRequest(
            action,
            success: true,
            message: "Opened spotify."
        )
        let body = try jsonBody(request)

        #expect(request.url?.path.hasSuffix("/device-actions/\(action.invocationID)/receipt") == true)
        #expect(body["invocation_id"] as? String == action.invocationID)
        #expect(body["device_id"] as? String == deviceID)
        #expect(body["bundle_id"] as? String == "com.spotify.client")
        #expect(body["success"] as? Bool == true)
    }

    @Test func decodesTypedMediaControlAction() throws {
        let data = try #require(#"{"schema_version":1,"invocation_id":"capability.invocation.haaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","entity_id":"user.id.hbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","device_id":"device.id.hcccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","conversation_id":"conversation-1","capability":"apple.media.control","action":"control_media","application":"spotify","bundle_id":"com.spotify.client","media_command":"previous","occurred_at":"2026-08-26T12:00:00.000Z"}"#.data(using: .utf8))
        let action = try JSONDecoder().decode(CoreDeviceActionRequested.self, from: data)

        #expect(action.capability == "apple.media.control")
        #expect(action.mediaCommand == "previous")
        #expect(action.volumeDirection == nil)
        #expect(action.amount == nil)
    }

    @Test func decodesTypedVolumeAdjustmentAction() throws {
        let data = try #require(#"{"schema_version":1,"invocation_id":"capability.invocation.haaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","entity_id":"user.id.hbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","device_id":"device.id.hcccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","conversation_id":"conversation-1","capability":"apple.audio.volume.adjust","action":"adjust_volume","application":"system_audio","bundle_id":"com.apple.systemevents","volume_direction":"down","amount":10,"occurred_at":"2026-08-26T12:00:00.000Z"}"#.data(using: .utf8))
        let action = try JSONDecoder().decode(CoreDeviceActionRequested.self, from: data)

        #expect(action.capability == "apple.audio.volume.adjust")
        #expect(action.volumeDirection == "down")
        #expect(action.amount == 10)
        #expect(action.mediaCommand == nil)
    }

    @Test func decodesTypedSpotifySearchAndResourcePlayActions() throws {
        let searchData = try #require(#"{"schema_version":1,"invocation_id":"capability.invocation.haaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","entity_id":"user.id.hbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","device_id":"device.id.hcccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","conversation_id":"conversation-1","capability":"spotify.catalog.search","action":"search_catalog","application":"spotify","bundle_id":"com.spotify.client","query":"Massive Attack Teardrop","occurred_at":"2026-08-27T12:00:00.000Z"}"#.data(using: .utf8))
        let search = try JSONDecoder().decode(CoreDeviceActionRequested.self, from: searchData)
        #expect(search.query == "Massive Attack Teardrop")
        #expect(search.resourceURI == nil)

        let playData = try #require(#"{"schema_version":1,"invocation_id":"capability.invocation.haaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","entity_id":"user.id.hbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","device_id":"device.id.hcccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","conversation_id":"conversation-1","capability":"spotify.resource.play","action":"play_resource","application":"spotify","bundle_id":"com.spotify.client","resource_uri":"spotify:track:0hDQV9X1Da5JrwhK8gu86p","occurred_at":"2026-08-27T12:00:00.000Z"}"#.data(using: .utf8))
        let play = try JSONDecoder().decode(CoreDeviceActionRequested.self, from: playData)
        #expect(play.resourceURI == "spotify:track:0hDQV9X1Da5JrwhK8gu86p")
        #expect(play.query == nil)
    }

    @Test func decodesCommandHandoffAndAuthoritativeReconciliation() throws {
        let responseData = try #require(#"{"success":true,"thought":"Mission started","actions":[{"tool":"start_mission","ok":true,"result":{"success":true,"status":"started","mission_id":"mission-42","objective":"Build the app"}}]}"#.data(using: .utf8))
        let response = try JSONDecoder().decode(CoreCommandResponse.self, from: responseData)
        #expect(response.actions?.first?.result?.missionID == "mission-42")

        let snapshotData = try #require(#"{"conversation_id":"conversation-1","entries":[{"id":"turn:1:user","kind":"you","text":"Build the app","at":"2026-08-25T01:00:00.000Z","turn_id":"turn-1"},{"id":"episode:2","kind":"core","text":"Mission started","at":"2026-08-25T01:00:01.000Z","mission_id":"conversation-1.run.turn-1"}],"missions":[{"mission_id":"mission-42","status":"running","objective":"Build the app","progress_percentage":25,"current_step_ids":["build"],"updated_at":"2026-08-25T01:00:02.000Z","plan_steps":[{"n":1,"title":"Inspect requirements","status":"done"},{"n":2,"title":"Build and verify","status":"active"}],"steps":[{"step_id":"build","title":"Build project","status":"running","retry_count":0}]}],"reconciled_at":"2026-08-25T01:00:03.000Z"}"#.data(using: .utf8))
        let snapshot = try JSONDecoder().decode(CoreReconciliationSnapshot.self, from: snapshotData)

        #expect(snapshot.entries.map(\.kind) == ["you", "core"])
        #expect(snapshot.missions.first?.missionID == "mission-42")
        #expect(snapshot.missions.first?.currentStepIDs == ["build"])
        #expect(snapshot.missions.first?.steps.first?.title == "Build project")
        #expect(snapshot.missions.first?.planSteps?.last?.title == "Build and verify")
    }

    @Test func selectsAReachableFallbackBeforeSendingACommand() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EndpointFallbackURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let transport = CoreCommandTransport(
            endpoint: URL(string: "https://offline.example/api/v1/kernel")!,
            fallbackEndpoints: [URL(string: "https://reachable.example/api/v1/kernel")!],
            operatorToken: "operator-token",
            entityID: userID,
            deviceID: deviceID,
            identityAuthority: "local-keychain",
            conversationID: "conversation-1",
            session: session
        )

        let response = try await transport.send("Hello", turnID: "turn-fallback")

        #expect(response.success)
        #expect(response.thought == "fallback-selected")
    }

    @Test func rejectsAReachable404BeforeSelectingTheKernelEndpoint() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WrongIngressFallbackURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let transport = CoreCommandTransport(
            endpoint: URL(string: "https://wrong-ingress.example/api/v1/kernel")!,
            fallbackEndpoints: [URL(string: "https://core.example/api/v1/kernel")!],
            operatorToken: "operator-token",
            entityID: userID,
            deviceID: deviceID,
            identityAuthority: "local-keychain",
            conversationID: "conversation-1",
            session: session
        )

        let response = try await transport.send("Hello", turnID: "turn-canonical")

        #expect(response.success)
        #expect(response.thought == "canonical-kernel-selected")
    }

    @Test func preservesBackendValidationEvidenceForOperatorDiagnostics() throws {
        let body = #"{"error":"Invalid signal event","issues":[{"message":"Unrecognized keys: device_id, identity_authority"}]}"#
        let error = CoreCommandTransport.httpFailure(
            statusCode: 400,
            data: try #require(body.data(using: .utf8))
        )

        #expect(error == .httpFailure(
            statusCode: 400,
            message: "Invalid signal event: Unrecognized keys: device_id, identity_authority"
        ))
        #expect(error.localizedDescription.contains("HTTP 400"))
        #expect(error.localizedDescription.contains("device_id"))
        #expect(error.operatorTitle == "Core request rejected")
    }

    @Test func commandSurfacesValidationIssuesInsteadOfCollapsingThemIntoARunFailure() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CommandValidationFailureURLProtocol.self]
        let transport = CoreCommandTransport(
            endpoint: URL(string: "https://core.example/api/v1/kernel")!,
            operatorToken: "operator-token",
            entityID: userID,
            deviceID: deviceID,
            identityAuthority: "local-keychain",
            conversationID: "conversation-1",
            session: URLSession(configuration: configuration)
        )

        await #expect(throws: CoreCommandTransportError.httpFailure(
            statusCode: 400,
            message: "Invalid command envelope: missing conversation effect"
        )) {
            _ = try await transport.send("Hello", turnID: "turn-invalid")
        }
    }

    @Test func authorizationFailureHasAnExplicitOperatorTitle() {
        let error = CoreCommandTransportError.httpFailure(statusCode: 401, message: "Invalid token")
        #expect(error.operatorTitle == "Core authorization failed")
    }

    @Test func signalPublicationSurfacesTheBackendValidationFailure() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SignalValidationFailureURLProtocol.self]
        let transport = CoreCommandTransport(
            endpoint: URL(string: "https://core.example/api/v1/kernel")!,
            operatorToken: "operator-token",
            entityID: userID,
            deviceID: deviceID,
            identityAuthority: "local-keychain",
            conversationID: "conversation-1",
            session: URLSession(configuration: configuration)
        )

        await #expect(throws: CoreCommandTransportError.httpFailure(
            statusCode: 400,
            message: "Invalid signal event: Unrecognized key: device_id"
        )) {
            _ = try await transport.publishSignal(
                type: "device.clock.context.changed",
                data: ["local_time": "14:30"],
                eventID: "signal-transport-test"
            )
        }
    }

    @Test func activityStreamSurfacesTheBackendAuthorizationFailure() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ActivityAuthorizationFailureURLProtocol.self]
        let transport = CoreCommandTransport(
            endpoint: URL(string: "https://core.example/api/v1/kernel")!,
            operatorToken: "expired-token",
            entityID: userID,
            deviceID: deviceID,
            identityAuthority: "local-keychain",
            conversationID: "conversation-1",
            session: URLSession(configuration: configuration)
        )

        let events = await transport.activityEvents()
        await #expect(throws: CoreCommandTransportError.httpFailure(
            statusCode: 401,
            message: "Invalid or expired token"
        )) {
            for try await _ in events {}
        }
    }

    private func makeTransport() -> CoreCommandTransport {
        CoreCommandTransport(
            endpoint: URL(string: "https://core.example.invalid/api/v1/kernel")!,
            operatorToken: "operator-token",
            entityID: userID,
            deviceID: deviceID,
            identityAuthority: "local-keychain",
            conversationID: "conversation-1"
        )
    }

    private func jsonBody(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}

private final class EndpointFallbackURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard request.url?.host == "reachable.example" else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }

        let isCommand = request.url?.path.hasSuffix("/command") == true
        let body = isCommand
            ? #"{"success":true,"thought":"fallback-selected","stop_reason":null,"response_id":"response-1"}"#.data(using: .utf8)!
            : Data()
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["content-type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class WrongIngressFallbackURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let isCanonicalCore = request.url?.host == "core.example"
        let isCommand = request.url?.path.hasSuffix("/command") == true
        let status = isCanonicalCore ? 200 : 404
        let body = isCanonicalCore && isCommand
            ? #"{"success":true,"thought":"canonical-kernel-selected","stop_reason":null,"response_id":"response-canonical"}"#.data(using: .utf8)!
            : Data()
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["content-type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class SignalValidationFailureURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let isSignal = request.url?.path.hasSuffix("/signals") == true
        let status = isSignal ? 400 : 200
        let body = isSignal
            ? #"{"error":"Invalid signal event","issues":[{"message":"Unrecognized key: device_id"}]}"#.data(using: .utf8)!
            : Data()
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["content-type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class CommandValidationFailureURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let isCommand = request.url?.path.hasSuffix("/command") == true
        let status = isCommand ? 400 : 200
        let body = isCommand
            ? #"{"error":"Invalid command envelope","issues":[{"message":"missing conversation effect"}]}"#.data(using: .utf8)!
            : Data()
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["content-type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class ActivityAuthorizationFailureURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let isStream = request.url?.path.contains("/stream/") == true
        let status = isStream ? 401 : 200
        let body = isStream
            ? #"{"error":"Invalid or expired token"}"#.data(using: .utf8)!
            : Data()
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["content-type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
