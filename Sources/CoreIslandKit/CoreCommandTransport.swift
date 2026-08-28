import Foundation

public struct CoreCommandResponse: Decodable, Equatable, Sendable {
    public let success: Bool
    public let thought: String
    public let actions: [CoreCommandAction]?
    public let stopReason: String?
    public let responseID: String?

    private enum CodingKeys: String, CodingKey {
        case success, actions
        case thought
        case stopReason = "stop_reason"
        case responseID = "response_id"
    }
}

public struct CoreCommandAction: Decodable, Equatable, Sendable {
    public let tool: String
    public let ok: Bool
    public let result: CoreToolResult?
}

/// Bounded operator-visible fields returned by governed tools. The backend
/// deliberately strips arbitrary tool payloads before they reach this client.
public struct CoreToolResult: Decodable, Equatable, Sendable {
    public let success: Bool?
    public let status: String?
    public let missionID: String?
    public let objective: String?
    public let path: String?
    public let projectPath: String?
    public let runtimeURL: String?
    public let exitCode: Int?
    public let timedOut: Bool?
    public let output: String?
    public let error: String?
    public let message: String?
    public let note: String?
    public let text: String?

    private enum CodingKeys: String, CodingKey {
        case success, status, objective, path, output, error, message, note
        case missionID = "mission_id"
        case projectPath = "project_path"
        case runtimeURL = "runtime_url"
        case exitCode = "exit_code"
        case timedOut = "timed_out"
    }

    public init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer(),
           let value = try? container.decode(String.self) {
            success = nil
            status = nil
            missionID = nil
            objective = nil
            path = nil
            projectPath = nil
            runtimeURL = nil
            exitCode = nil
            timedOut = nil
            output = nil
            error = nil
            message = nil
            note = nil
            text = value
            return
        }

        let values = try decoder.container(keyedBy: CodingKeys.self)
        success = try values.decodeIfPresent(Bool.self, forKey: .success)
        status = try values.decodeIfPresent(String.self, forKey: .status)
        missionID = try values.decodeIfPresent(String.self, forKey: .missionID)
        objective = try values.decodeIfPresent(String.self, forKey: .objective)
        path = try values.decodeIfPresent(String.self, forKey: .path)
        projectPath = try values.decodeIfPresent(String.self, forKey: .projectPath)
        runtimeURL = try values.decodeIfPresent(String.self, forKey: .runtimeURL)
        exitCode = try values.decodeIfPresent(Int.self, forKey: .exitCode)
        timedOut = try values.decodeIfPresent(Bool.self, forKey: .timedOut)
        output = try values.decodeIfPresent(String.self, forKey: .output)
        error = try values.decodeIfPresent(String.self, forKey: .error)
        message = try values.decodeIfPresent(String.self, forKey: .message)
        note = try values.decodeIfPresent(String.self, forKey: .note)
        text = nil
    }

    public var visibleDetail: String? {
        let candidates = [error, output, message, note, text, runtimeURL, projectPath, path, status]
        return candidates.compactMap { $0 }.first
    }
}

public struct CoreCommandErrorResponse: Decodable, Equatable, Sendable {
    public let error: String?
    public let message: String?
    public let thought: String?
    public let stopReason: String?

    private enum CodingKeys: String, CodingKey {
        case error
        case message
        case thought
        case stopReason = "stop_reason"
    }
}

public enum CoreCommandTransportError: LocalizedError, Equatable {
    case invalidResponse
    case httpFailure(statusCode: Int, message: String)
    case coreRunFailed(message: String, stopReason: String?)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "Core returned an invalid response."
        case .httpFailure(let statusCode, let message):
            "Core returned HTTP \(statusCode): \(message)"
        case .coreRunFailed(let message, let stopReason):
            if let stopReason { "\(message) (\(stopReason))" } else { message }
        }
    }

    public var operatorTitle: String {
        switch self {
        case .invalidResponse:
            "Core response invalid"
        case .httpFailure(let statusCode, _):
            if statusCode == 401 || statusCode == 403 {
                "Core authorization failed"
            } else {
                "Core request rejected"
            }
        case .coreRunFailed:
            "Core run stopped"
        }
    }
}

