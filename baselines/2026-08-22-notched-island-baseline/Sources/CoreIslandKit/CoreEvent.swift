import Foundation

public struct CoreEvent: Codable, Equatable, Sendable {
    public let id: String
    public let coordinate: String
    public let occurredAt: Date
    public let correlationID: String?
    public let message: String?
    public let progress: Double?
    public let metadata: [String: String]

    public init(
        id: String = UUID().uuidString,
        coordinate: String,
        occurredAt: Date = Date(),
        correlationID: String? = nil,
        message: String? = nil,
        progress: Double? = nil,
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.coordinate = coordinate
        self.occurredAt = occurredAt
        self.correlationID = correlationID
        self.message = message
        self.progress = progress
        self.metadata = metadata
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case coordinate
        case occurredAt
        case correlationID
        case message
        case progress
        case metadata
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.coordinate = try container.decode(String.self, forKey: .coordinate)
        self.occurredAt = try container.decodeIfPresent(Date.self, forKey: .occurredAt) ?? Date()
        self.correlationID = try container.decodeIfPresent(String.self, forKey: .correlationID)
        self.message = try container.decodeIfPresent(String.self, forKey: .message)
        self.progress = try container.decodeIfPresent(Double.self, forKey: .progress)
        self.metadata = try container.decodeIfPresent([String: String].self, forKey: .metadata) ?? [:]
    }
}

public protocol CoreEventTransport: Sendable {
    func events() async -> AsyncStream<CoreEvent>
}
