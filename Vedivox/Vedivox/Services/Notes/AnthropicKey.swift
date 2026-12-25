import Foundation
import Security

/// The user's Anthropic API key, in the login Keychain and nowhere else.
enum AnthropicKey {
    static func load(service: String = "Vedivox Anthropic API key") -> String? {
        var query = item(service)
        query[kSecReturnData] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// An empty key removes the stored one.
    static func save(_ key: String, service: String = "Vedivox Anthropic API key") -> Bool {
        let removed = SecItemDelete(item(service) as CFDictionary)
        guard removed == errSecSuccess || removed == errSecItemNotFound else { return false }
        guard !key.isEmpty else { return true }
        var new = item(service)
        new[kSecValueData] = Data(key.utf8)
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }

    private static func item(_ service: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "anthropic"]
    }
}