public struct CoreRunStep: Decodable, Equatable, Sendable {
    public let stepType: String
    public let tool: String?
    public let toolCallID: String?
    public let arguments: CoreRunStepArguments?
    public let result: CoreToolResult?
    public let ok: Bool?
    public let progress: Double?
    public let error: String?
    public let stopReason: String?
    public let missionID: String?
    public let iteration: Int?
    public let verifyPassed: Bool?
    public let durationMilliseconds: Int?
    public let replayed: Bool?
    public let turnID: String?

    private enum CodingKeys: String, CodingKey {
        case stepType = "step_type"
        case tool, ok, progress, error, args, result
        case toolCallID = "tool_call_id"
        case stopReason = "stop_reason"
        case missionID = "mission_id"
        case iteration
        case verifyPassed = "verify_passed"
        case durationMilliseconds = "duration_ms"
        case replayed
        case turnID = "turn_id"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        stepType = try values.decode(String.self, forKey: .stepType)
        tool = try values.decodeIfPresent(String.self, forKey: .tool)
        toolCallID = try values.decodeIfPresent(String.self, forKey: .toolCallID)
        arguments = try values.decodeIfPresent(CoreRunStepArguments.self, forKey: .args)
        result = try values.decodeIfPresent(CoreToolResult.self, forKey: .result)
        ok = try values.decodeIfPresent(Bool.self, forKey: .ok)
        progress = try values.decodeIfPresent(Double.self, forKey: .progress)
        error = try values.decodeIfPresent(String.self, forKey: .error)
        stopReason = try values.decodeIfPresent(String.self, forKey: .stopReason)
        missionID = try values.decodeIfPresent(String.self, forKey: .missionID)
        iteration = try values.decodeIfPresent(Int.self, forKey: .iteration)
        verifyPassed = try values.decodeIfPresent(Bool.self, forKey: .verifyPassed)
        durationMilliseconds = try values.decodeIfPresent(Int.self, forKey: .durationMilliseconds)
        replayed = try values.decodeIfPresent(Bool.self, forKey: .replayed)
        turnID = try values.decodeIfPresent(String.self, forKey: .turnID)
    }
}

public struct CoreRunStepArguments: Decodable, Equatable, Sendable {
    public let name: String?
    public let path: String?
    public let filePath: String?
    public let projectPath: String?
    public let command: String?

    private enum CodingKeys: String, CodingKey {
        case name, path, command
        case filePath = "file_path"
        case projectPath = "project_path"
    }

    public var visibleDetail: String? {
        command ?? path ?? filePath ?? projectPath
    }
}

public struct CoreTokenFrame: Decodable, Equatable, Sendable {
    public let channel: String?
    public let type: String
    public let text: String?
    public let replayed: Bool?
    public let turnID: String?
    public let usage: CoreTokenUsage?
    public let generation: CoreGenerationFrame?

    private enum CodingKeys: String, CodingKey {
        case channel, type, text, replayed, usage, generation
        case turnID = "turn_id"
    }
}

public struct CoreTokenUsage: Decodable, Equatable, Sendable {
    public let promptTokens: Int?
    public let completionTokens: Int?
    public let totalTokens: Int?
    public let promptTokensDetails: CorePromptTokenDetails?

    private enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case totalTokens = "total_tokens"
        case promptTokensDetails = "prompt_tokens_details"
    }
}

public struct CorePromptTokenDetails: Decodable, Equatable, Sendable {
    public let cachedTokens: Int?

    private enum CodingKeys: String, CodingKey {
        case cachedTokens = "cached_tokens"
    }
}

public struct CoreGenerationFrame: Decodable, Equatable, Sendable {
    public let model: String
    public let latencyMS: Double
    public let usageEventID: String

    private enum CodingKeys: String, CodingKey {
        case model
        case latencyMS = "latency_ms"
        case usageEventID = "usage_event_id"
    }
}

