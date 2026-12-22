import Foundation
import CryptoKit
import LocalAuthentication
import Security

/// Stores the derived vault key in the macOS keychain and releases it
/// only after a successful Touch ID / Apple Watch check.
enum QuickUnlock {
    private static let service = "app.keybearer.vault-key"
    private static let account = "master"
    private static let defaultsKey = "quickUnlockEnabled"
    private static let policy: LAPolicy = .deviceOwnerAuthenticationWithBiometricsOrCompanion

    static var isAvailable: Bool {
        if VaultStore.isSandbox { return false }
        var error: NSError?
        return LAContext().canEvaluatePolicy(policy, error: &error)
    }

    static var isEnabled: Bool { !VaultStore.isSandbox && UserDefaults.standard.bool(forKey: defaultsKey) }

    static func authenticate(reason: String) async throws {
        let ctx = LAContext()
        ctx.localizedFallbackTitle = ""
        ctx.localizedCancelTitle = t("Abbrechen")
        _ = try await ctx.evaluatePolicy(policy, localizedReason: reason)
    }

    static func store(key: SymmetricKey) throws {
        guard !VaultStore.isSandbox else { return }
        SecItemDelete(baseQuery as CFDictionary)
        var query = baseQuery
        query[kSecValueData as String] = key.rawData
        query[kSecAttrLabel as String] = "Keybearer – Tresor-Schlüssel"
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
        UserDefaults.standard.set(true, forKey: defaultsKey)
    }

    static func loadKey() throws -> SymmetricKey {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        guard status == errSecSuccess, let data = out as? Data, data.count == 32 else {
            throw VaultError.keychain(status)
        }
        return SymmetricKey(data: data)
    }

    static func disable() {
        guard !VaultStore.isSandbox else { return } // the item belongs to the real vault
        SecItemDelete(baseQuery as CFDictionary)
        UserDefaults.standard.set(false, forKey: defaultsKey)
    }

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}
