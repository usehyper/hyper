import Foundation

public struct IslandPresentationReducer: Sendable {
    public init() {}

    public func reduce(current: IslandPresentation, event: CoreEvent) -> IslandPresentation {
        let coordinate = event.coordinate.lowercased()
        let detail = event.message ?? event.metadata["detail"]

        if coordinate.hasPrefix("conversation.voice.listening")
            || coordinate.hasPrefix("voice.input.listening")
            || coordinate.hasPrefix("conversation.response.streaming")
            || coordinate.hasPrefix("voice.output.speaking")
        {
            // Voice is an independent I/O channel. It must never replace the
            // operational projection: Core may listen or speak while idle or
            // while one or more durable missions continue in the background.
            return current
        }
        if coordinate.hasPrefix("agent.loop.iteration") || coordinate.hasPrefix("cognition.reasoning") {
            return presentation(.thinking, "Core is thinking", detail, event)
        }
        if coordinate.hasPrefix("agent.proposal") || coordinate.hasPrefix("mission.proposed") || coordinate.hasPrefix("effect.proposed") {
            return presentation(.proposing, "Proposal ready", detail, event, includeActivitySurfaces: false)
        }
        if coordinate.hasPrefix("agent.loop.tool") || coordinate.hasPrefix("mission.step") || coordinate.hasPrefix("artifact.runtime") {
            return presentation(.executing, event.metadata["label"] ?? "Core is working", detail, event)
        }
        if coordinate.hasPrefix("approval.requested") || coordinate.hasPrefix("effect.approval.requested") {
            return presentation(.awaitingApproval, "Approval required", detail, event, includeActivitySurfaces: false)
        }
        if coordinate.hasPrefix("mission.completed") || coordinate.hasSuffix(".completed") || coordinate.hasSuffix(".succeeded") {
            return presentation(.complete, event.metadata["label"] ?? "Work complete", detail, event)
        }
        if coordinate.hasPrefix("mission.failed") || coordinate.hasSuffix(".failed") || coordinate.hasSuffix(".error") {
            return presentation(.failure, event.metadata["label"] ?? "Something failed", detail, event)
        }
        if coordinate.hasPrefix("conversation.idle") || coordinate.hasPrefix("runtime.ready") {
            return .idle
        }
        return current
    }

    private func presentation(
        _ state: IslandState,
        _ title: String,
        _ detail: String?,
        _ event: CoreEvent,
        includeActivitySurfaces: Bool = true
    ) -> IslandPresentation {
        IslandPresentation(
            state: state,
            title: title,
            detail: detail,
            progress: event.progress,
            correlationID: event.correlationID,
            contextTitle: event.metadata["app"] ?? event.metadata["tool"] ?? event.metadata["artifact"],
            contextDetail: event.metadata["action"] ?? event.metadata["context"],
            activitySurfaces: includeActivitySurfaces ? activitySurfaces(for: event) : []
        )
    }

    private func activitySurfaces(for event: CoreEvent) -> [IslandActivitySurface] {
        var surfaces: [IslandActivitySurface] = []
        if
            let encoded = event.metadata["activity_surfaces"],
            let data = encoded.data(using: .utf8),
            let projected = try? JSONDecoder().decode([IslandActivitySurface].self, from: data)
        {
            surfaces.append(contentsOf: projected)
        }
        if let app = event.metadata["app"] ?? event.metadata["tool"] ?? event.metadata["artifact"] {
            if !surfaces.contains(where: { $0.app.caseInsensitiveCompare(app) == .orderedSame }) {
                surfaces.append(IslandActivitySurface(
                    id: "\(event.id)-primary",
                    app: app,
                    title: event.metadata["action"] ?? event.message ?? "Active",
                    detail: event.metadata["context"]
                ))
            }
        }
        if let app = event.metadata["secondary_app"] {
            if !surfaces.contains(where: { $0.app.caseInsensitiveCompare(app) == .orderedSame }) {
                surfaces.append(IslandActivitySurface(
                    id: "\(event.id)-secondary",
                    app: app,
                    title: event.metadata["secondary_action"] ?? "Active",
                    detail: event.metadata["secondary_context"]
                ))
            }
        }
        return surfaces
    }
}