public struct CoreMessageFrame: Equatable, Sendable {
    public let text: String
    public let replayed: Bool
    public let turnID: String?
    public let missionID: String?
    public let deferred: Bool
    public let status: String?
    public let channel: String?
    public let eventType: String?
}

public struct CoreHistoryEntry: Decodable, Equatable, Sendable {
    public let id: String
    public let kind: String
    public let text: String
    public let at: String
    public let turnID: String?
    public let missionID: String?
    public let responseID: String?
    public let channel: String?
    public let eventType: String?

    private enum CodingKeys: String, CodingKey {
        case id, kind, text, at, channel
        case turnID = "turn_id"
        case missionID = "mission_id"
        case responseID = "response_id"
        case eventType = "event_type"
    }
}

public struct CoreReconciledMissionStep: Decodable, Equatable, Sendable {
    public let stepID: String
    public let title: String
    public let status: String
    public let error: String?
    public let retryCount: Int
    public let updatedAt: String?

    private enum CodingKeys: String, CodingKey {
        case title, status, error
        case stepID = "step_id"
        case retryCount = "retry_count"
        case updatedAt = "updated_at"
    }
}

public struct CoreReconciledMission: Decodable, Equatable, Sendable {
    public let missionID: String
    public let status: String
    public let objective: String
    public let progressPercentage: Int
    public let currentStepIDs: [String]
    public let updatedAt: String
    public let steps: [CoreReconciledMissionStep]
    public let planSteps: [CorePlanStep]?

    private enum CodingKeys: String, CodingKey {
        case status, objective, steps
        case missionID = "mission_id"
        case progressPercentage = "progress_percentage"
        case currentStepIDs = "current_step_ids"
        case updatedAt = "updated_at"
        case planSteps = "plan_steps"
    }
}

public struct CoreReconciliationSnapshot: Decodable, Equatable, Sendable {
    public let conversationID: String
    public let entries: [CoreHistoryEntry]
    public let missions: [CoreReconciledMission]
    public let reconciledAt: String

    private enum CodingKeys: String, CodingKey {
        case entries, missions
        case conversationID = "conversation_id"
        case reconciledAt = "reconciled_at"
    }
}

public struct CorePlanStep: Decodable, Equatable, Sendable {
    public let number: Int
    public let title: String
    public let status: String
    public let note: String?

    private enum CodingKeys: String, CodingKey {
        case number = "n"
        case title, status, note
    }
}

public struct CorePlanFrame: Decodable, Equatable, Sendable {
    public let missionID: String
    public let conversationID: String?
    public let turnID: String?
    public let steps: [CorePlanStep]
    public let changedStep: Int?
    public let changedStatus: String?
    public let timestamp: Double?

    private enum CodingKeys: String, CodingKey {
        case missionID = "mission_id"
        case conversationID = "conversation_id"
        case turnID = "turn_id"
        case steps
        case changedStep = "step"
        case changedStatus = "status"
        case timestamp
    }

    public var completedCount: Int {
        steps.lazy.filter { $0.status == "done" }.count
    }

    public var currentStep: CorePlanStep? {
        if let changedStep {
            return steps.first { $0.number == changedStep }
        }
        return steps.first { $0.status == "active" }
            ?? steps.first { $0.status == "pending" }
            ?? steps.last
    }
}

public struct CoreSignalResponse: Decodable, Equatable, Sendable {
    public let success: Bool
    public let eventID: String
    public let status: String

    private enum CodingKeys: String, CodingKey {
        case success, status
        case eventID = "event_id"
    }
}

public struct CoreCommandCancellationResponse: Decodable, Equatable, Sendable {
    public let accepted: Bool
    public let duplicate: Bool
    public let runID: String
    public let turnID: String
    public let status: String

    private enum CodingKeys: String, CodingKey {
        case accepted, duplicate, status
        case runID = "run_id"
        case turnID = "turn_id"
    }
}

public struct CoreDeviceActionRequested: Decodable, Equatable, Sendable {
    public let schemaVersion: Int
    public let invocationID: String
    public let entityID: String
    public let deviceID: String
    public let conversationID: String
    public let turnID: String?
    public let capability: String
    public let action: String
    public let application: String
    public let bundleID: String
    public let mediaCommand: String?
    public let query: String?
    public let resourceURI: String?
    public let volumeDirection: String?
    public let amount: Int?
    public let occurredAt: String

