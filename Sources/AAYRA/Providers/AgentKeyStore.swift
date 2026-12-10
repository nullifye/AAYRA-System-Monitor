import Foundation
import Security
import Synchronization

/// API keys the user pasted in Settings → Agent API Keys, for providers that have no sign-in AAYRA can
/// reuse (OpenRouter, Z.ai, Ollama). Each key is one item in AAYRA's own Keychain service, readable only
/// while the Mac is unlocked, never synced to other devices. Keys are never logged, shown, exported by
/// `AAYRA --json` or included in diagnostics or error messages.
///
/// A non-secret preference flag records that a key exists, so detecting agents and drawing Settings never
/// read the Keychain; only a usage check does, once per launch.
enum AgentKeyStore {
    static let service = "com.raf.aayra.agent-keys"
    static let maxLength = 512

    enum Failure: Error, Equatable {
        case invalid
        case keychain(OSStatus)
    }

    /// Keys read this launch. A missing entry means "not read yet"; `.some(nil)` means "no key".
    private static let cache = Mutex<[AgentUsageStatus.Kind: String?]>([:])

    static func flagKey(_ kind: AgentUsageStatus.Kind) -> String { "agentKeyConfigured.\(kind.slug)" }

    static func isConfigured(_ kind: AgentUsageStatus.Kind) -> Bool {
        kind.usesAPIKey && UserDefaults.standard.bool(forKey: flagKey(kind))
    }

    /// The pasted text as a usable key: surrounding whitespace removed, at most `maxLength` printable ASCII
    /// characters, no spaces inside. Nil for anything else, so a stray paste can't be saved.
    static func normalized(_ raw: String) -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.count <= maxLength,
            key.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 0x20 && $0.value < 0x7F })
        else { return nil }
        return key
    }

    /// The saved key, or nil. Reads the Keychain at most once per launch per provider.
    static func key(for kind: AgentUsageStatus.Kind) -> String? {
        guard isConfigured(kind) else { return nil }
        if let cached = cache.withLock({ $0[kind] }) { return cached }
        var query = baseQuery(kind)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        let key = status == errSecSuccess ? (item as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil
        // A denied or cancelled Keychain prompt isn't remembered, so the next check asks again.
        if status == errSecSuccess || status == errSecItemNotFound { cache.withLock { $0[kind] = .some(key) } }
        return key
    }

    static func save(_ raw: String, for kind: AgentUsageStatus.Kind) throws(Failure) {
        guard kind.usesAPIKey, let key = normalized(raw) else { throw .invalid }
        let data = Data(key.utf8)
        var status = SecItemUpdate(
            baseQuery(kind) as CFDictionary,
            [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
                as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery(kind)
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            add[kSecAttrLabel as String] = "AAYRA \(kind.rawValue) API key"
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw .keychain(status) }
        cache.withLock { $0[kind] = .some(key) }
        UserDefaults.standard.set(true, forKey: flagKey(kind))
    }

    static func remove(for kind: AgentUsageStatus.Kind) throws(Failure) {
        let status = SecItemDelete(baseQuery(kind) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .keychain(status) }
        cache.withLock { $0[kind] = .some(nil) }
        UserDefaults.standard.removeObject(forKey: flagKey(kind))
    }

    private static func baseQuery(_ kind: AgentUsageStatus.Kind) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.slug,
            kSecAttrSynchronizable as String: false,
        ]
    }
}

extension Notification.Name {
    /// Posted after an API key is saved or removed; `object` is the provider's slug.
    static let aayraAgentKeysChanged = Notification.Name("AAYRAAgentKeysChanged")
}
