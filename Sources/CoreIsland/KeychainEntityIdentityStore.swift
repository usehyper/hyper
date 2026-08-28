import CoreIslandKit
import Foundation
import Security

struct CoreEntityIdentity: Equatable, Sendable {
    let userEntityID: String
    let deviceEntityID: String
    let authority: String
}

/// Keeps the Mac's durable UES coordinates in the signed application's
/// Keychain namespace. A future usehyper.ai login replaces the provisional user
/// coordinate with an authenticated account coordinate; the device coordinate
/// remains this Mac's stable identity and can be registered to that account.
final class KeychainEntityIdentityStore {
    static let authenticatedAuthority = "usehyper"

    private let service = "com.hyper.core-island.identity"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func resolve(configuredUserID: String?, configuredDeviceID: String?) -> CoreEntityIdentity {
        let configuredUser = configuredUserID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let configuredDevice = configuredDeviceID?.trimmingCharacters(in: .whitespacesAndNewlines)

        let user: String
        var authority = "local-keychain"
        if let configuredUser, !configuredUser.isEmpty {
            user = configuredUser
            authority = "configured"
        } else if let stored = read(account: "user.entity.id") {
            user = stored
            if stored.range(
                of: #"^user\.[0-9a-fA-F-]{36}$"#,
                options: .regularExpression
            ) != nil {
                authority = "legacy-migrated"
            }
        } else if let legacy = defaults.string(forKey: "core.entityID"), !legacy.isEmpty {
            user = legacy
            authority = persist(legacy, account: "user.entity.id") ? "legacy-migrated" : "ephemeral"
            if authority == "legacy-migrated" { defaults.removeObject(forKey: "core.entityID") }
        } else {
            let generated = OpaqueEntityIdentifier.generate(namespace: "user")
            user = generated
            authority = persist(generated, account: "user.entity.id") ? "local-keychain" : "ephemeral"
        }

        let device: String
        if let configuredDevice, !configuredDevice.isEmpty {
            device = configuredDevice
        } else if let stored = read(account: "device.entity.id") {
            device = stored
        } else {
            let generated = OpaqueEntityIdentifier.generate(namespace: "device")
            device = generated
            if !persist(generated, account: "device.entity.id") { authority = "ephemeral" }
        }

        return CoreEntityIdentity(
            userEntityID: user,
            deviceEntityID: device,
            authority: authority
        )
    }

    var authenticatedEmail: String? { read(account: "session.user.email") }

    @discardableResult
    func saveAuthenticatedSession(_ session: NativeHyperSession) -> CoreEntityIdentity? {
        let values = [
            (session.userEntityID, "user.entity.id"),
            (session.deviceEntityID, "device.entity.id"),
            (session.accessToken, "session.access.token"),
            (session.email, "session.user.email"),
        ]
        guard values.allSatisfy({ persist($0.0, account: $0.1) }) else { return nil }
        if let fullName = session.fullName, !fullName.isEmpty {
            _ = persist(fullName, account: "session.user.name")
        }
        return CoreEntityIdentity(
            userEntityID: session.userEntityID,
            deviceEntityID: session.deviceEntityID,
            // This is the versioned UES authority coordinate accepted by the
            // kernel ingress contract. The website hostname is not an entity
            // coordinate and previously caused every authenticated ambient
            // signal to fail validation.
            authority: Self.authenticatedAuthority
        )
    }

    func signOut() {
        ["user.entity.id", "session.access.token", "session.user.email", "session.user.name"]
            .forEach(delete)
    }

    private func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: true,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty
        else { return nil }
        return value
    }

    @discardableResult
    private func persist(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let lookup: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let updateStatus = SecItemUpdate(
            lookup as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if updateStatus == errSecSuccess { return true }
        guard updateStatus == errSecItemNotFound else {
            NSLog("Core identity Keychain update failed: %d", updateStatus)
            return false
        }

        var insertion = lookup
        insertion[kSecValueData as String] = data
        insertion[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(insertion as CFDictionary, nil)
        if addStatus != errSecSuccess {
            NSLog("Core identity Keychain insertion failed: %d", addStatus)
        }
        return addStatus == errSecSuccess
    }

    private func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
