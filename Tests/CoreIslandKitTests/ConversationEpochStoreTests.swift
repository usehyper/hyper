import Foundation
import Testing
@testable import CoreIslandKit

@Suite("Conversation epoch store")
struct ConversationEpochStoreTests {
    @Test("preserves a recent epoch across a quick app restart")
    func preservesRecentEpoch() throws {
        let defaults = try makeDefaults()
        let firstDate = Date(timeIntervalSince1970: 1_000)
        let first = ConversationEpochStore(defaults: defaults, now: { firstDate }).currentID()
        let second = ConversationEpochStore(
            defaults: defaults,
            now: { firstDate.addingTimeInterval(60) }
        ).currentID()

        #expect(first == second)
    }

    @Test("starts a new epoch after sustained inactivity")
    func rotatesExpiredEpoch() throws {
        let defaults = try makeDefaults()
        let firstDate = Date(timeIntervalSince1970: 1_000)
        let first = ConversationEpochStore(
            defaults: defaults,
            inactivityInterval: 300,
            now: { firstDate }
        ).currentID()
        let second = ConversationEpochStore(
            defaults: defaults,
            inactivityInterval: 300,
            now: { firstDate.addingTimeInterval(301) }
        ).currentID()

        #expect(first != second)
    }

    @Test("rotates a legacy forever-session once when the schema changes")
    func rotatesLegacyEpoch() throws {
        let defaults = try makeDefaults()
        defaults.set("island.legacy", forKey: "core.conversationID")
        defaults.set(Date(timeIntervalSince1970: 999), forKey: "core.conversationEpoch.lastActivity")

        let current = ConversationEpochStore(
            defaults: defaults,
            now: { Date(timeIntervalSince1970: 1_000) }
        ).currentID()

        #expect(current != "island.legacy")
        #expect(defaults.integer(forKey: "core.conversationEpoch.schemaVersion") == ConversationEpochStore.currentSchemaVersion)
    }

    @Test("honors an explicitly configured conversation for deterministic testing")
    func honorsConfiguredID() throws {
        let defaults = try makeDefaults()
        let id = ConversationEpochStore(defaults: defaults).currentID(configuredID: "island.test")
        #expect(id == "island.test")
    }

    @Test("starts a fresh visible conversation without deleting prior epochs")
    func startsFreshConversation() throws {
        let defaults = try makeDefaults()
        let store = ConversationEpochStore(defaults: defaults)
        let first = store.currentID()
        let second = store.startNewID()

        #expect(first != second)
        #expect(store.currentID() == second)
    }

    private func makeDefaults() throws -> UserDefaults {
        let suite = "ConversationEpochStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }
}