    private enum CodingKeys: String, CodingKey {
        case capability, action, application, amount
        case schemaVersion = "schema_version"
        case invocationID = "invocation_id"
        case entityID = "entity_id"
        case deviceID = "device_id"
        case conversationID = "conversation_id"
        case turnID = "turn_id"
        case bundleID = "bundle_id"
        case mediaCommand = "media_command"
        case query
        case resourceURI = "resource_uri"
        case volumeDirection = "volume_direction"
        case occurredAt = "occurred_at"
    }
}

public enum CoreActivityEvent: Equatable, Sendable {
    case step(CoreRunStep)
    case token(CoreTokenFrame)
    case plan(CorePlanFrame)
    case coreMessage(CoreMessageFrame)
    case deviceAction(CoreDeviceActionRequested)
    case ceiling
}

public actor CoreCommandTransport {
    private let endpoint: URL
    private let fallbackEndpoints: [URL]
    private let operatorToken: String
    private let entityID: String
    private let deviceID: String
    private let identityAuthority: String
    private let conversationID: String
    private let session: URLSession
    private var selectedEndpoint: URL?

    public init(
        endpoint: URL,
        fallbackEndpoints: [URL] = [],
        operatorToken: String,
        entityID: String,
        deviceID: String,
        identityAuthority: String,
        conversationID: String,
        session: URLSession = .shared
    ) {
        self.endpoint = endpoint
        self.fallbackEndpoints = fallbackEndpoints.filter { $0 != endpoint }
        self.operatorToken = operatorToken
        self.entityID = entityID
        self.deviceID = deviceID
        self.identityAuthority = identityAuthority
        self.conversationID = conversationID
        self.session = session
    }

    public func send(_ command: String, turnID: String = UUID().uuidString) async throws -> CoreCommandResponse {
        let selectedEndpoint = try await resolveEndpoint()
        let request = try commandRequest(command, turnID: turnID, endpoint: selectedEndpoint)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            invalidate(selectedEndpoint)
            // Never replay a command automatically: the server may have
            // accepted the effect before the connection failed. The next
            // turn may select another ingress after this one is invalidated.
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            throw CoreCommandTransportError.invalidResponse
        }

        let decoder = JSONDecoder()
        if (200..<300).contains(http.statusCode) {
            return try decoder.decode(CoreCommandResponse.self, from: data)
        }

        let failure = try? decoder.decode(CoreCommandErrorResponse.self, from: data)
        if failure?.stopReason != nil || failure?.thought != nil {
            throw CoreCommandTransportError.coreRunFailed(
                message: failure?.message ?? failure?.thought ?? failure?.error ?? "Core returned HTTP \(http.statusCode).",
                stopReason: failure?.stopReason
            )
        }
        throw Self.httpFailure(statusCode: http.statusCode, data: data)
    }

    /// Requests cancellation of the exact run created by `send(_:turnID:)`.
    /// Reusing the same request ID is safe; the backend keeps one bounded
    /// cancellation tombstone so a retry cannot cancel an unrelated later turn.
    public func cancel(
        turnID: String,
        requestID: String = "cancel.\(UUID().uuidString.lowercased())",
        reason: String = "user_interrupted"
    ) async throws -> CoreCommandCancellationResponse {
        let selectedEndpoint = try await resolveEndpoint()
        let request = try cancellationRequest(
            turnID: turnID,
            requestID: requestID,
            reason: reason,
            endpoint: selectedEndpoint
        )

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            invalidate(selectedEndpoint)
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            throw CoreCommandTransportError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.httpFailure(statusCode: http.statusCode, data: data)
        }
        return try JSONDecoder().decode(CoreCommandCancellationResponse.self, from: data)
    }

    /// Publishes an entity-correlated ambient observation without starting a
    /// second agent loop. Core receives it through the same UES/HyperBus
    /// boundary that supplies Fusion's present-moment context.
    public func publishSignal(
        type: String,
        data: [String: String],
        contextScope: String = "ambient",
        validUntil: Date? = nil,
        eventID: String = "signal.\(UUID().uuidString.lowercased())"
    ) async throws -> CoreSignalResponse {
        let selectedEndpoint = try await resolveEndpoint()
        let request = try signalRequest(
            type: type,
            data: data,
            contextScope: contextScope,
            validUntil: validUntil,
            eventID: eventID,
            endpoint: selectedEndpoint
        )

        let (responseData, response): (Data, URLResponse)
        do {
            (responseData, response) = try await session.data(for: request)
        } catch {
            invalidate(selectedEndpoint)
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            throw CoreCommandTransportError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.httpFailure(statusCode: http.statusCode, data: responseData)
        }
        return try JSONDecoder().decode(CoreSignalResponse.self, from: responseData)
    }

    /// Returns the independently observed native execution receipt for one
    /// device-targeted capability request. The invocation id is the idempotency
    /// coordinate; Core, not the Mac client, owns completion authority.
    public func sendDeviceActionReceipt(
        _ action: CoreDeviceActionRequested,
        success: Bool,
        message: String
    ) async throws {
        let selectedEndpoint = try await resolveEndpoint()
        let request = try deviceActionReceiptRequest(
            action,
            success: success,
            message: message,
            endpoint: selectedEndpoint
        )
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            invalidate(selectedEndpoint)
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            throw CoreCommandTransportError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.httpFailure(statusCode: http.statusCode, data: data)
        }
    }

    /// Rebuilds durable conversation and mission state after a process restart
    /// or activity-stream gap. This never recreates token deltas; PostgreSQL is
    /// authoritative for the transcript and mission projection returned here.
    public func reconcile() async throws -> CoreReconciliationSnapshot {
        let selectedEndpoint = try await resolveEndpoint()
        let request = try reconciliationRequest(endpoint: selectedEndpoint)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            invalidate(selectedEndpoint)
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            throw CoreCommandTransportError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.httpFailure(statusCode: http.statusCode, data: data)
        }
        return try JSONDecoder().decode(CoreReconciliationSnapshot.self, from: data)
    }

    func commandRequest(_ command: String, turnID: String) throws -> URLRequest {
        try commandRequest(command, turnID: turnID, endpoint: endpoint)
    }

    private func commandRequest(_ command: String, turnID: String, endpoint: URL) throws -> URLRequest {
        var request = URLRequest(url: endpoint.appending(path: "command"))
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(operatorToken, forHTTPHeaderField: "x-hyper-core-operator")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "command": command,
            "context": [
                "entity_id": entityID,
                "device_id": deviceID,
                "identity_authority": identityAuthority,
                "conversation_id": conversationID,
                "session_id": conversationID,
                "turn_id": turnID,
                "request_id": "\(conversationID).run.\(turnID)",
                "run_id": "\(conversationID).run.\(turnID)",
                "channel": "text",
                "source": "core-island-macos",
            ],
        ])
        return request
    }

    func cancellationRequest(turnID: String, requestID: String, reason: String) throws -> URLRequest {
        try cancellationRequest(turnID: turnID, requestID: requestID, reason: reason, endpoint: endpoint)
    }

    private func cancellationRequest(
        turnID: String,
        requestID: String,
        reason: String,
        endpoint: URL
    ) throws -> URLRequest {
        let runID = "\(conversationID).run.\(turnID)"
        var request = URLRequest(url: endpoint.appending(path: "cancel"))
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(operatorToken, forHTTPHeaderField: "x-hyper-core-operator")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "run_id": runID,
            "turn_id": turnID,
            "conversation_id": conversationID,
            "entity_id": entityID,
            "device_id": deviceID,
            "identity_authority": identityAuthority,
            "request_id": requestID,
            "reason": reason,
        ])
        return request
    }

    func signalRequest(
        type: String,
        data: [String: String],
        contextScope: String,
        validUntil: Date?,
        eventID: String
    ) throws -> URLRequest {
        try signalRequest(
            type: type,
            data: data,
            contextScope: contextScope,
            validUntil: validUntil,
            eventID: eventID,
            endpoint: endpoint
        )
    }

    private func signalRequest(
        type: String,
        data: [String: String],
        contextScope: String,
        validUntil: Date?,
        eventID: String,
        endpoint: URL
    ) throws -> URLRequest {
        var request = URLRequest(url: endpoint.appending(path: "signals"))
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(operatorToken, forHTTPHeaderField: "x-hyper-core-operator")
        var body: [String: Any] = [
            "event_id": eventID,
            "agentId": "application.core-island-macos",
            "signal_type": type,
            "entity_id": entityID,
            "device_id": deviceID,
            "identity_authority": identityAuthority,
            "data": data,
            "context_scope": contextScope,
            "requires_attention": false,
        ]
        if let validUntil { body["valid_until"] = validUntil.ISO8601Format() }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func reconciliationRequest() throws -> URLRequest {
        try reconciliationRequest(endpoint: endpoint)
    }

    func deviceActionReceiptRequest(
        _ action: CoreDeviceActionRequested,
        success: Bool,
        message: String
    ) throws -> URLRequest {
        try deviceActionReceiptRequest(
            action,
            success: success,
            message: message,
            endpoint: endpoint
        )
    }

    private func deviceActionReceiptRequest(
        _ action: CoreDeviceActionRequested,
        success: Bool,
        message: String,
        endpoint: URL
    ) throws -> URLRequest {
        var request = URLRequest(
            url: endpoint
                .appending(path: "device-actions")
                .appending(path: action.invocationID)
                .appending(path: "receipt")
        )
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(operatorToken, forHTTPHeaderField: "x-hyper-core-operator")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "schema_version": 1,
            "invocation_id": action.invocationID,
            "device_id": deviceID,
            "success": success,
            "application": action.application,
            "bundle_id": action.bundleID,
            "message": String(message.prefix(1_024)),
            "occurred_at": Date().ISO8601Format(),
        ])
        return request
    }

    private func reconciliationRequest(endpoint: URL) throws -> URLRequest {
        var components = URLComponents(
            url: endpoint.appending(path: "reconcile").appending(path: conversationID),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "entity_id", value: entityID)]
        guard let url = components?.url else {
            throw CoreCommandTransportError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "accept")
        request.setValue(operatorToken, forHTTPHeaderField: "x-hyper-core-operator")
        return request
    }

    public func activityEvents() -> AsyncThrowingStream<CoreActivityEvent, Error> {
        let operatorToken = self.operatorToken
        let conversationID = self.conversationID
        let session = self.session

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let endpoint = try await self.resolveEndpoint()
                    var components = URLComponents(
                        url: endpoint.appending(path: "stream").appending(path: "*"),
                        resolvingAgainstBaseURL: false
                    )
                    components?.queryItems = [URLQueryItem(name: "conversation_id", value: conversationID)]
                    guard let url = components?.url else {
                        throw CoreCommandTransportError.invalidResponse
                    }

                    var request = URLRequest(url: url)
                    request.timeoutInterval = 86_400
                    request.setValue("text/event-stream", forHTTPHeaderField: "accept")
                    request.setValue(operatorToken, forHTTPHeaderField: "x-hyper-core-operator")

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw CoreCommandTransportError.invalidResponse
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        var responseData = Data()
                        responseData.reserveCapacity(1_024)
                        for try await byte in bytes {
                            responseData.append(byte)
                            if responseData.count >= 64 * 1_024 { break }
                        }
                        throw Self.httpFailure(statusCode: http.statusCode, data: responseData)
                    }

                    var eventName = "message"
                    var dataLines: [String] = []
                    for try await line in bytes.lines {
                        guard !Task.isCancelled else { break }
                        // Foundation's AsyncLineSequence omits blank lines on
                        // macOS. A new `event:` line is therefore the reliable
                        // frame boundary for this SSE stream.
                        if line.hasPrefix("event:") {
                            if let event = Self.decodeActivityEvent(
                                name: eventName,
                                data: dataLines.joined(separator: "\n")
                            ) {
                                continuation.yield(event)
                            }
                            dataLines.removeAll(keepingCapacity: true)
                            eventName = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            dataLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                            // Hyper's activity contract emits one JSON value
                            // per event. Decode as soon as that value is whole
                            // so the UI never waits for the following frame.
                            if let event = Self.decodeActivityEvent(
                                name: eventName,
                                data: dataLines.joined(separator: "\n")
                            ) {
                                continuation.yield(event)
                                eventName = "message"
                                dataLines.removeAll(keepingCapacity: true)
                            }
                        } else if line.hasPrefix(":"), let event = Self.decodeActivityEvent(
                            name: eventName,
                            data: dataLines.joined(separator: "\n")
                        ) {
                            continuation.yield(event)
                            eventName = "message"
                            dataLines.removeAll(keepingCapacity: true)
                        } else if line.isEmpty {
                            if let event = Self.decodeActivityEvent(
                                name: eventName,
                                data: dataLines.joined(separator: "\n")
                            ) {
                                continuation.yield(event)
                            }
                            eventName = "message"
                            dataLines.removeAll(keepingCapacity: true)
                        }
                    }
                    if let event = Self.decodeActivityEvent(
                        name: eventName,
                        data: dataLines.joined(separator: "\n")
                    ) {
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    self.invalidateSelection()
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func resolveEndpoint() async throws -> URL {
        if let selectedEndpoint { return selectedEndpoint }

        var lastError: Error = CoreCommandTransportError.invalidResponse
        for candidate in [endpoint] + fallbackEndpoints {
            do {
                var request = URLRequest(url: candidate)
                request.httpMethod = "GET"
                request.timeoutInterval = 1.5
                request.setValue(operatorToken, forHTTPHeaderField: "x-hyper-core-operator")
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw CoreCommandTransportError.invalidResponse
                }
                // Reachability is not route identity. A reverse proxy's
                // default virtual host can return a perfectly reachable 404,
                // which previously pinned every command and activity stream to
                // the wrong service. The kernel root has a read-only GET
                // contract, so only its successful response selects an ingress.
                guard (200..<300).contains(http.statusCode) else {
                    throw Self.httpFailure(statusCode: http.statusCode, data: data)
                }
                selectedEndpoint = candidate
                return candidate
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func invalidate(_ candidate: URL) {
        if selectedEndpoint == candidate { selectedEndpoint = nil }
    }

    private func invalidateSelection() {
        selectedEndpoint = nil
    }

    static func httpFailure(statusCode: Int, data: Data) -> CoreCommandTransportError {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let primary = ["message", "thought", "error"]
            .compactMap { object?[$0] as? String }
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let issue = (object?["issues"] as? [[String: Any]])?
            .compactMap { $0["message"] as? String }
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let message = [primary, issue]
            .compactMap { $0 }
            .joined(separator: ": ")
        return .httpFailure(
            statusCode: statusCode,
            message: message.isEmpty ? "The response did not include an error message." : message
        )
    }

    static func decodeActivityEvent(name: String, data: String) -> CoreActivityEvent? {
        guard let payload = data.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        switch name {
        case "step":
            return try? .step(decoder.decode(CoreRunStep.self, from: payload))
        case "token":
            return try? .token(decoder.decode(CoreTokenFrame.self, from: payload))
        case "plan":
            return try? .plan(decoder.decode(CorePlanFrame.self, from: payload))
        case "core_message":
            guard
                let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
                let text = (object["text"] ?? object["message"] ?? object["content"]) as? String,
                !text.isEmpty
            else { return nil }
            return .coreMessage(CoreMessageFrame(
                text: text,
                replayed: object["replayed"] as? Bool ?? false,
                turnID: object["turn_id"] as? String,
                missionID: object["mission_id"] as? String,
                deferred: object["deferred"] as? Bool ?? false,
                status: object["status"] as? String,
                channel: object["channel"] as? String,
                eventType: object["event_type"] as? String
            ))
        case "device_action":
            return try? .deviceAction(decoder.decode(CoreDeviceActionRequested.self, from: payload))
        case "ceiling":
            return .ceiling
        default:
            return nil
        }
    }
}
