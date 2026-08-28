import Foundation

/// Keeps durable identity separate from the bounded dialogue epoch sent to
/// Core. Old epochs remain in memory; they simply stop masquerading as the live
/// conversation after a long absence or a projection-contract change.
public struct ConversationEpochStore {
    public static let currentSchemaVersion = 2
    public static let defaultInactivityInterval: TimeInterval = 6 * 60 * 60

    private let defaults: UserDefaults
    private let now: () -> Date
    private let inactivityInterval: TimeInterval

    public init(
        defaults: UserDefaults = .standard,
        inactivityInterval: TimeInterval = Self.defaultInactivityInterval,
        now: @escaping () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.inactivityInterval = inactivityInterval
        self.now = now
    }

    public func currentID(configuredID: String? = nil) -> String {
        if let configuredID, !configuredID.isEmpty {
            return configuredID
        }

        let timestamp = now()
        let storedID = defaults.string(forKey: Keys.id)
        let storedVersion = defaults.integer(forKey: Keys.schemaVersion)
        let lastActivity = defaults.object(forKey: Keys.lastActivity) as? Date
        let isExpired = lastActivity.map {
            timestamp.timeIntervalSince($0) >= inactivityInterval
        } ?? true

        let id: String
        if storedVersion == Self.currentSchemaVersion,
           let storedID,
           !storedID.isEmpty,
           !isExpired {
            id = storedID
        } else {
            id = "island.\(UUID().uuidString.lowercased())"
            defaults.set(id, forKey: Keys.id)
            defaults.set(Self.currentSchemaVersion, forKey: Keys.schemaVersion)
        }

        defaults.set(timestamp, forKey: Keys.lastActivity)
        return id
    }

    /// Starts a fresh visible conversation while leaving durable memory and
    /// prior epochs untouched. Relaunching Core should not repopulate the chat
    /// window with the previous UI session.
    public func startNewID(configuredID: String? = nil) -> String {
        if let configuredID, !configuredID.isEmpty {
            return configuredID
        }

        let id = "island.\(UUID().uuidString.lowercased())"
        defaults.set(id, forKey: Keys.id)
        defaults.set(Self.currentSchemaVersion, forKey: Keys.schemaVersion)
        defaults.set(now(), forKey: Keys.lastActivity)
        return id
    }

    private enum Keys {
        static let id = "core.conversationID"
        static let schemaVersion = "core.conversationEpoch.schemaVersion"
        static let lastActivity = "core.conversationEpoch.lastActivity"
    }
}
