import Foundation

public enum IslandState: String, CaseIterable, Codable, Sendable {
    case idle
    case listening
    case thinking
    case proposing
    case awaitingApproval
    case executing
    case complete
    case speaking
    case failure
}

public struct IslandPresentation: Equatable, Sendable {
    public let state: IslandState
    public let title: String
    public let detail: String?
    public let progress: Double?
    public let correlationID: String?

    public init(
        state: IslandState,
        title: String,
        detail: String? = nil,
        progress: Double? = nil,
        correlationID: String? = nil
    ) {
        self.state = state
        self.title = title
        self.detail = detail
        self.progress = progress
        self.correlationID = correlationID
    }

    public static let idle = IslandPresentation(
        state: .idle,
        title: "Core",
        detail: "Available"
    )
}
