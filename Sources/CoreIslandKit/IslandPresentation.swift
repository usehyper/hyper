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

/// macOS projection of ActivityKit's presentation families.
///
/// Apple owns these presentations on iPhone. Core uses the same
/// lifecycle grammar while remaining a native AppKit surface on macOS.
public enum IslandPresentationFamily: String, Codable, Sendable {
    /// A single glanceable signal attached to the hardware surface.
    case minimal
    /// Leading identity plus trailing live state for the primary activity.
    case compact
    /// A deliberate detail surface for attention, failure, or approval.
    case expanded
}

public struct IslandActivitySurface: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let app: String
    public let title: String
    public let detail: String?
    public let metadata: [String: String]

    public init(
        id: String = UUID().uuidString,
        app: String,
        title: String,
        detail: String? = nil,
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.app = app
        self.title = title
        self.detail = detail
        self.metadata = metadata
    }
}

public struct IslandPresentation: Equatable, Sendable {
    public let state: IslandState
    public let title: String
    public let detail: String?
    public let progress: Double?
    public let correlationID: String?
    public let contextTitle: String?
    public let contextDetail: String?
    public let activitySurfaces: [IslandActivitySurface]
    public let presentationFamily: IslandPresentationFamily

    public init(
        state: IslandState,
        title: String,
        detail: String? = nil,
        progress: Double? = nil,
        correlationID: String? = nil,
        contextTitle: String? = nil,
        contextDetail: String? = nil,
        activitySurfaces: [IslandActivitySurface] = [],
        presentationFamily: IslandPresentationFamily = .minimal
    ) {
        self.state = state
        self.title = title
        self.detail = detail
        self.progress = progress
        self.correlationID = correlationID
        self.contextTitle = contextTitle
        self.contextDetail = contextDetail
        self.activitySurfaces = activitySurfaces
        self.presentationFamily = presentationFamily
    }

    public static let idle = IslandPresentation(
        state: .idle,
        title: "Core",
        detail: "Available"
    )
}
